import AppKit
import SwiftUI
import ServiceManagement

enum PanelMetrics {
    /// Transparent margin around the panel that holds its drop shadow. The window itself has no system
    /// shadow: macOS derives that one from a rectangle, which left dark marks at the rounded corners.
    static let shadowPad: CGFloat = 26
}

enum SidePane { case settings, updates, snapping, internet }

final class PanelState: ObservableObject {
    static let shared = PanelState()
    @Published var loginItem = SMAppService.mainApp.status == .enabled {
        didSet {
            guard loginItem != oldValue else { return }
            do { if loginItem { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
            catch { NSLog("OneDisplay: login item: \(error.localizedDescription)") }
        }
    }
    /// Section shown in the main window.
    @Published var mainSection: MainSection = .displays
    /// Quick snapping pane: true edits the current Desktop's layout, false the display's.
    @Published var snapDesktopScope = false
    @Published var newColumns = 3
    @Published var newRows = 2
    @Published var trusted = AXIsProcessTrusted()
    /// Which side window is open next to the main panel, if any. Drives the footer highlight.
    @Published var side: SidePane?
    /// Pane the side window draws. Kept while the window fades out, so its content does not change mid animation.
    @Published var sideContent: SidePane = .settings
    /// Entrance animation flags: cards and tiles of a surface slide in once its flag turns true.
    @Published var panelArrived = true
    @Published var sideArrived = true
    @Published var mainArrived = true

    /// Replays the entrance animation of one surface: reset without animation, then let the items arrive.
    func replay(_ group: ArriveGroup) {
        var off = Transaction()
        off.disablesAnimations = true
        withTransaction(off) { set(group, false) }
        // A timer rather than a dispatch: it also fires inside a nested run loop, so the items always arrive.
        Timer.scheduledTimer(withTimeInterval: 0.03, repeats: false) { [weak self] _ in self?.set(group, true) }
    }

    private func set(_ group: ArriveGroup, _ value: Bool) {
        switch group {
        case .panel: panelArrived = value
        case .side: sideArrived = value
        case .main: mainArrived = value
        }
    }

    /// Collapses or expands the main window sidebar with one smooth animation for the width and the labels.
    func toggleSidebar() {
        withAnimation(.easeInOut(duration: 0.28)) { sidebarCollapsed.toggle() }
    }

    /// Main window sidebar reduced to icons.
    @Published var sidebarCollapsed = UserDefaults.standard.bool(forKey: "sidebarCollapsed") {
        didSet { UserDefaults.standard.set(sidebarCollapsed, forKey: "sidebarCollapsed") }
    }
    /// Display key for which "Optimal setup" results are shown.
    @Published var optimalFor: String?
    @Published var updateStatus: String?
}

struct Card<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPane(cornerRadius: 14)
    }
}

struct PanelView: View {
    @EnvironmentObject var manager: DisplayManager
    @ObservedObject private var ui = PanelState.shared
    @ObservedObject private var themes = ThemeStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Text("OneDisplay").font(.system(size: 19, weight: .semibold)).foregroundStyle(Brand.text).onBackdrop()
                Spacer()
                // One icon per detected display. Nothing is shown for displays that are not connected.
                HStack(spacing: 6) {
                    Button { MainWindowController.shared.show() } label: {
                        Image(systemName: "macwindow")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Brand.controlText)
                            .frame(width: 32, height: 26)
                            .background(Brand.control, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(L("Open OneDisplay"))
                    ForEach(manager.displays) { d in
                        let on = d.key == manager.selected?.key
                        Button { manager.selectedKey = d.key } label: {
                            Image(systemName: d.kind.symbol)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(on ? Brand.onAccent : Brand.text)
                                .frame(width: 32, height: 26)
                                .background(on ? Brand.accent : Brand.control, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help(d.name)
                    }
                }
            }
            .padding(.horizontal, 2)

            if let d = manager.selected {
                DisplaySection(display: d)
            } else {
                Card { Text(L("No active displays")).foregroundStyle(Brand.cardMuted) }
            }

            HStack(spacing: 8) {
                FooterButton(title: L("Settings"), symbol: "gearshape", active: ui.side == .settings) {
                    PanelController.shared.toggleSide(.settings)
                }
                FooterButton(title: L("Updates"), symbol: "arrow.triangle.2.circlepath", active: ui.side == .updates) {
                    PanelController.shared.toggleSide(.updates)
                }
                Spacer(minLength: 0)
                FooterButton(title: L("Quit"), symbol: "power", active: false) { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
                    .help(L("Quit OneDisplay"))
            }
            .padding(.top, 2)
            Text(verbatim: "OneDisplay \(appVersion) · by Framewright")
                .font(.system(size: 10))
                .foregroundStyle(Brand.muted.opacity(0.75)).onBackdrop()
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(.horizontal, 14)
        .padding(.top, 16)
        .padding(.bottom, 14)
        .frame(width: 372)
        .fixedSize(horizontal: false, vertical: true)
        .panelGlass(cornerRadius: 24)
        .id(themes.token)
        .padding(PanelMetrics.shadowPad)
        .background(GeometryReader { g in
            Color.clear.onChange(of: g.size) { DispatchQueue.main.async { PanelController.shared.contentSizeChanged() } }
        })
        .environment(\.colorScheme, Brand.isLight ? .light : .dark)
        .tint(Brand.toggleTint)
    }
}

struct FooterButton: View {
    let title: String
    let symbol: String
    let active: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .foregroundStyle(active ? Brand.onAccent : Brand.controlText)
                .padding(.horizontal, 11)
                .frame(height: 28)
                .controlGlass(fill: active ? Brand.accent : Brand.control)
                .shine(cornerRadius: 14)
        }
        .buttonStyle(.plain)
    }
}

// MARK: Side window

/// Second window that slides in to the left of the main panel: Settings or Updates.
struct SidePanelView: View {
    @EnvironmentObject var manager: DisplayManager
    @ObservedObject private var ui = PanelState.shared
    @ObservedObject private var themes = ThemeStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(ui.sideContent == .internet ? L("Internet") : ui.sideContent == .updates ? L("Updates") : (ui.sideContent == .snapping ? L("Window Snapping") : L("Settings"))).font(.system(size: 19, weight: .semibold)).foregroundStyle(Brand.text).onBackdrop()
                Spacer()
                Button { PanelController.shared.toggleSide(nil) } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Brand.muted).onBackdrop().frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .help(L("Close"))
            }
            .padding(.horizontal, 2)
            if ui.sideContent == .internet { InternetPane() } else if ui.sideContent == .updates { UpdatesPane() } else if ui.sideContent == .snapping { SnappingQuickPane() } else { SettingsPane() }
        }
        .padding(.horizontal, 14)
        .padding(.top, 16)
        .padding(.bottom, 16)
        .frame(width: 340)
        .fixedSize(horizontal: false, vertical: true)
        .panelGlass(cornerRadius: 24)
        .id(themes.token)
        .padding(PanelMetrics.shadowPad)
        .background(GeometryReader { g in
            Color.clear.onChange(of: g.size) { DispatchQueue.main.async { PanelController.shared.layoutSide() } }
        })
        .environment(\.colorScheme, Brand.isLight ? .light : .dark)
        .tint(Brand.toggleTint)
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(Brand.muted).onBackdrop().padding(.horizontal, 2)
    }
}

/// Quick settings shown next to the panel. Everything else lives in the main window.
struct SettingsPane: View {
    @EnvironmentObject var manager: DisplayManager

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: L("Display"))
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    if manager.displays.isEmpty {
                        Text(L("No display detected")).font(.system(size: 12.5)).foregroundStyle(Brand.cardMuted)
                    }
                    ForEach(manager.displays) { d in
                        let on = d.key == manager.selected?.key
                        Button { manager.selectedKey = d.key } label: {
                            HStack(spacing: 8) {
                                Image(systemName: d.kind.symbol).font(.system(size: 13)).foregroundStyle(on ? Brand.cardValue : Brand.cardIcon).frame(width: 20)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(d.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Brand.cardText)
                                    if let m = d.current {
                                        Text(verbatim: "\(m.res.width) × \(m.res.height) · \(m.refresh) Hz" + (d.hdrSupported ? (d.hdrOn ? L(" · HDR on") : L(" · HDR off")) : ""))
                                            .font(.system(size: 11.5, weight: .medium).monospacedDigit()).foregroundStyle(Brand.cardValue)
                                    }
                                }
                                Spacer(minLength: 0)
                                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Brand.cardValue : Brand.cardMuted)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .arrive(0, .side)

            if let d = manager.selected {
                OptimalCard(display: d).arrive(1, .side)
            }

            SectionLabel(text: L("Colour palette")).padding(.top, 2)
            PalettePicker().arrive(2, .side)

            SectionLabel(text: L("Language")).padding(.top, 2)
            Card { LanguageMenuRow() }.arrive(3, .side)

            SectionLabel(text: L("Keys and startup")).padding(.top, 2)
            KeysAndStartupCard().arrive(3, .side)

            Button { MainWindowController.shared.show() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "macwindow")
                    Text(L("Open OneDisplay for all settings"))
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Brand.icon).onBackdrop()
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
    }
}

/// Row with a menu for choosing how far one key press moves a level.
/// Language picker in the palette's look: "System" follows macOS, the rest are listed by their own names.
struct LanguageMenuRow: View {
    @ObservedObject private var store = LanguageStore.shared

    private var current: String {
        store.choice == LanguageStore.systemChoice ? L("System (%@)", Language.system.nativeName) : store.language.nativeName
    }

    var body: some View {
        HStack {
            Image(systemName: "globe").font(.system(size: 13)).foregroundStyle(Brand.cardIcon).frame(width: 20)
            Text(L("Interface language")).font(.system(size: 12.5)).foregroundStyle(Brand.cardText)
            Spacer()
            Menu {
                Button { store.choice = LanguageStore.systemChoice } label: {
                    Label(L("System (%@)", Language.system.nativeName), systemImage: store.choice == LanguageStore.systemChoice ? "checkmark" : "")
                }
                Divider()
                ForEach(Language.allCases) { language in
                    Button { store.choice = language.rawValue } label: {
                        Label(language.nativeName, systemImage: store.choice == language.rawValue ? "checkmark" : "")
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(current).font(.system(size: 12, weight: .medium))
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(Brand.cardControlText)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Brand.cardControl, in: Capsule())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .fixedSize()
        }
    }
}

struct StepMenuRow: View {
    let title: String
    @Binding var step: Int

    var body: some View {
        HStack {
            Text(title).font(.system(size: 12.5)).foregroundStyle(Brand.cardText)
            Spacer()
            Menu {
                ForEach(KeySettings.volumeSteps, id: \.self) { value in
                    Button { step = value } label: { Label(KeySettings.label(forStep: value), systemImage: step == value ? "checkmark" : "") }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(step == 0 ? L("16 steps") : "\(step)%").font(.system(size: 12, weight: .medium))
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(Brand.cardControlText)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Brand.cardControl, in: Capsule())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .fixedSize()
        }
    }
}

struct KeysAndStartupCard: View {
    @AppStorage("restoreOnWake") var restoreOnWake = true
    @ObservedObject private var keys = KeySettings.shared
    @ObservedObject private var ui = PanelState.shared

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 9) {
                CardToggle(title: L("Volume keys control the monitor"), isOn: $keys.volume)
                StepMenuRow(title: L("Volume key step"), step: $keys.volumeStep)
                CardToggle(title: L("Brightness keys control the monitor"), isOn: $keys.brightness)
                StepMenuRow(title: L("Brightness key step"), step: $keys.brightnessStep)
                Text(L("With these on, OneDisplay handles the keys and shows its own indicator. Keys need Accessibility access, requested only when you turn them on."))
                    .font(.system(size: 11)).foregroundStyle(Brand.cardMuted).fixedSize(horizontal: false, vertical: true)
                if (keys.brightness || keys.volume) && !ui.trusted {
                    Button(L("Open Accessibility settings")) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Brand.cardAction)
                }
                Divider().overlay(Brand.cardMuted.opacity(0.35))
                CardToggle(title: L("Restore levels after wake"), isOn: $restoreOnWake)
                CardToggle(title: L("Launch at login"), isOn: $ui.loginItem)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .mediaKeysChanged)) { _ in ui.trusted = AXIsProcessTrusted() }
    }
}

/// Palette chips: three swatches (dominant, supporting, accent) and the name. The active one is outlined.
/// Premium palettes are listed in their own group below the standard ones.
struct PalettePicker: View {
    @ObservedObject private var themes = ThemeStore.shared
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(themes.standardChoices) { chip($0) }
            }
            HStack(spacing: 5) {
                Image(systemName: "sparkles").font(.system(size: 11, weight: .semibold))
                Text(L("Premium")).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Brand.status).onBackdrop()
            .padding(.horizontal, 2)
            .padding(.top, 2)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(Theme.premiumSet) { chip($0) }
            }
            HStack(spacing: 5) {
                Image(systemName: "globe").font(.system(size: 11, weight: .semibold))
                Text(L("Countries")).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Brand.status).onBackdrop()
            .padding(.horizontal, 2)
            .padding(.top, 2)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(Theme.countries) { chip($0) }
            }
        }
    }

    private func chip(_ theme: Theme) -> some View {
        let on = theme.id == themes.id
        return Button { themes.id = theme.id } label: {
            HStack(spacing: 7) {
                HStack(spacing: -5) {
                    ForEach(0..<3, id: \.self) { i in
                        Circle().fill(theme.swatches[i]).frame(width: 15, height: 15)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
                    }
                }
                Text(L(theme.name)).font(.system(size: 11.5, weight: on ? .semibold : .regular)).foregroundStyle(Brand.cardText).lineLimit(1).minimumScaleFactor(0.68)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .frame(height: 32)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(on ? Brand.state : Brand.cardEdgeBottom, lineWidth: on ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L(theme.name))
    }
}

struct OptimalCard: View {
    @ObservedObject var display: Display
    @ObservedObject private var ui = PanelState.shared

    var body: some View {
        let shown = ui.optimalFor == display.key
        let plan = display.optimalPlan()
        Card {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "wand.and.stars").font(.system(size: 14)).foregroundStyle(Brand.cardIcon).frame(width: 20)
                    Text(L("Optimal setup")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Brand.cardText)
                    Spacer()
                }
                if shown {
                    ForEach(plan.items) { item in
                        HStack {
                            Image(systemName: item.ok ? "checkmark.circle.fill" : "arrow.right.circle.fill")
                                .foregroundStyle(item.ok ? Brand.cardIcon : Brand.cardValue).font(.system(size: 12))
                            Text(item.id).font(.system(size: 12.5)).foregroundStyle(Brand.cardText)
                            Spacer()
                            Text(verbatim: item.value).font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(item.ok ? Brand.cardMuted : Brand.cardValue)
                        }
                    }
                } else {
                    Text(L("Native resolution, highest refresh rate, HDR where supported."))
                        .font(.system(size: 11.5)).foregroundStyle(Brand.cardMuted).fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Text(shown ? (plan.isOptimal ? L("Already optimal") : L("Changes suggested")) : " ")
                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Brand.cardValue)
                    Spacer()
                    if shown && !plan.isOptimal {
                        SmallButton(title: L("Apply"), primary: true) { display.applyOptimal() }
                    } else {
                        SmallButton(title: shown ? L("Detect again") : L("Detect")) {
                            display.reloadModes()
                            display.hdrOn = HDR.enabled(display.id)
                            ui.optimalFor = display.key
                        }
                    }
                }
            }
        }
    }
}

/// Checkbox whose label follows the palette. A plain Toggle label ignores the card text colour.
struct CardToggle: View {
    let title: String
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title).font(.system(size: 12.5)).foregroundStyle(Brand.cardText)
        }
        .toggleStyle(.checkbox)
    }
}

struct SmallButton: View {
    let title: String
    var primary = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(primary ? Brand.onAccent : Brand.cardControlText)
                .padding(.horizontal, 11).frame(height: 26).controlGlass(fill: primary ? Brand.accent : Brand.cardControl)
        }
        .buttonStyle(.plain)
    }
}

struct UpdatesPane: View {
    @AppStorage("autoUpdateCheck") var autoCheck = true
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "shippingbox").font(.system(size: 14)).foregroundStyle(Brand.cardIcon).frame(width: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("OneDisplay").font(.system(size: 13, weight: .semibold)).foregroundStyle(Brand.cardText)
                            Text(verbatim: L("Version %@", appVersion)).font(.system(size: 11.5, weight: .medium).monospacedDigit()).foregroundStyle(Brand.cardValue)
                        }
                        Spacer()
                    }
                    Text(updater.status ?? L("Updates are published as GitHub releases."))
                        .font(.system(size: 11.5)).foregroundStyle(Brand.cardMuted).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Spacer()
                        if updater.available != nil {
                            SmallButton(title: L("View update"), primary: true) { UpdateWindowController.shared.show() }
                        }
                        SmallButton(title: L("Check now"), primary: updater.available == nil) { updater.check(manual: true) }
                    }
                }
            }
            Card {
                CardToggle(title: L("Check for updates automatically"), isOn: $autoCheck)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Brand.cardText)
            }
        }
    }
}

struct DisplaySection: View {
    @ObservedObject var display: Display
    /// Which surface this section sits on, for the entrance animation.
    var arriveGroup: ArriveGroup = .panel
    @ObservedObject private var snap = SnapStore.shared
    @AppStorage("allRatios") var allRatios = false

    private let inputs: [(String, UInt16)] = [("DisplayPort 1", 15), ("DisplayPort 2", 16), ("HDMI 1", 17), ("HDMI 2", 18), ("USB-C", 27)]
    private var statusText: String {
        switch display.control {
        case .system: return display.isBuiltin ? L("Built-in") : L("System")
        case .ddc: return "DDC"
        case .software: return L("Software")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: display.kind.symbol).foregroundStyle(Brand.icon).onBackdrop()
                Text(display.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Brand.text).onBackdrop()
                Text(verbatim: statusText).font(.system(size: 11, weight: .medium)).foregroundStyle(Brand.status).onBackdrop()
                Spacer()
            }
            .padding(.horizontal, 2)

            Card {
                VStack(spacing: 12) {
                    LevelRow(symbol: "sun.max.fill", title: L("Brightness"), value: Binding(get: { display.brightness }, set: { display.setBrightness($0) }))
                    if display.hasVolume {
                        LevelRow(symbol: display.muted || display.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", title: L("Volume"),
                                 value: Binding(get: { display.volume }, set: { display.setVolume($0) }),
                                 trailing: AnyView(
                                    Button { display.setMuted(!display.muted) } label: {
                                        Image(systemName: display.muted ? "speaker.slash.circle.fill" : "speaker.slash.circle")
                                            .font(.system(size: 15))
                                            .foregroundStyle(display.muted ? Brand.cardValue : Brand.cardMuted)
                                    }
                                    .buttonStyle(.plain)
                                    .help(display.muted ? L("Unmute") : L("Mute"))))
                    }
                }
            }
            .arrive(0, arriveGroup)

            HStack(spacing: 8) {
                Menu {
                    let fav = display.favorites
                    let pinned = display.resolutions(allRatios: true).filter { fav.contains($0.token) }
                    if !pinned.isEmpty {
                        Section(L("Favorites")) { ForEach(pinned, id: \.self) { resButton($0) } }
                    }
                    Section(allRatios ? L("All") : L("Native aspect ratio")) {
                        ForEach(display.resolutions(allRatios: allRatios).filter { !fav.contains($0.token) }, id: \.self) { resButton($0) }
                    }
                    Divider()
                    Toggle(L("Show all aspect ratios"), isOn: $allRatios)
                    if let cur = display.current?.res {
                        Button(fav.contains(cur.token) ? L("Remove current from favorites") : L("Add current to favorites")) { display.toggleFavorite(cur) }
                    }
                } label: {
                    Tile(symbol: "rectangle.expand.vertical", title: L("Resolution"), value: display.current?.res.label ?? "?", action: L("Change"))
                }
                .tileMenu()
                .arrive(1, arriveGroup)

                if let cur = display.current {
                    Menu {
                        ForEach(display.refreshRates(for: cur.res), id: \.self) { r in
                            Button { apply(cur.res, r) } label: { Label("\(r) Hz", systemImage: r == cur.refresh ? "checkmark" : "") }
                        }
                    } label: {
                        Tile(symbol: "speedometer", title: L("Refresh Rate"), value: "\(cur.refresh) Hz", action: L("Change"))
                    }
                    .tileMenu()
                    .arrive(2, arriveGroup)
                }
            }

            if display.hdrSupported || display.ddc != nil {
                HStack(spacing: 8) {
                    if display.hdrSupported {
                        Button { display.setHDR(!display.hdrOn) } label: {
                            Tile(symbol: "sparkles.tv", title: "HDR", value: display.hdrOn ? L("On") : L("Off"),
                                 action: display.hdrOn ? L("Turn Off") : L("Turn On"), highlighted: display.hdrOn)
                        }
                        .buttonStyle(.plain)
                        .arrive(3, arriveGroup)
                    }
                    if display.ddc != nil {
                        Menu {
                            ForEach(inputs, id: \.1) { item in Button(item.0) { display.setInput(item.1) } }
                        } label: {
                            Tile(symbol: "cable.connector", title: L("Input"), value: L("Video source"), action: L("Switch"))
                        }
                        .tileMenu()
                        .arrive(4, arriveGroup)
                    }
                }
            }
            HStack(spacing: 8) {
                // Window snapping is not tied to one display, but its layout is chosen per display and Desktop.
                Button {
                    if PanelController.shared.visible { PanelController.shared.toggleSide(.snapping) } else { MainWindowController.shared.show(section: .snapping) }
                } label: {
                    Tile(symbol: "rectangle.split.3x1", title: L("Window Snapping"),
                         value: snap.enabled ? L(snap.effective(display: display.key, desktop: Desktops.current(for: display.id)?.uuid).name) : L("Off"),
                         action: L("Open"), highlighted: snap.enabled)
                }
                .buttonStyle(.plain)
                .arrive(5, arriveGroup)
                InternetTile(inPanel: arriveGroup == .panel).arrive(6, arriveGroup)
            }
            if display.control == .software {
                Text(L("This monitor does not respond to DDC, so brightness is dimmed in software.")).font(.caption).foregroundStyle(Brand.muted).onBackdrop()
            }
        }
    }

    private func resButton(_ r: Resolution) -> some View {
        Button { apply(r, nil) } label: { Label(r.label, systemImage: display.current?.res == r ? "checkmark" : "") }
    }

    private func apply(_ r: Resolution, _ refresh: Int?) {
        if let m = display.bestMode(r, refresh: refresh) { display.setMode(m) }
    }
}

/// Tile: icon, title, value and an action in the corner.
struct Tile: View {
    let symbol: String
    let title: String
    let value: String
    let action: String
    var highlighted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(highlighted ? Brand.state : Brand.cardIcon).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Brand.cardText).lineLimit(1).minimumScaleFactor(0.7)
                    Text(verbatim: value).lineLimit(1).minimumScaleFactor(0.7).font(.system(size: 11.5, weight: .medium).monospacedDigit()).foregroundStyle(highlighted ? Brand.state : Brand.cardValue)
                }
                Spacer(minLength: 0)
            }
            Text(action).font(.system(size: 12, weight: .semibold)).foregroundStyle(Brand.cardAction).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPane(cornerRadius: 14, accent: highlighted)
        .shine(cornerRadius: 14)
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

extension View {
    func tileMenu() -> some View {
        self.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    }
}

struct LevelRow: View {
    let symbol: String
    let title: String
    @Binding var value: Double
    var trailing: AnyView? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Brand.cardText)
                Spacer()
                Text(verbatim: "\(Int((value * 100).rounded()))%").font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(Brand.cardValue)
                if let trailing { trailing }
            }
            BrandSlider(symbol: symbol, value: $value)
        }
    }
}

/// Control Center style slider: brass fill with the icon inside.
struct BrandSlider: View {
    let symbol: String
    @Binding var value: Double
    private let height: CGFloat = 24

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let fill = height + (w - height) * value
            ZStack(alignment: .leading) {
                Capsule().fill(Brand.track)
                Capsule().fill(Brand.accent).frame(width: fill)
                Circle().fill(Color.white).frame(width: height - 4, height: height - 4).offset(x: fill - height + 2)
                    .shadow(color: .black.opacity(0.25), radius: 1.5, y: 0.5)
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(Brand.onAccent).frame(width: height, height: height)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { e in
                value = min(max((e.location.x - height / 2) / (w - height), 0), 1)
            })
        }
        .frame(height: height)
    }
}

// MARK: Liquid Glass

extension View {
    /// Panel surface: Liquid Glass over the palette colour on macOS 26 and later, a tinted material before that.
    /// Premium palettes draw their illustration instead.
    @ViewBuilder func panelGlass(cornerRadius: CGFloat, shadow: Bool = true, imageAlignment: Alignment = .center) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let drop = shape.fill(Color.black.opacity(shadow ? 0.5 : 0)).shadow(color: .black.opacity(shadow ? 0.45 : 0), radius: 14, y: 6)
        if let image = Brand.backgroundImage {
            self.background(alignment: imageAlignment) { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
                .clipShape(shape)
                .overlay(shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.4), Color.white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .background(drop)
        } else if #available(macOS 26.0, *) {
            // A wash of the palette colour sits between the glass and the content, so the colour holds
            // whatever is behind the panel. A glass tint alone drifts towards the backdrop hue.
            self.background(Brand.bg.opacity(0.94), in: shape)
                .glassEffect(.regular, in: shape)
                .background(drop)
        } else {
            self.background(Brand.bg.opacity(0.80), in: shape)
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(Brand.text.opacity(0.14), lineWidth: 1))
        }
    }

    /// For text and icons that sit directly on the panel background. Over an illustrated background they
    /// get a soft halo in the palette's ground colour, so they stay readable on bright parts of the
    /// picture such as foam, ribbons or glow. Plain palettes are left untouched.
    @ViewBuilder func onBackdrop() -> some View {
        if Brand.backgroundImage != nil {
            self.shadow(color: Brand.bg.opacity(0.95), radius: 1.2)
                .shadow(color: Brand.bg.opacity(0.8), radius: 4)
                .shadow(color: Brand.bg.opacity(0.55), radius: 9)
        } else {
            self
        }
    }

    /// Content pane inside the panel. Glass is not stacked on glass: a faint fill and a lit top edge read as a pane.
    func glassPane(cornerRadius: CGFloat, accent: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(Brand.card, in: shape)
            .overlay(shape.strokeBorder(
                LinearGradient(colors: accent ? [Brand.state.opacity(0.95), Brand.state.opacity(0.45)]
                                              : [Brand.cardEdgeTop, Brand.cardEdgeBottom],
                               startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }

    /// Small interactive control (footer and card buttons) with the given fill under the glass.
    @ViewBuilder func controlGlass(fill: Color) -> some View {
        if #available(macOS 26.0, *) {
            self.background(fill, in: Capsule()).glassEffect(.regular.interactive(), in: Capsule())
        } else {
            self.background(fill, in: Capsule())
        }
    }
}

// MARK: Shine

/// A streak of light that sweeps across a control when the pointer enters it. Premium palettes only.
/// Built on AppKit so it needs no SwiftUI view state and never intercepts clicks.
struct ShineOverlay: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> ShineView { ShineView(cornerRadius: cornerRadius) }
    func updateNSView(_ view: ShineView, context: Context) {}

    final class ShineView: NSView {
        private let streak = CAGradientLayer()

        init(cornerRadius: CGFloat) {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.cornerRadius = cornerRadius
            layer?.cornerCurve = .continuous
            layer?.masksToBounds = true
            streak.colors = [NSColor.white.withAlphaComponent(0).cgColor, NSColor.white.withAlphaComponent(0.5).cgColor, NSColor.white.withAlphaComponent(0).cgColor]
            streak.startPoint = CGPoint(x: 0, y: 0.5)
            streak.endPoint = CGPoint(x: 1, y: 0.5)
            streak.opacity = 0
            streak.setAffineTransform(CGAffineTransform(a: 1, b: 0, c: -0.35, d: 1, tx: 0, ty: 0))
            layer?.addSublayer(streak)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
        }

        override func mouseEntered(with event: NSEvent) {
            let w = bounds.width, h = bounds.height
            let band = max(w * 0.45, 28)
            streak.bounds = CGRect(x: 0, y: 0, width: band, height: h * 1.6)
            let move = CABasicAnimation(keyPath: "position")
            move.fromValue = CGPoint(x: -band, y: h / 2)
            move.toValue = CGPoint(x: w + band, y: h / 2)
            move.duration = 0.65
            move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            let show = CABasicAnimation(keyPath: "opacity")
            show.fromValue = 1
            show.toValue = 1
            show.duration = 0.65
            streak.add(move, forKey: "sweep")
            streak.add(show, forKey: "show")
        }
    }
}

extension View {
    @ViewBuilder func shine(cornerRadius: CGFloat) -> some View {
        if Brand.premium { self.overlay(ShineOverlay(cornerRadius: cornerRadius)) } else { self }
    }
}

// MARK: Entrance animation

enum ArriveGroup { case panel, side, main }

/// Cards and tiles arrive a moment after their surface opens: a short slide from the right with a fade,
/// each item slightly later than the one before it.
struct Arrive: ViewModifier {
    let index: Int
    let group: ArriveGroup
    @ObservedObject private var ui = PanelState.shared

    func body(content: Content) -> some View {
        let shown = group == .panel ? ui.panelArrived : (group == .side ? ui.sideArrived : ui.mainArrived)
        content
            .opacity(shown ? 1 : 0)
            .offset(x: shown ? 0 : 34)
            .animation(.spring(response: 0.5, dampingFraction: 0.82).delay(0.09 + Double(index) * 0.07), value: shown)
    }
}

extension View {
    func arrive(_ index: Int, _ group: ArriveGroup) -> some View { modifier(Arrive(index: index, group: group)) }
}
