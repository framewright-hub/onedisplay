import AppKit
import CryptoKit
import Security
import SwiftUI

/// A release found on GitHub.
struct ReleaseInfo {
    let version: String
    let notes: String
    let zipURL: URL?
    let checksumURL: URL?
}

/// Looks for a newer release on GitHub and installs it on request.
///
/// Installing means: download the release zip, compare its SHA-256 with the checksum published next to it,
/// unpack it, and accept it only if it is signed by the same identity as the running app. Then a small
/// helper waits for the app to quit, swaps the bundle and starts the new version.
final class Updater: ObservableObject {
    static let shared = Updater()
    static let repository = "framewright-hub/onedisplay"
    static var releasesPage: URL { URL(string: "https://github.com/\(repository)/releases/latest")! }

    enum Stage: Equatable { case idle, downloading, verifying, installing, failed(String) }

    @Published var status: String?
    @Published var available: String?
    @Published var release: ReleaseInfo?
    @Published var checking = false
    @Published var stage: Stage = .idle

    var busy: Bool { stage == .downloading || stage == .verifying || stage == .installing }

    /// True when `candidate` is a higher version than `current`, comparing dot separated numbers.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            s.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        }
        let a = parts(candidate), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// Asks GitHub for the latest release. `completion` runs on the main thread with the release, or nil and a reason.
    static func fetchLatest(_ completion: @escaping (_ release: ReleaseInfo?, _ error: String?) -> Void) {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("OneDisplay", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession(configuration: .ephemeral).dataTask(with: request) { data, response, error in
            var found: ReleaseInfo?, message: String?
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let error { message = error.localizedDescription }
            else if code == 404 { message = L("No releases published yet.") }
            else if code != 200 { message = L("GitHub answered with status %d.", code) }
            else if let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let tag = json["tag_name"] as? String {
                let assets = (json["assets"] as? [[String: Any]]) ?? []
                func asset(_ suffix: String) -> URL? {
                    assets.first { ($0["name"] as? String)?.hasSuffix(suffix) == true }
                        .flatMap { $0["browser_download_url"] as? String }.flatMap(URL.init(string:))
                }
                found = ReleaseInfo(version: tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")),
                                    notes: (json["body"] as? String) ?? "", zipURL: asset(".zip"), checksumURL: asset(".zip.sha256"))
            }
            else { message = L("The answer from GitHub could not be read.") }
            DispatchQueue.main.async { completion(found, message) }
        }.resume()
    }

    /// `manual` checks report every outcome; automatic ones stay quiet unless a newer version exists.
    /// When one is found the update window opens.
    func check(manual: Bool) {
        guard !checking else { return }
        checking = true
        if manual { status = L("Checking…") }
        Updater.fetchLatest { [weak self] found, error in
            guard let self else { return }
            self.checking = false
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastUpdateCheck")
            if let found {
                if Updater.isNewer(found.version, than: appVersion) {
                    self.release = found
                    self.available = found.version
                    self.status = L("Version %@ is available.", found.version)
                    UpdateWindowController.shared.show()
                } else {
                    self.available = nil
                    self.status = L("OneDisplay %@ is the latest version.", appVersion)
                }
            } else if manual {
                self.status = L("Could not check for updates.") + " " + (error ?? "")
            }
        }
    }

    /// At most one automatic check a day, and only when the option is on.
    func checkAutomaticallyIfDue() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: "autoUpdateCheck") as? Bool ?? true else { return }
        let last = defaults.double(forKey: "lastUpdateCheck")
        guard Date().timeIntervalSince1970 - last > 24 * 3600 else { return }
        check(manual: false)
    }

    func openReleasePage() { NSWorkspace.shared.open(Updater.releasesPage) }

    // MARK: Installing

    /// Downloads, verifies and installs the found release, then quits; the helper starts the new version.
    func installAndRelaunch() {
        guard let release, !busy else { return }
        stage = .downloading
        DispatchQueue.global(qos: .userInitiated).async {
            let failure = Updater.install(release, relaunch: true) { step in DispatchQueue.main.async { self.stage = step } }
            DispatchQueue.main.async {
                if let failure { self.stage = .failed(failure) } else { NSApp.terminate(nil) }
            }
        }
    }

    /// The whole installation, synchronous. Returns nil on success or the reason it stopped.
    /// On success the helper is already waiting for this process to exit.
    static func install(_ release: ReleaseInfo, relaunch: Bool, progress: (Stage) -> Void) -> String? {
        let fm = FileManager.default
        let target = Bundle.main.bundleURL
        guard target.pathExtension == "app" else { return L("OneDisplay is not running from an app bundle.") }
        if target.path.contains("/AppTranslocation/") { return L("Move OneDisplay to the Applications folder first, then update.") }
        guard fm.isWritableFile(atPath: target.deletingLastPathComponent().path) else {
            return L("The folder that holds OneDisplay cannot be changed by this account. Download the update from the release page.")
        }
        guard let zipURL = release.zipURL, let checksumURL = release.checksumURL else { return L("This release has no download for the app.") }
        // A folder on the same volume as the app, so the swap is a rename.
        guard let work = try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true) else {
            return L("Could not create a temporary folder.")
        }
        var keepWork = false
        defer { if !keepWork { try? fm.removeItem(at: work) } }

        progress(.downloading)
        guard let zipData = fetch(zipURL), let sumData = fetch(checksumURL), let sumText = String(data: sumData, encoding: .utf8) else {
            return L("The download failed. Check the connection and try again.")
        }
        progress(.verifying)
        let expected = sumText.split(whereSeparator: { $0 == " " || $0 == "\n" }).first.map(String.init)?.lowercased() ?? ""
        let actual = SHA256.hash(data: zipData).map { String(format: "%02x", $0) }.joined()
        guard expected.count == 64, expected == actual else { return L("The download does not match its checksum.") }
        let zip = work.appendingPathComponent("update.zip")
        guard (try? zipData.write(to: zip)) != nil, run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path]) == 0 else {
            return L("The download could not be unpacked.")
        }
        let fresh = work.appendingPathComponent("OneDisplay.app")
        guard let info = NSDictionary(contentsOf: fresh.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              let version = info["CFBundleShortVersionString"] as? String, isNewer(version, than: appVersion) else {
            return L("The download is not a newer OneDisplay.")
        }
        if let reason = signatureProblem(of: fresh) { return reason }

        progress(.installing)
        // Runs after this process has gone: swap the bundles, put the old one back if that fails, start the app.
        let script = """
        while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
        rm -rf "$2.previous"
        if mv "$2" "$2.previous" && mv "$3" "$2"; then rm -rf "$2.previous"; else [ -d "$2" ] || mv "$2.previous" "$2"; fi
        rm -rf "$4"
        [ "$5" = "1" ] && open "$2"
        exit 0
        """
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", script, "sh", String(ProcessInfo.processInfo.processIdentifier), target.path, fresh.path, work.path, relaunch ? "1" : "0"]
        guard (try? helper.run()) != nil else { return L("The installer could not be started.") }
        keepWork = true
        return nil
    }

    private static func fetch(_ url: URL) -> Data? {
        var request = URLRequest(url: url)
        request.setValue("OneDisplay", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 60
        var result: Data?
        let done = DispatchSemaphore(value: 0)
        URLSession(configuration: .ephemeral).dataTask(with: request) { data, response, _ in
            if (response as? HTTPURLResponse)?.statusCode == 200 { result = data }
            done.signal()
        }.resume()
        done.wait()
        return result
    }

    private static func run(_ tool: String, _ arguments: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    /// Nil when `bundle` has a valid signature from the same identity as the running app.
    private static func signatureProblem(of bundle: URL) -> String? {
        var me: SecCode?, meStatic: SecStaticCode?, requirement: SecRequirement?, candidate: SecStaticCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &meStatic) == errSecSuccess, let meStatic,
              SecCodeCopyDesignatedRequirement(meStatic, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(bundle as CFURL, [], &candidate) == errSecSuccess, let candidate else {
            return L("The signature of the download could not be read.")
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCheckValidity(candidate, flags, requirement) == errSecSuccess else {
            return L("The download is not signed by the same developer as this copy of OneDisplay. Nothing was changed. If you built this copy yourself, update from the source or download the release by hand.")
        }
        return nil
    }
}

// MARK: Update window

final class UpdateWindowController: NSObject, NSWindowDelegate {
    static let shared = UpdateWindowController()
    private(set) var window: NSWindow?

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: UpdateView())
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.title = L("Software Update")
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.setContentSize(NSSize(width: 520, height: 470))
            w.center()
            w.delegate = self
            window = w
        }
        if let window { AppActivation.bringForward(window) }
    }

    func close() { window?.close() }

    func windowShouldClose(_ sender: NSWindow) -> Bool { !Updater.shared.busy }
    func windowWillClose(_ notification: Notification) {
        if case .failed = Updater.shared.stage { Updater.shared.stage = .idle }
        AppActivation.refresh()
    }
}

/// Release notes as written on GitHub: headings, bullet lines and plain paragraphs. The checksum line is left out.
struct ReleaseNotes: View {
    let text: String

    private var lines: [String] {
        text.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.contains("SHA-256") }
    }

    private func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                if line.hasPrefix("#") {
                    Text(inline(line.trimmingCharacters(in: CharacterSet(charactersIn: "# "))))
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Brand.cardText).padding(.top, 3)
                } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(Brand.cardIcon).frame(width: 5, height: 5).offset(y: -2)
                        Text(inline(String(line.dropFirst(2)))).font(.system(size: 12.5)).foregroundStyle(Brand.cardText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text(inline(line)).font(.system(size: 12.5)).foregroundStyle(Brand.cardMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tint(Brand.cardValue)
    }
}

struct UpdateView: View {
    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var themes = ThemeStore.shared

    private var stageText: String? {
        switch updater.stage {
        case .idle: return nil
        case .downloading: return L("Downloading the update…")
        case .verifying: return L("Checking the download…")
        case .installing: return L("Installing. OneDisplay will restart in a moment.")
        case .failed(let reason): return reason
        }
    }
    private var failed: Bool { if case .failed = updater.stage { return true } else { return false } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                OneDisplayMark(width: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: L("OneDisplay %@ is available", updater.release?.version ?? ""))
                        .font(.system(size: 18, weight: .bold)).foregroundStyle(Brand.text).onBackdrop()
                    Text(verbatim: L("You have version %@.", appVersion))
                        .font(.system(size: 12.5)).foregroundStyle(Brand.muted).onBackdrop()
                }
                Spacer()
            }
            SectionLabel(text: L("What's new"))
            Card {
                ScrollView { ReleaseNotes(text: updater.release?.notes ?? "").padding(.trailing, 4) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxHeight: .infinity)
            if let stageText {
                HStack(spacing: 8) {
                    if updater.busy { ProgressView().controlSize(.small) }
                    else { Image(systemName: "exclamationmark.triangle").font(.system(size: 12)).foregroundStyle(Brand.text) }
                    Text(stageText).font(.system(size: 12)).foregroundStyle(Brand.text).onBackdrop().fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(L("OneDisplay downloads the update, checks its checksum and signature, then restarts. Your settings are kept."))
                    .font(.system(size: 11.5)).foregroundStyle(Brand.muted).onBackdrop().fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                SmallButton(title: L("Release page")) { updater.openReleasePage() }
                Spacer()
                SmallButton(title: L("Later")) { UpdateWindowController.shared.close() }
                SmallButton(title: failed ? L("Try again") : L("Install and Relaunch"), primary: true) { updater.installAndRelaunch() }
            }
            .disabled(updater.busy)
            .opacity(updater.busy ? 0.5 : 1)
        }
        .padding(.horizontal, 22)
        .padding(.top, 34)
        .padding(.bottom, 18)
        .frame(width: 520, height: 470)
        .background(
            ZStack {
                Brand.bg
                if let image = Brand.backgroundImage {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).opacity(0.9)
                }
            }
            .frame(width: 520, height: 470).clipped()
        )
        .id(themes.token)
        .environment(\.colorScheme, Brand.isLight ? .light : .dark)
        .tint(Brand.toggleTint)
    }
}
