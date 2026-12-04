import AppKit

/// Looks for a newer release on GitHub. It only reads the public release list and never downloads or
/// installs anything: when a newer version exists the user is offered the release page.
final class Updater: ObservableObject {
    static let shared = Updater()
    static let repository = "framewright-hub/onedisplay"
    static var releasesPage: URL { URL(string: "https://github.com/\(repository)/releases/latest")! }

    @Published var status: String?
    @Published var available: String?
    @Published var checking = false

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

    /// Asks GitHub for the latest release. `completion` runs on the main thread with the tag, or nil on failure.
    static func fetchLatest(_ completion: @escaping (_ tag: String?, _ error: String?) -> Void) {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("OneDisplay", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10
        request.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession(configuration: .ephemeral).dataTask(with: request) { data, response, error in
            var tag: String?, message: String?
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let error { message = error.localizedDescription }
            else if code == 404 { message = "No releases published yet." }
            else if code != 200 { message = "GitHub answered with status \(code)." }
            else if let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let name = json["tag_name"] as? String { tag = name }
            else { message = "The answer from GitHub could not be read." }
            DispatchQueue.main.async { completion(tag, message) }
        }.resume()
    }

    func check(manual: Bool) {
        guard !checking else { return }
        checking = true
        if manual { status = "Checking…" }
        Updater.fetchLatest { [weak self] tag, error in
            guard let self else { return }
            self.checking = false
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastUpdateCheck")
            if let tag {
                let version = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
                if Updater.isNewer(version, than: appVersion) {
                    self.available = version
                    self.status = "Version \(version) is available."
                } else {
                    self.available = nil
                    self.status = "OneDisplay \(appVersion) is the latest version."
                }
            } else if manual {
                self.status = "Could not check for updates. \(error ?? "")"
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
}
