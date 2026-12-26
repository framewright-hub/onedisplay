import AppKit
import SwiftUI
import ServiceManagement

let appVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "dev"

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ note: Notification) {
        UserDefaults.standard.register(defaults: ["restoreOnWake": true])
        _ = Internet.shared // Collect up to one minute before the panel opens.
        DisplayManager.shared.reload()
        MediaKeys.shared.sync()
        SnapEngine.shared.sync()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
            SnapStore.shared.desktopTick += 1
        }

        NSApp.mainMenu = makeMainMenu()
        // A new interface language: rebuild the views, the menu bar and the settings window.
        NotificationCenter.default.addObserver(forName: .languageChanged, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            ThemeStore.shared.languageDidChange()
            NSApp.mainMenu = self.makeMainMenu()
            // Deferred, so the picker that triggered the change is not torn down in the middle of its own action.
            Timer.scheduledTimer(withTimeInterval: 0.05, repeats: false) { _ in SettingsWindowController.shared.rebuildForLanguage() }
        }
        // ONEDISPLAY_LANG_SWITCH=<code> changes the language shortly after launch without saving it, to check live switching.
        if let code = ProcessInfo.processInfo.environment["ONEDISPLAY_LANG_SWITCH"] {
            Timer.scheduledTimer(withTimeInterval: 1.4, repeats: false) { _ in LanguageStore.shared.preview(code) }
        }
        // Quiet check for a newer release, a few seconds after launch and at most once a day.
        if ProcessInfo.processInfo.environment["ONEDISPLAY_SNAPSHOT"] == nil {
            Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { _ in Updater.shared.checkAutomaticallyIfDue() }
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = UltrawideGlyph.statusImage()
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        statusItem = item

        CGDisplayRegisterReconfigurationCallback({ _, flags, _ in
            if !flags.contains(.beginConfigurationFlag) { DispatchQueue.main.async { DisplayManager.shared.scheduleReload() } }
        }, nil)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in
            guard UserDefaults.standard.bool(forKey: "restoreOnWake") else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { DisplayManager.shared.displays.forEach { $0.reapply() } }
        }

        if showWindowOnLaunch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { PanelController.shared.show(on: nil) }
        }
        // ONEDISPLAY_SNAPSHOT_MAIN=<section> or ONEDISPLAY_SNAPSHOT_PREFS=<tab index> capture those windows instead.
        let env = ProcessInfo.processInfo.environment
        // ONEDISPLAY_SNAPSHOT_ARRIVE=1 opens the panel and saves frames taken shortly after, to check the entrance animation.
        if let path = env["ONEDISPLAY_SNAPSHOT"], env["ONEDISPLAY_SNAPSHOT_ARRIVE"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                PanelController.shared.show(on: nil)
                var last = 0.0
                for (i, t) in [0.12, 0.22, 0.32, 0.45, 0.9].enumerated() {
                    RunLoop.current.run(until: Date().addingTimeInterval(t - last))
                    last = t
                    PanelController.shared.captureFrame(to: path.replacingOccurrences(of: ".png", with: "-\(i).png"))
                }
                exit(0)
            }
            return
        }
        // ONEDISPLAY_SNAPSHOT_UPDATE=1 shows the update window with the latest release, whatever its version.
        if let path = env["ONEDISPLAY_SNAPSHOT"], env["ONEDISPLAY_SNAPSHOT_UPDATE"] != nil {
            Updater.fetchLatest { found, _ in
                Updater.shared.release = found
                if env["ONEDISPLAY_SNAPSHOT_UPDATE"] == "failed" { Updater.shared.stage = .failed(L("The download does not match its checksum.")) }
                UpdateWindowController.shared.show()
                RunLoop.current.run(until: Date().addingTimeInterval(1.5))
                typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
                if let number = UpdateWindowController.shared.window?.windowNumber, let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
                   let img = unsafeBitCast(sym, to: Fn.self)(.null, 1 << 3, UInt32(number), 1 << 0)?.takeRetainedValue() {
                    try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                }
                exit(0)
            }
            return
        }
        // ONEDISPLAY_SNAPSHOT_COLLAPSE=1 opens the main window, collapses the sidebar and saves frames of the animation.
        if let path = env["ONEDISPLAY_SNAPSHOT"], env["ONEDISPLAY_SNAPSHOT_COLLAPSE"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                let was = PanelState.shared.sidebarCollapsed
                PanelState.shared.sidebarCollapsed = false
                MainWindowController.shared.show(section: .displays)
                RunLoop.current.run(until: Date().addingTimeInterval(1.6))
                PanelState.shared.toggleSidebar()
                var last = 0.0
                typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
                let fn = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage")!, to: Fn.self)
                for (i, t) in [0.04, 0.10, 0.16, 0.22, 0.4].enumerated() {
                    RunLoop.current.run(until: Date().addingTimeInterval(t - last))
                    last = t
                    if let number = MainWindowController.shared.window?.windowNumber, let img = fn(.null, 1 << 3, UInt32(number), 1 << 0)?.takeRetainedValue() {
                        try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-\(i).png")))
                    }
                }
                PanelState.shared.sidebarCollapsed = was
                exit(0)
            }
            return
        }
        // ONEDISPLAY_SNAPSHOT_GLYPH=1 writes the menu bar icon, enlarged, for checking its shape.
        if let path = env["ONEDISPLAY_SNAPSHOT"], env["ONEDISPLAY_SNAPSHOT_GLYPH"] != nil {
            let glyph = UltrawideGlyph.statusImage()
            let scale: CGFloat = 10
            let big = NSImage(size: NSSize(width: glyph.size.width * scale, height: glyph.size.height * scale))
            big.lockFocus()
            NSColor.white.setFill()
            NSRect(origin: .zero, size: big.size).fill()
            glyph.draw(in: NSRect(origin: .zero, size: big.size))
            big.unlockFocus()
            if let tiff = big.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            exit(0)
        }
        if let path = env["ONEDISPLAY_SNAPSHOT"], env["ONEDISPLAY_SNAPSHOT_MAIN"] != nil || env["ONEDISPLAY_SNAPSHOT_PREFS"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                var number: Int?
                if env["ONEDISPLAY_SIDEBAR"] == "collapsed" { PanelState.shared.sidebarCollapsed = true }
                if env["ONEDISPLAY_SIDEBAR"] == "expanded" { PanelState.shared.sidebarCollapsed = false }
                if let section = env["ONEDISPLAY_SNAPSHOT_MAIN"] {
                    MainWindowController.shared.show(section: MainSection(rawValue: section) ?? .displays)
                    number = MainWindowController.shared.window?.windowNumber
                } else {
                    SettingsWindowController.shared.show(tab: Int(env["ONEDISPLAY_SNAPSHOT_PREFS"] ?? "0"))
                    number = SettingsWindowController.shared.windowNumber
                }
                RunLoop.current.run(until: Date().addingTimeInterval(2.8))
                // The settings window is rebuilt when the language changes, so its number is read again here.
                if env["ONEDISPLAY_SNAPSHOT_MAIN"] == nil { number = SettingsWindowController.shared.windowNumber }
                typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
                if let number, let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
                   let img = unsafeBitCast(sym, to: Fn.self)(.null, 1 << 3, UInt32(number), 1 << 0)?.takeRetainedValue() {
                    try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                }
                exit(0)
            }
            return
        }
        // Diagnostics: saves the panel to a PNG without needing screen recording permission.
        // ONEDISPLAY_SNAPSHOT_HUD=volume|brightness shows the level indicator and captures the centre of the screen.
        if let path = ProcessInfo.processInfo.environment["ONEDISPLAY_SNAPSHOT"], ProcessInfo.processInfo.environment["ONEDISPLAY_SNAPSHOT_HUD"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                let kind: HUDKind = ProcessInfo.processInfo.environment["ONEDISPLAY_SNAPSHOT_HUD"] == "brightness" ? .brightness : .volume
                HUD.shared.show(kind, value: kind == .volume ? 0.4 : 0.8, display: DisplayManager.shared.selected, on: NSScreen.main)
                RunLoop.current.run(until: Date().addingTimeInterval(0.5))
                typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
                if let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), let b = NSScreen.main?.frame,
                   let img = unsafeBitCast(sym, to: Fn.self)(CGRect(x: b.midX - 210, y: b.midY - 110, width: 420, height: 220), 1, 0, 0)?.takeRetainedValue() {
                    try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                }
                exit(0)
            }
        } else if let path = ProcessInfo.processInfo.environment["ONEDISPLAY_SNAPSHOT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { PanelController.shared.snapshot(to: path); exit(0) }
        }
    }

    func applicationWillTerminate(_ notification: Notification) { Internet.shared.cancel() }

    /// Clicking the Dock icon (shown while a window is open) brings the main window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainWindowController.shared.show()
        return false
    }

    @objc private func openMainWindow() { MainWindowController.shared.show() }
    @objc private func openSettings() { SettingsWindowController.shared.show() }
    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: NSAttributedString(string: "by Framewright", attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])])
    }

    /// Menu bar shown while a regular window is open.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let app = NSMenu()
        app.addItem(withTitle: L("About OneDisplay"), action: #selector(showAbout), keyEquivalent: "").target = self
        app.addItem(.separator())
        app.addItem(withTitle: L("Settings…"), action: #selector(openSettings), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: L("Hide OneDisplay"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: L("Quit OneDisplay"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app
        main.addItem(appItem)
        let windowItem = NSMenuItem()
        let window = NSMenu(title: L("Window"))
        window.addItem(withTitle: "OneDisplay", action: #selector(openMainWindow), keyEquivalent: "0").target = self
        window.addItem(.separator())
        window.addItem(withTitle: L("Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: L("Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = window
        main.addItem(windowItem)
        NSApp.windowsMenu = window
        return main
    }

    @objc private func togglePanel() {
        PanelController.shared.toggle(on: statusItem?.button?.window?.screen)
    }
}

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Custom panel window: top right corner of the screen, slides in from the right, closes on outside click or Esc.
final class PanelController {
    static let shared = PanelController()
    private let panel: KeyPanel
    private let hosting: NSHostingView<AnyView>
    private let sidePanel: KeyPanel
    private let sideHosting: NSHostingView<AnyView>
    private var sideVisible = false
    private var screen: NSScreen?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private(set) var visible = false
    private let margin: CGFloat = 10 - PanelMetrics.shadowPad

    private init() {
        panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hosting = NSHostingView(rootView: AnyView(PanelView().environmentObject(DisplayManager.shared)))
        panel.contentView = hosting

        sidePanel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        sidePanel.level = .popUpMenu
        sidePanel.isOpaque = false
        sidePanel.backgroundColor = .clear
        sidePanel.hasShadow = false
        sidePanel.isMovable = false
        sidePanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        sideHosting = NSHostingView(rootView: AnyView(SidePanelView().environmentObject(DisplayManager.shared)))
        sidePanel.contentView = sideHosting
    }

    // MARK: Side window

    /// Frame of the side window: left of the main panel, tops aligned, 8 pt between the visible edges.
    private func sideFrame() -> NSRect {
        let main = targetFrame()
        let size = sideHosting.fittingSize
        let pad = PanelMetrics.shadowPad
        return NSRect(x: main.minX + 2 * pad - 8 - size.width, y: main.maxY - size.height, width: size.width, height: size.height)
    }

    /// Opens the given pane, switches to it, or closes the side window when it is already showing (or nil is passed).
    func toggleSide(_ pane: SidePane?) {
        let state = PanelState.shared
        guard let pane, !(sideVisible && state.side == pane) else {
            guard sideVisible else { return }
            sideVisible = false
            // Only the footer highlight is cleared here. The window keeps drawing the pane it showed
            // (sideContent) while it fades out, otherwise an empty state would flash as Settings.
            state.side = nil
            var end = sidePanel.frame
            end.origin.x += 48
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.18
                sidePanel.animator().setFrame(end, display: true)
                sidePanel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                if self?.sideVisible == false { self?.sidePanel.orderOut(nil) }
            })
            return
        }
        state.trusted = AXIsProcessTrusted()
        state.side = pane
        state.sideContent = pane
        state.replay(.side)
        guard !sideVisible else { RunLoop.main.perform { self.layoutSide() }; return }
        sideVisible = true
        // Show the window one run loop turn later, once SwiftUI has drawn the new pane. Showing it
        // straight away put the previous pane on screen for a frame. RunLoop.perform, unlike a main
        // queue dispatch, also runs inside a nested run loop.
        RunLoop.main.perform { [self] in
            guard sideVisible else { return }
            sideHosting.layoutSubtreeIfNeeded()
            let end = sideFrame()
            var start = end
            start.origin.x += 48
            sidePanel.setFrame(start, display: true)
            sidePanel.alphaValue = 0
            sidePanel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.26
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
                sidePanel.animator().setFrame(end, display: true)
                sidePanel.animator().alphaValue = 1
            }
        }
    }

    func layoutSide() {
        guard sideVisible else { return }
        sidePanel.setFrame(sideFrame(), display: true, animate: false)
    }

    func toggle(on screen: NSScreen?) { visible ? hide() : show(on: screen) }

    private func targetFrame() -> NSRect {
        let s = screen ?? NSScreen.main ?? NSScreen.screens[0]
        let size = hosting.fittingSize
        let vf = s.visibleFrame
        return NSRect(x: vf.maxX - size.width - margin, y: vf.maxY - size.height - margin, width: size.width, height: size.height)
    }

    func show(on screen: NSScreen?) {
        self.screen = screen ?? self.screen ?? NSScreen.main
        DisplayManager.shared.displays.forEach { d in DispatchQueue.global(qos: .userInitiated).async { d.readHardware() } }
        PanelState.shared.trusted = AXIsProcessTrusted()
        PanelState.shared.replay(.panel)
        let end = targetFrame()
        var start = end
        start.origin.x += end.width
        panel.setFrame(start, display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        visible = true
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            panel.animator().setFrame(end, display: true)
            panel.animator().alphaValue = 1
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.hide() }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53 {
                if self?.sideVisible == true { self?.toggleSide(nil) } else { self?.hide() }
                return nil
            }
            return e
        }
    }

    func hide() {
        guard visible else { return }
        visible = false
        if sideVisible {
            sideVisible = false
            PanelState.shared.side = nil
            sidePanel.orderOut(nil)
        }
        if let m = globalMonitor { NSEvent.removeMonitor(m) }
        if let m = localMonitor { NSEvent.removeMonitor(m) }
        globalMonitor = nil
        localMonitor = nil
        var end = panel.frame
        end.origin.x += end.width
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(end, display: true)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            if self?.visible == false { self?.panel.orderOut(nil) }
        })
    }

    /// Content height changed: keep the window pinned to the top right corner.
    func contentSizeChanged() {
        guard visible else { return }
        panel.setFrame(targetFrame(), display: true, animate: false)
        layoutSide()
    }

    /// Saves the panel as it is right now, without waiting for animations.
    func captureFrame(to path: String) {
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
              let img = unsafeBitCast(sym, to: Fn.self)(.null, 1 << 3, UInt32(panel.windowNumber), 1 << 0)?.takeRetainedValue() else { return }
        try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    func snapshot(to path: String) {
        let env = ProcessInfo.processInfo.environment
        if !visible { show(on: nil) }
        panel.alphaValue = 1
        panel.setFrame(targetFrame(), display: true)
        // ONEDISPLAY_SNAPSHOT_SIDE=settings|updates|snapping|internet also opens the side window and captures both.
        if let side = env["ONEDISPLAY_SNAPSHOT_SIDE"] {
            toggleSide(side == "internet" ? .internet : side == "updates" ? .updates : (side == "snapping" ? .snapping : .settings))
            if env["ONEDISPLAY_SNAPSHOT_DETECT"] != nil, let d = DisplayManager.shared.selected { PanelState.shared.optimalFor = d.key }
            RunLoop.current.run(until: Date().addingTimeInterval(0.7))
            sidePanel.alphaValue = 1
            layoutSide()
        }
        let union = sideVisible ? panel.frame.union(sidePanel.frame) : panel.frame
        // ONEDISPLAY_SNAPSHOT_TEST_BG=1 puts a white and yellow test card behind the panels to check colour stability.
        var card: NSWindow?
        let wide = sideVisible || env["ONEDISPLAY_SNAPSHOT_TEST_BG"] != nil || env["ONEDISPLAY_SNAPSHOT_BACKDROP"] != nil
        if sideVisible || env["ONEDISPLAY_SNAPSHOT_TEST_BG"] != nil {
            let f = union.insetBy(dx: -4, dy: -4)
            let w = NSWindow(contentRect: f, styleMask: .borderless, backing: .buffered, defer: false)
            let v = NSView(frame: NSRect(origin: .zero, size: f.size))
            v.wantsLayer = true
            let plain = env["ONEDISPLAY_SNAPSHOT_TEST_BG"] == nil
            v.layer?.backgroundColor = (plain ? NSColor(white: 0.16, alpha: 1) : NSColor.white).cgColor
            if !plain {
                let y = CALayer()
                y.frame = NSRect(x: 0, y: 0, width: f.width, height: f.height / 2)
                y.backgroundColor = NSColor(red: 1, green: 0.85, blue: 0.2, alpha: 1).cgColor
                v.layer?.addSublayer(y)
            }
            w.contentView = v
            w.level = NSWindow.Level(rawValue: panel.level.rawValue - 1)
            w.orderFrontRegardless()
            card = w
        }
        defer { card?.orderOut(nil) }
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return }
        let fn = unsafeBitCast(sym, to: Fn.self)
        var rect = CGRect.null
        if wide, let primary = NSScreen.screens.first {
            let f = union.insetBy(dx: -4, dy: -4)
            rect = CGRect(x: f.minX, y: primary.frame.maxY - f.maxY, width: f.width, height: f.height)
        }
        // Wide captures take every window in the rectangle; the default captures the panel window alone.
        guard let img = fn(rect, wide ? 1 << 0 : 1 << 3, wide ? 0 : UInt32(panel.windowNumber), wide ? 0 : 1 << 0)?.takeRetainedValue() else { return }
        try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
