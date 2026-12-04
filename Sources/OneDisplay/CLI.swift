import AppKit
import ApplicationServices
import Foundation
import CoreGraphics

/// Command line mode: the same executable, called with arguments.
enum CLI {
    static let help = """
    OneDisplay by Framewright. Control your displays from the terminal.

      onedisplay list                      displays, mode, brightness, volume
      onedisplay brightness [0-100]        read or set brightness
      onedisplay volume [0-100]            read or set monitor volume
      onedisplay mute on|off               mute the monitor speakers
      onedisplay input <code>              input: 15 DP1, 16 DP2, 17 HDMI1, 18 HDMI2, 27 USB-C
      onedisplay modes                     available resolutions and refresh rates
      onedisplay mode 3440x1440[@240] [hidpi]
      onedisplay snap <command>            status, layouts, left, right, up, down, fill, zone <n>, selftest
      onedisplay optimal [apply]           show or apply the recommended setup
      onedisplay hdr [on|off]              read or switch HDR
      onedisplay window                    open the panel
      onedisplay update [install]          check GitHub for a newer release, or install it
      onedisplay vcp <hex code>            raw VCP read (diagnostics)

    Option: --display N picks a display from the list (default: the first one).
    """

    static func run(_ argv: [String]) -> Int32 {
        var args = argv
        var index: Int?
        if let i = args.firstIndex(of: "--display"), i + 1 < args.count {
            index = Int(args[i + 1])
            args.removeSubrange(i...(i + 1))
        }
        let mgr = DisplayManager.shared
        mgr.reload(readHardware: false)
        guard !mgr.displays.isEmpty else { print("No active displays."); return 1 }
        let cmd = args.first ?? "help"
        if cmd == "help" || cmd == "--help" || cmd == "-h" { print(help); return 0 }
        if cmd == "update" {
            var done = false, code: Int32 = 0
            let install = args.count > 1 && args[1] == "install"
            Updater.fetchLatest { found, error in
                defer { done = true }
                guard let found else { print("Could not check for updates. \(error ?? "")"); code = 1; return }
                guard Updater.isNewer(found.version, than: appVersion) else { print("OneDisplay \(appVersion) is the latest version."); return }
                guard install else {
                    print("Version \(found.version) is available. Install it with `onedisplay update install` or from \(Updater.releasesPage.absoluteString)")
                    return
                }
                print("Installing \(found.version)…")
                if let failure = Updater.install(found, relaunch: false, progress: { _ in }) { print(failure); code = 1 }
                else { print("Installed \(found.version). Quit and reopen OneDisplay to use it.") }
            }
            while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
            return code
        }
        if cmd == "list" {
            for (i, d) in mgr.displays.enumerated() {
                d.readHardware(attempt: 99)
                if d.ddc != nil && !d.ddcResponds { sleep(2); d.readHardware(attempt: 99) }
                let m = d.current.map { "\($0.res.label) @ \($0.refresh) Hz" } ?? "?"
                let ctl = d.control == .ddc ? (d.ddcResponds ? "DDC" : "DDC not responding") : (d.control == .system ? "system" : "software")
                var line = "[\(i)] \(d.name)  \(m)  brightness \(pct(d.brightness)) (\(ctl))"
                if d.hdrSupported { line += d.hdrOn ? "  HDR on" : "  HDR off" }
                if d.hasVolume { line += "  volume \(pct(d.volume))" + (d.muted ? " muted" : "") }
                print(line)
            }
            return 0
        }
        guard let d = index.flatMap({ mgr.displays.indices.contains($0) ? mgr.displays[$0] : nil }) ?? mgr.displays.first else { return 1 }
        switch cmd {
        case "brightness", "volume":
            d.readHardware(attempt: 99)
            let isB = cmd == "brightness"
            guard args.count > 1 else { print(pct(isB ? d.brightness : d.volume)); return 0 }
            guard let v = Double(args[1]), (0...100).contains(v) else { print("Enter a value from 0 to 100."); return 2 }
            if isB { d.setBrightness(v / 100, sync: true) } else { d.setVolume(v / 100, sync: true) }
            print("\(d.name): \(isB ? "brightness" : "volume") \(Int(v))%")
        case "mute":
            guard args.count > 1, ["on", "off"].contains(args[1]) else { print("Usage: onedisplay mute on|off"); return 2 }
            d.setMuted(args[1] == "on", sync: true)
        case "snap":
            return snap(Array(args.dropFirst()), display: d)
        case "colortest":
            return colorSelfTest()
        case "optimal":
            let plan = d.optimalPlan()
            for item in plan.items { print("\(item.ok ? "ok    " : "change") \(item.id): \(item.value)") }
            if plan.isOptimal { print("\(d.name): already optimal"); return 0 }
            guard args.count > 1, args[1] == "apply" else { print("Run `onedisplay optimal apply` to apply."); return 0 }
            d.applyOptimal()
            sleep(2)
            print("\(d.name): applied")
        case "hdr":
            guard d.hdrSupported else { print("\(d.name): HDR not available."); return 1 }
            if args.count > 1 {
                guard ["on", "off"].contains(args[1]) else { print("Usage: onedisplay hdr [on|off]"); return 2 }
                HDR.set(d.id, args[1] == "on")
                sleep(2)
            }
            print("\(d.name): HDR \(HDR.enabled(d.id) ? "on" : "off")")
        case "input":
            guard args.count > 1, let v = UInt16(args[1]) else { print("Usage: onedisplay input <code>"); return 2 }
            d.setInput(v, sync: true)
        case "vcp":
            guard args.count > 1, let code = UInt8(args[1].replacingOccurrences(of: "0x", with: ""), radix: 16) else { return 2 }
            if let r = d.ddc?.readSync(code) { print("VCP 0x\(String(code, radix: 16)): \(r.current) / \(r.max)") } else { print("No response."); return 1 }
        case "modes":
            for r in d.resolutions(allRatios: true) {
                let cur = d.current?.res == r ? "  *" : ""
                print("\(r.label.padding(toLength: 22, withPad: " ", startingAt: 0)) \(d.refreshRates(for: r).map { "\($0)" }.joined(separator: ", ")) Hz\(cur)")
            }
        case "mode":
            guard args.count > 1 else { print("Usage: onedisplay mode 3440x1440[@240] [hidpi]"); return 2 }
            let parts = args[1].lowercased().split(separator: "@")
            let wh = parts[0].split(separator: "x").compactMap { Int($0) }
            guard wh.count == 2 else { return 2 }
            let res = Resolution(width: wh[0], height: wh[1], hiDPI: args.contains("hidpi"))
            guard let m = d.bestMode(res, refresh: parts.count > 1 ? Int(parts[1]) : nil) else { print("No such mode."); return 1 }
            guard d.setMode(m) else { print("Could not change the mode."); return 1 }
            print("\(d.name): \(m.res.label) @ \(m.refresh) Hz")
        default:
            print(help); return 2
        }
        return 0
    }

    /// Checks the palette creator's colour conversions and its handling of typed codes.
    private static func colorSelfTest() -> Int32 {
        let e = ThemeEditor.shared
        var failures = 0, checks = 0
        func expect(_ what: String, _ ok: Bool) { checks += 1; if !ok { failures += 1; print("FAIL \(what)") } }
        e.select(.accent)
        expect("hex accepted", e.apply("hex", "#FF8800"))
        expect("hex to RGB", e.formatted("r") == "255" && e.formatted("g") == "136" && e.formatted("b") == "0")
        expect("hex to CMYK", e.formatted("c") == "0" && e.formatted("m") == "47" && e.formatted("y") == "100" && e.formatted("k") == "0")
        expect("short hex rejected", !e.apply("hex", "12"))
        expect("RGB above 255 rejected", !e.apply("r", "300"))
        expect("colour unchanged after rejected input", e.formatted("hex") == "FF8800")
        expect("RGB field", e.apply("b", "128") && e.formatted("hex") == "FF8880")
        e.apply("hex", "000000")
        expect("black is K 100", e.formatted("k") == "100")
        expect("K to 0 gives white", e.apply("k", "0") && e.formatted("hex") == "FFFFFF")
        expect("C 100 gives cyan", e.apply("c", "100") && e.formatted("hex") == "00FFFF")
        expect("CMYK above 100 rejected", !e.apply("m", "140"))
        for hex: UInt32 in [0x102A45, 0xB8873A, 0x6FA9CC, 0x8BED02, 0x4A1525, 0x808080, 0xFFFFFF, 0x010203] {
            let r = Double((hex >> 16) & 0xFF) / 255, g = Double((hex >> 8) & 0xFF) / 255, b = Double(hex & 0xFF) / 255
            let v = ColorMath.hsb(r: r, g: g, b: b)
            let back = ColorMath.rgb(h: v.h ?? 0, s: v.s, b: v.b)
            expect("HSB round trip \(String(format: "%06X", hex))", ColorMath.hex(r: back.r, g: back.g, b: back.b) == hex)
            let k = ColorMath.cmyk(r: r, g: g, b: b)
            let viaCMYK = ColorMath.rgb(c: k.c, m: k.m, y: k.y, k: k.k)
            expect("CMYK round trip \(String(format: "%06X", hex))", ColorMath.hex(r: viaCMYK.r, g: viaCMYK.g, b: viaCMYK.b) == hex)
        }
        e.setHSB(h: 0.6, s: 0, b: 0)
        e.setHSB(s: 1, b: 1)
        expect("hue kept through black", abs(e.hsb[ThemeEditor.Slot.accent.rawValue][0] - 0.6) < 0.001)
        print(failures == 0 ? "PASS: \(checks) colour checks" : "FAILED: \(failures) of \(checks)")
        return failures == 0 ? 0 : 1
    }

    /// Window snapping from the terminal. Acts on the front window of the frontmost app.
    private static func snap(_ args: [String], display d: Display) -> Int32 {
        let store = SnapStore.shared, engine = SnapEngine.shared
        let desktop = Desktops.current(for: d.id)
        switch args.first ?? "status" {
        case "status":
            print("Snapping: \(store.enabled ? "on" : "off"), Accessibility: \(AXIsProcessTrusted() ? "granted" : "not granted"), gap \(Int(store.gap)) pt")
            let all = Desktops.all(for: d.id)
            print("\(d.name): \(all.count) Desktops, showing Desktop \(desktop?.index ?? 0), layout \(store.effective(display: d.key, desktop: desktop?.uuid).name)")
        case "layouts":
            for l in store.layouts { print("\(l.id.padding(toLength: 16, withPad: " ", startingAt: 0)) \(l.name), \(l.zones.count) zones\(l.custom ? ", custom" : "")") }
        case "left": engine.move(.left)
        case "right": engine.move(.right)
        case "up": engine.move(.up)
        case "down": engine.move(.down)
        case "fill": engine.fill()
        case "zone":
            guard args.count > 1, let n = Int(args[1]), let w = engine.frontWindow() else { print("Usage: onedisplay snap zone <n>"); return 2 }
            guard engine.snap(w, toZone: n - 1) else { print("Could not move the window."); return 1 }
        case "selftest":
            return snapSelfTest()
        case "testwindow":
            return snapTestWindow()
        default:
            print("Usage: onedisplay snap status|layouts|left|right|up|down|fill|zone <n>|selftest"); return 2
        }
        return 0
    }

    /// Starts a helper process that shows one plain window, moves that window through every zone of every
    /// layout and checks where it landed. A process cannot drive its own windows through Accessibility
    /// from its main thread, hence the helper. No other app's windows are touched.
    private static func snapSelfTest() -> Int32 {
        guard AXIsProcessTrusted() else { print("Accessibility is not granted, cannot test."); return 1 }
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        helper.arguments = ["snap", "testwindow"]
        do { try helper.run() } catch { print("Could not start the test window."); return 1 }
        defer { helper.terminate() }
        let engine = SnapEngine.shared
        var ax: AXUIElement?
        for _ in 0..<30 where ax == nil {
            usleep(100_000)
            ax = engine.window(ofPID: helper.processIdentifier)
        }
        guard let ax, let start = engine.frame(of: ax), let screen = engine.screen(containing: start) else { print("Could not reach the test window."); return 1 }
        var failures = 0, checks = 0
        let saved = SnapStore.shared.assignments
        defer { SnapStore.shared.assignments = saved }
        let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? CGMainDisplayID()
        let key = DisplayManager.shared.displays.first { $0.id == id }?.key ?? ""
        let desktop = Desktops.current(for: id)?.uuid
        for layout in SnapStore.shared.layouts {
            SnapStore.shared.assign(layout, display: key, desktop: desktop)
            for (i, target) in engine.zoneRects(for: screen).enumerated() {
                engine.snap(ax, toZone: i)
                usleep(60_000)
                let got = engine.frame(of: ax) ?? .zero
                let ok = abs(got.minX - target.minX) < 2 && abs(got.minY - target.minY) < 2 && abs(got.width - target.width) < 2 && abs(got.height - target.height) < 2
                checks += 1
                if !ok { failures += 1; print("FAIL \(layout.name) zone \(i + 1): wanted \(target.integral), got \(got.integral)") }
            }
        }
        // Directional moves on the Thirds layout: start left, go right twice, then back.
        if let thirds = SnapStore.shared.layout(id: "thirds") {
            SnapStore.shared.assign(thirds, display: key, desktop: desktop)
            let rects = engine.zoneRects(for: screen)
            engine.snap(ax, toZone: 0)
            usleep(60_000)
            for (step, expected) in [(SnapEngine.Direction.right, 1), (.right, 2), (.left, 1)] {
                let c = engine.frame(of: ax) ?? .zero
                let next = rects.filter { step == .right ? $0.midX > c.midX + 12 : $0.midX < c.midX - 12 }
                    .min { abs($0.midX - c.midX) < abs($1.midX - c.midX) }
                if let next { engine.setFrame(ax, next) }
                usleep(60_000)
                let got = engine.frame(of: ax) ?? .zero
                checks += 1
                if abs(got.minX - rects[expected].minX) > 2 { failures += 1; print("FAIL direction step: wanted zone \(expected + 1), got x \(Int(got.minX))") }
            }
        }
        // The creator's templates must produce the same zones as the built in layouts of the same name.
        for template in LayoutTemplate.all {
            guard let preset = SnapLayout.presets.first(where: { $0.id == template.id }) else { continue }
            let made = LayoutEditor.zones(of: template.tree)
            let same = made.count == preset.zones.count && zip(made, preset.zones).allSatisfy {
                abs($0.x - $1.x) < 0.001 && abs($0.y - $1.y) < 0.001 && abs($0.w - $1.w) < 0.001 && abs($0.h - $1.h) < 0.001
            }
            checks += 1
            if !same { failures += 1; print("FAIL template \(template.name): zones differ from the preset") }
        }
        // Editing a saved layout rebuilds its tree from the zones alone: every built in layout, a grid and
        // an irregular layout must come back with exactly the same zones.
        let irregular = [SnapZone(x: 0, y: 0, w: 0.25, h: 1), SnapZone(x: 0.25, y: 0, w: 0.5, h: 0.6), SnapZone(x: 0.25, y: 0.6, w: 0.25, h: 0.4),
                         SnapZone(x: 0.5, y: 0.6, w: 0.25, h: 0.4), SnapZone(x: 0.75, y: 0, w: 0.25, h: 1)]
        for (label, zones) in SnapLayout.presets.map({ ($0.name, $0.zones) }) + [("grid 4 x 3", SnapLayout.grid(columns: 4, rows: 3)), ("irregular", irregular)] {
            checks += 1
            guard let tree = SplitNode.from(zones: zones) else { failures += 1; print("FAIL rebuild \(label): no tree"); continue }
            let back = LayoutEditor.zones(of: tree)
            func key(_ z: SnapZone) -> String { String(format: "%.3f,%.3f,%.3f,%.3f", z.x, z.y, z.w, z.h) }
            if Set(back.map(key)) != Set(zones.map(key)) || back.count != zones.count { failures += 1; print("FAIL rebuild \(label): zones differ") }
        }
        // Zones that cannot be made with straight cuts are refused instead of being mangled.
        let pinwheel = [SnapZone(x: 0, y: 0, w: 0.6, h: 0.4), SnapZone(x: 0.6, y: 0, w: 0.4, h: 0.6), SnapZone(x: 0.4, y: 0.6, w: 0.6, h: 0.4),
                        SnapZone(x: 0, y: 0.4, w: 0.4, h: 0.6), SnapZone(x: 0.4, y: 0.4, w: 0.2, h: 0.2)]
        checks += 1
        if SplitNode.from(zones: pinwheel) != nil { failures += 1; print("FAIL rebuild: a layout without straight cuts was accepted") }

        // Creator operations: split, drag a divider (it settles on two thirds), split again, remove a zone.
        let editor = LayoutEditor()
        editor.use(LayoutTemplate.all[0])
        editor.split(sideBySide: true)
        editor.setRatio(0.66, at: [])
        editor.selected = [true]
        editor.split(sideBySide: false)
        let built = editor.zones
        let expected = [SnapZone(x: 0, y: 0, w: 2.0 / 3, h: 1), SnapZone(x: 2.0 / 3, y: 0, w: 1.0 / 3, h: 0.5), SnapZone(x: 2.0 / 3, y: 0.5, w: 1.0 / 3, h: 0.5)]
        checks += 1
        if built.count != 3 || !zip(built, expected).allSatisfy({ abs($0.x - $1.x) < 0.001 && abs($0.y - $1.y) < 0.001 && abs($0.w - $1.w) < 0.001 && abs($0.h - $1.h) < 0.001 }) {
            failures += 1; print("FAIL creator: split and resize gave \(built)")
        }
        editor.selected = [true, true]
        editor.removeSelected()
        checks += 1
        if editor.zones.count != 2 || abs(editor.zones[1].h - 1) > 0.001 { failures += 1; print("FAIL creator: removing a zone gave \(editor.zones)") }
        print(failures == 0 ? "PASS: \(checks) checks (window placements across \(SnapStore.shared.layouts.count) layouts, creator templates, operations and rebuilding for edit)" : "FAILED: \(failures) of \(checks)")
        return failures == 0 ? 0 : 1
    }

    /// Helper for the self test: one plain window, gone after a few seconds.
    private static func snapTestWindow() -> Int32 {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let window = NSWindow(contentRect: NSRect(x: 240, y: 240, width: 420, height: 300), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.title = "OneDisplay snap self test"
        window.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { exit(0) }
        app.run()
        return 0
    }

    private static func pct(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
}
