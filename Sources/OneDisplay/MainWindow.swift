import AppKit
import SwiftUI

/// Sections of the main window's sidebar.
enum MainSection: String, CaseIterable, Identifiable {
    case displays, optimal, snapping, internet, appearance, keys, updates
    var id: String { rawValue }
    var title: String {
        switch self {
        case .displays: return L("Displays")
        case .optimal: return L("Optimal Setup")
        case .snapping: return L("Window Snapping")
        case .internet: return L("Internet")
        case .appearance: return L("Appearance")
        case .keys: return L("Keys and Startup")
        case .updates: return L("Updates")
        }
    }
    var symbol: String {
        switch self {
        case .displays: return "display.2"
        case .optimal: return "wand.and.stars"
        case .snapping: return "rectangle.split.3x1"
        case .internet: return "network"
        case .appearance: return "paintpalette"
        case .keys: return "keyboard"
        case .updates: return "arrow.triangle.2.circlepath"
        }
    }
}

/// Key takeover switches, kept in one place so the permission prompt is requested exactly once per change,
/// no matter how many windows show these switches.
final class KeySettings: ObservableObject {
    static let shared = KeySettings()
    @Published var volume: Bool {
        didSet { UserDefaults.standard.set(volume, forKey: "keysVolume"); MediaKeys.shared.sync(prompt: volume && !AXIsProcessTrusted()) }
    }
    @Published var brightness: Bool {
        didSet { UserDefaults.standard.set(brightness, forKey: "keysBrightness"); MediaKeys.shared.sync(prompt: brightness && !AXIsProcessTrusted()) }
    }
    /// How far one press of a volume key moves the level, in percent. 0 means the classic 16 steps of macOS.
    @Published var volumeStep: Int {
        didSet { UserDefaults.standard.set(volumeStep, forKey: "volumeKeyStep") }
    }
    /// The same for the brightness keys. The classic 16 steps are the default here.
    @Published var brightnessStep: Int {
        didSet { UserDefaults.standard.set(brightnessStep, forKey: "brightnessKeyStep") }
    }
    static let volumeSteps = [1, 2, 5, 0]
    static func label(forStep step: Int) -> String { step == 0 ? L("16 steps, like macOS") : "\(step)%" }

    private init() {
        volume = UserDefaults.standard.bool(forKey: "keysVolume")
        brightness = UserDefaults.standard.bool(forKey: "keysBrightness")
        volumeStep = UserDefaults.standard.object(forKey: "volumeKeyStep") as? Int ?? 1
        brightnessStep = UserDefaults.standard.object(forKey: "brightnessKeyStep") as? Int ?? 0
    }
}

/// The app lives in the menu bar. While a regular window is open it also shows in the Dock and gets a menu bar.
enum AppActivation {
    static func refresh() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            let open = NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }
            NSApp.setActivationPolicy(open ? .regular : .accessory)
        }
    }

    static func bringForward(_ window: NSWindow) {
        PanelController.shared.hide()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

final class MainWindowController: NSObject, NSWindowDelegate {
    static let shared = MainWindowController()
    private(set) var window: NSWindow?

    func show(section: MainSection? = nil) {
        if let section { PanelState.shared.mainSection = section }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 940, height: 600),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "OneDisplay"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.minSize = NSSize(width: 820, height: 520)
            w.contentView = NSHostingView(rootView: MainWindowView().environmentObject(DisplayManager.shared))
            w.center()
            w.setFrameAutosaveName("OneDisplayMain")
            w.delegate = self
            window = w
        }
        DisplayManager.shared.displays.forEach { d in DispatchQueue.global(qos: .userInitiated).async { d.readHardware() } }
        PanelState.shared.trusted = AXIsProcessTrusted()
        PanelState.shared.replay(.main)
        AppActivation.bringForward(window!)
    }

    func windowWillClose(_ notification: Notification) { AppActivation.refresh() }
}

struct MainWindowView: View {
    @EnvironmentObject var manager: DisplayManager
    @ObservedObject private var ui = PanelState.shared
    @ObservedObject private var themes = ThemeStore.shared

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            detail
        }
        .frame(minWidth: 820, minHeight: 520)
        .background(backdrop)
        .id(themes.token)
        .environment(\.colorScheme, Brand.isLight ? .light : .dark)
        .tint(Brand.toggleTint)
        .ignoresSafeArea()
        .onChange(of: ui.mainSection) { ui.replay(.main) }
    }

    @ViewBuilder private var backdrop: some View {
        if let image = Brand.backgroundImage {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            Brand.bg
        }
    }

    private var sidebar: some View {
        let collapsed = ui.sidebarCollapsed
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 9) {
                OneDisplayMark(width: 30)
                if !collapsed {
                    Text("OneDisplay").font(.system(size: 17, weight: .semibold)).foregroundStyle(Brand.text).onBackdrop().lineLimit(1).fixedSize()
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
            .padding(.horizontal, collapsed ? 0 : 8)
            .padding(.bottom, 10)
            ForEach(MainSection.allCases) { section in
                SidebarItem(title: section.title, symbol: section.symbol, selected: ui.mainSection == section, collapsed: collapsed) { ui.mainSection = section }
            }
            Spacer()
            SidebarItem(title: collapsed ? L("Show labels") : L("Icons only"), symbol: "sidebar.left", selected: false, collapsed: collapsed) { ui.toggleSidebar() }
            SidebarItem(title: L("Settings"), symbol: "gearshape", selected: false, collapsed: collapsed) { SettingsWindowController.shared.show() }
            if !collapsed {
                Text(verbatim: "OneDisplay \(appVersion) · by Framewright")
                    .font(.system(size: 10)).foregroundStyle(Brand.muted.opacity(0.8)).onBackdrop().lineLimit(1).fixedSize()
                    .padding(.horizontal, 10).padding(.top, 6)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 46)
        .padding(.bottom, 14)
        .frame(width: collapsed ? 76 : 216, alignment: .leading)
        .frame(maxHeight: .infinity)
        .background(Color.black.opacity(Brand.isLight ? 0.06 : 0.20))
        // Labels keep their size and are cut off by the narrowing sidebar instead of wrapping or jumping.
        .clipped()
    }

    private var detail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(ui.mainSection.title).font(.system(size: 24, weight: .semibold)).foregroundStyle(Brand.text).onBackdrop()
                switch ui.mainSection {
                case .displays:
                    if manager.displays.isEmpty {
                        Card { Text(L("No active displays")).foregroundStyle(Brand.cardMuted) }.frame(width: 344)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 344, maximum: 344), spacing: 20, alignment: .top)], alignment: .leading, spacing: 20) {
                        ForEach(manager.displays) { d in DisplaySection(display: d, arriveGroup: .main).frame(width: 344) }
                    }
                case .optimal:
                    Text(L("Checks each display for its native resolution, the highest refresh rate in the native timing and HDR, and applies the difference on request."))
                        .font(.system(size: 12.5)).foregroundStyle(Brand.muted).onBackdrop().frame(maxWidth: 520, alignment: .leading)
                    ForEach(manager.displays) { d in
                        VStack(alignment: .leading, spacing: 6) {
                            SectionLabel(text: d.name)
                            OptimalCard(display: d)
                        }
                        .frame(width: 420)
                        .arrive(0, .main)
                    }
                case .snapping:
                    SnappingSection()
                case .internet:
                    InternetPane().frame(width: 312).arrive(0, .main)
                case .appearance:
                    SectionLabel(text: L("Language"))
                    Card { LanguageMenuRow() }.frame(width: 460).arrive(0, .main)
                    SectionLabel(text: L("Colour palette")).padding(.top, 4)
                    PalettePicker().frame(width: 460).arrive(0, .main)
                    SectionLabel(text: L("Your own palette")).padding(.top, 4)
                    CustomPaletteCard().frame(width: 460).arrive(1, .main)
                case .keys:
                    KeysAndStartupCard().frame(width: 460).arrive(0, .main)
                case .updates:
                    UpdatesPane().frame(width: 420).arrive(0, .main)
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 46)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SidebarItem: View {
    let title: String
    let symbol: String
    let selected: Bool
    var collapsed = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: 13, weight: .medium)).frame(width: 20)
                    .foregroundStyle(selected ? Brand.onAccent : Brand.icon)
                if !collapsed {
                    Text(title).font(.system(size: 13, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Brand.onAccent : Brand.text)
                        .lineLimit(1).fixedSize()
                        .transition(.opacity)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, collapsed ? 0 : 10)
            .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
            .frame(height: 32)
            .background(selected ? Brand.accent : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
    }
}

/// The app's mark: a glass ultrawide monitor on a stand, a small version of the app icon. It takes its
/// colours from the active palette.
struct OneDisplayMark: View {
    var width: CGFloat = 30

    var body: some View {
        let screenHeight = width * 0.44
        let radius = screenHeight * 0.2
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let light = Brand.isLight ? Color.white : Brand.text
        VStack(spacing: 0) {
            ZStack {
                shape.fill(LinearGradient(colors: [light, Brand.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
                GlassStreaks().fill(Color.white.opacity(0.5)).clipShape(shape)
                shape.strokeBorder(Brand.text, lineWidth: max(1.6, width * 0.065))
            }
            .frame(width: width, height: screenHeight)
            Rectangle().fill(Brand.text).frame(width: max(2, width * 0.08), height: width * 0.085)
            Capsule().fill(Brand.icon).frame(width: width * 0.36, height: max(2, width * 0.075))
        }
        .frame(width: width)
        .accessibilityHidden(true)
    }
}

/// Two diagonal bands of reflected light across the screen.
struct GlassStreaks: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        func band(from x0: CGFloat, width w: CGFloat) {
            let slant = rect.height * 0.9
            p.move(to: CGPoint(x: rect.minX + x0 + slant, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX + x0 + slant + w, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX + x0 + w, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX + x0, y: rect.maxY))
            p.closeSubpath()
        }
        band(from: rect.width * 0.08, width: rect.width * 0.2)
        band(from: rect.width * 0.36, width: rect.width * 0.08)
        return p
    }
}

enum UltrawideGlyph {
    /// One colour version of the mark for the menu bar, where macOS tints icons itself: outline, a lighter
    /// screen and the two glass streaks.
    static func statusImage() -> NSImage {
        let size = NSSize(width: 25, height: 16)
        let image = NSImage(size: size, flipped: true) { _ in
            let screenRect = NSRect(x: 1, y: 1, width: 23, height: 10)
            let screen = NSBezierPath(roundedRect: screenRect, xRadius: 2.4, yRadius: 2.4)
            NSColor.black.withAlphaComponent(0.28).setFill()
            screen.fill()
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: screenRect.insetBy(dx: 1.2, dy: 1.2), xRadius: 1.4, yRadius: 1.4).addClip()
            NSColor.black.withAlphaComponent(0.6).setFill()
            for (x, w) in [(3.0, 4.6), (10.0, 2.0)] as [(CGFloat, CGFloat)] {
                let streak = NSBezierPath()
                streak.move(to: NSPoint(x: x + 9, y: 1))
                streak.line(to: NSPoint(x: x + 9 + w, y: 1))
                streak.line(to: NSPoint(x: x + w, y: 11))
                streak.line(to: NSPoint(x: x, y: 11))
                streak.close()
                streak.fill()
            }
            NSGraphicsContext.restoreGraphicsState()
            NSColor.black.setStroke()
            NSColor.black.setFill()
            let outline = NSBezierPath(roundedRect: screenRect.insetBy(dx: 0.75, dy: 0.75), xRadius: 2, yRadius: 2)
            outline.lineWidth = 1.5
            outline.stroke()
            NSRect(x: 11.6, y: 11, width: 1.8, height: 2.4).fill()
            NSBezierPath(roundedRect: NSRect(x: 8, y: 13.3, width: 9, height: 1.7), xRadius: 0.85, yRadius: 0.85).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "OneDisplay"
        return image
    }
}

// MARK: Settings window

/// Standard macOS preferences window with toolbar tabs. It follows the system appearance, not the palette.
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()
    private var window: NSWindow?
    private var tabs: NSTabViewController?

    func show(tab: Int? = nil) {
        if window == nil {
            let controller = PrefsTabController()
            controller.tabStyle = .toolbar
            let pages: [(String, String, CGFloat, AnyView)] = [
                (L("General"), "gearshape", 256, AnyView(GeneralPrefs())),
                (L("Keys"), "keyboard", 384, AnyView(KeysPrefs())),
                (L("Appearance"), "paintpalette", 160, AnyView(AppearancePrefs())),
                (L("Updates"), "arrow.triangle.2.circlepath", 190, AnyView(UpdatesPrefs())),
            ]
            for (title, symbol, height, view) in pages {
                let size = NSSize(width: 560, height: height)
                let host = NSHostingController(rootView: view.frame(width: size.width, height: size.height))
                host.sizingOptions = []
                host.preferredContentSize = size
                host.title = title
                let item = NSTabViewItem(viewController: host)
                item.label = title
                item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
                controller.addTabViewItem(item)
            }
            let w = NSWindow(contentViewController: controller)
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            w.delegate = self
            window = w
            tabs = controller
            controller.fitWindow(animated: false)
        }
        if let tab, let tabs, tab < tabs.tabViewItems.count { tabs.selectedTabViewItemIndex = tab }
        PanelState.shared.trusted = AXIsProcessTrusted()
        AppActivation.bringForward(window!)
    }

    var windowNumber: Int? { window?.windowNumber }

    /// The tab titles are fixed when the window is built, so after a language change it is built again.
    func rebuildForLanguage() {
        guard let old = window else { return }
        let wasVisible = old.isVisible
        let tab = tabs?.selectedTabViewItemIndex
        window = nil
        tabs = nil
        old.delegate = nil
        old.close()
        if wasVisible { show(tab: tab) }
    }

    func windowWillClose(_ notification: Notification) { AppActivation.refresh() }
}

/// Tab controller that resizes the window to the selected tab, like system preferences windows do.
final class PrefsTabController: NSTabViewController {
    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        fitWindow(animated: true)
    }

    func fitWindow(animated: Bool) {
        guard let window = view.window, selectedTabViewItemIndex >= 0,
              let size = tabViewItems[selectedTabViewItemIndex].viewController?.preferredContentSize, size.height > 0 else { return }
        let target = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        var frame = window.frame
        frame.origin.y += frame.height - target.height
        frame.size = target.size
        window.setFrame(frame, display: true, animate: animated)
    }
}

struct GeneralPrefs: View {
    @ObservedObject private var ui = PanelState.shared
    @ObservedObject private var languages = LanguageStore.shared
    @AppStorage("restoreOnWake") var restoreOnWake = true
    var body: some View {
        Form {
            Section(L("Language")) {
                Picker(L("Interface language"), selection: $languages.choice) {
                    Text(L("System (%@)", Language.system.nativeName)).tag(LanguageStore.systemChoice)
                    Divider()
                    ForEach(Language.allCases) { Text($0.nativeName).tag($0.rawValue) }
                }
            }
            Section(L("Startup")) {
                Toggle(L("Launch at login"), isOn: $ui.loginItem)
                Toggle(L("Restore brightness and volume after wake"), isOn: $restoreOnWake)
            }
        }
        .formStyle(.grouped)
    }
}

struct KeysPrefs: View {
    @ObservedObject private var keys = KeySettings.shared
    @ObservedObject private var ui = PanelState.shared
    var body: some View {
        Form {
            Section {
                Toggle(L("Volume keys control the monitor"), isOn: $keys.volume)
                Picker(L("Volume key step"), selection: $keys.volumeStep) {
                    ForEach(KeySettings.volumeSteps, id: \.self) { Text(KeySettings.label(forStep: $0)).tag($0) }
                }
                Toggle(L("Brightness keys control the monitor"), isOn: $keys.brightness)
                Picker(L("Brightness key step"), selection: $keys.brightnessStep) {
                    ForEach(KeySettings.volumeSteps, id: \.self) { Text(KeySettings.label(forStep: $0)).tag($0) }
                }
            } header: {
                Text(L("Media keys"))
            } footer: {
                Text(L("With these on, OneDisplay handles the keys and shows its own level indicator in the centre of the screen. Taking over keys needs the Accessibility permission, which macOS presents as full control of this Mac. It is requested only when you turn an option on."))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if (keys.volume || keys.brightness) && !ui.trusted {
                Section {
                    Button(L("Open Accessibility Settings…")) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct AppearancePrefs: View {
    @ObservedObject private var themes = ThemeStore.shared
    var body: some View {
        Form {
            Section {
                Picker(L("Colour palette"), selection: $themes.id) {
                    Section(L("Standard")) { ForEach(themes.standardChoices) { Text(L($0.name)).tag($0.id) } }
                    Section(L("Premium")) { ForEach(Theme.premiumSet) { Text(L($0.name)).tag($0.id) } }
                    Section(L("Countries")) { ForEach(Theme.countries) { Text(L($0.name)).tag($0.id) } }
                }
            } footer: {
                Text(L("The palette colours the panel and the main window. This settings window follows the system appearance."))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
    }
}

struct UpdatesPrefs: View {
    @AppStorage("autoUpdateCheck") var autoCheck = true
    @ObservedObject private var updater = Updater.shared
    var body: some View {
        Form {
            Section {
                LabeledContent(L("Version"), value: appVersion)
                Toggle(L("Check for updates automatically"), isOn: $autoCheck)
                HStack {
                    Text(updater.status ?? L("Updates are published as GitHub releases.")).foregroundStyle(.secondary)
                    Spacer()
                    if updater.available != nil { Button(L("View Update")) { UpdateWindowController.shared.show() } }
                    Button(L("Check Now")) { updater.check(manual: true) }
                }
            }
        }
        .formStyle(.grouped)
    }
}
