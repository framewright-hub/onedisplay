import AppKit
import CoreGraphics

struct Resolution: Hashable {
    let width: Int
    let height: Int
    let hiDPI: Bool
    var label: String { "\(width) × \(height)" + (hiDPI ? " HiDPI" : "") }
    var token: String { "\(width)x\(height)" + (hiDPI ? "h" : "") }
    var ratio: Double { Double(width) / Double(height) }
}

struct Mode: Hashable, Identifiable {
    let cg: CGDisplayMode
    let tenBit: Bool
    var id: Int32 { cg.ioDisplayModeID }
    var refresh: Int { Int(cg.refreshRate.rounded()) }
    /// Mode the system flags as the monitor default (native timing).
    var isDefault: Bool { cg.ioFlags & 0x4 != 0 }
    var res: Resolution { Resolution(width: cg.width, height: cg.height, hiDPI: cg.pixelWidth > cg.width) }
    static func == (a: Mode, b: Mode) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    init(_ cg: CGDisplayMode) {
        self.cg = cg
        let enc = (cg.pixelEncoding as String?) ?? ""
        tenBit = enc.filter { $0 == "R" }.count >= 10
    }
}

enum BrightnessControl { case system, ddc, software }

enum DisplayKind {
    case laptop, monitor, tablet
    var symbol: String {
        switch self {
        case .laptop: return "laptopcomputer"
        case .monitor: return "display"
        case .tablet: return "ipad.landscape"
        }
    }
}

/// What "Optimal setup" recommends for one display.
struct OptimalPlan {
    struct Item: Identifiable {
        let id: String
        let value: String
        let ok: Bool
    }
    let mode: Mode?
    let enableHDR: Bool
    let items: [Item]
    var isOptimal: Bool { items.allSatisfy(\.ok) }
}

final class Display: ObservableObject, Identifiable {
    let id: CGDirectDisplayID
    let name: String
    let isBuiltin: Bool
    let key: String
    let ddc: DDCService?
    let control: BrightnessControl
    let kind: DisplayKind

    @Published var brightness: Double = 1
    @Published var volume: Double = 0
    @Published var muted = false
    @Published var ddcResponds = false
    @Published var modes: [Mode] = []
    @Published var current: Mode?
    @Published var hdrOn = false
    let hdrSupported: Bool

    private var maxBrightness: UInt16 = 100
    private var maxVolume: UInt16 = 100
    private let defaults = UserDefaults.standard

    init(id: CGDirectDisplayID, name: String, ddc: DDCService?) {
        self.id = id
        self.name = name
        self.ddc = ddc
        isBuiltin = CGDisplayIsBuiltin(id) != 0
        key = "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))"
        hdrSupported = HDR.supported(id)
        hdrOn = HDR.enabled(id)
        control = (isBuiltin || SystemBrightness.available(id)) ? .system : (ddc != nil ? .ddc : .software)
        let lower = name.lowercased()
        kind = isBuiltin ? .laptop : ((lower.contains("ipad") || lower.contains("sidecar")) ? .tablet : .monitor)
        if let v = defaults.object(forKey: "brightness.\(key)") as? Double { brightness = v }
        if let v = defaults.object(forKey: "volume.\(key)") as? Double { volume = v }
        muted = defaults.bool(forKey: "muted.\(key)")
        reloadModes()
    }

    var hasVolume: Bool { ddc != nil }

    // MARK: State

    /// Reads state from the hardware. Call off the main thread or from the CLI.
    func readHardware(attempt: Int = 0) {
        var b: Double?, v: Double?, m: Bool?
        var responds = false
        switch control {
        case .system:
            b = SystemBrightness.get(id)
        case .ddc:
            if let r = ddc?.readSync(VCP.brightness), r.max > 0 {
                maxBrightness = r.max
                b = Double(r.current) / Double(r.max)
                responds = true
            }
        case .software:
            break
        }
        if ddc != nil {
            if let r = ddc?.readSync(VCP.volume), r.max > 0 {
                maxVolume = r.max
                v = Double(r.current) / Double(r.max)
                responds = true
            }
            if let r = ddc?.readSync(VCP.mute) { m = r.current == 1 }
        }
        let apply = { [self] in
            if let b { brightness = min(max(b, 0), 1); defaults.set(brightness, forKey: "brightness.\(key)") }
            if let v { volume = min(max(v, 0), 1); defaults.set(volume, forKey: "volume.\(key)") }
            if let m { muted = m; defaults.set(m, forKey: "muted.\(key)") }
            ddcResponds = responds
            // Monitors can stay silent for a few seconds after a mode change or wake: retry the read.
            if ddc != nil, !responds, attempt < 4 {
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.readHardware(attempt: attempt + 1) }
            }
        }
        if Thread.isMainThread { apply() } else { DispatchQueue.main.async(execute: apply) }
    }

    // MARK: Control

    func setBrightness(_ value: Double, sync: Bool = false) {
        let v = min(max(value, 0), 1)
        brightness = v
        defaults.set(v, forKey: "brightness.\(key)")
        switch control {
        case .system:
            SystemBrightness.set(id, v)
        case .ddc:
            let raw = UInt16((v * Double(maxBrightness)).rounded())
            if sync { ddc?.writeSync(VCP.brightness, raw) } else { ddc?.write(VCP.brightness, raw) }
        case .software:
            let g = Float(max(v, 0.1))
            CGSetDisplayTransferByFormula(id, 0, g, 1, 0, g, 1, 0, g, 1)
        }
    }

    func setVolume(_ value: Double, sync: Bool = false) {
        guard let ddc else { return }
        let v = min(max(value, 0), 1)
        volume = v
        defaults.set(v, forKey: "volume.\(key)")
        let raw = UInt16((v * Double(maxVolume)).rounded())
        if muted && v > 0 { setMuted(false, sync: sync) }
        if sync { ddc.writeSync(VCP.volume, raw) } else { ddc.write(VCP.volume, raw) }
    }

    func setMuted(_ on: Bool, sync: Bool = false) {
        guard let ddc else { return }
        muted = on
        defaults.set(on, forKey: "muted.\(key)")
        if sync { ddc.writeSync(VCP.mute, on ? 1 : 2) } else { ddc.write(VCP.mute, on ? 1 : 2) }
    }

    func setInput(_ value: UInt16, sync: Bool = false) {
        if sync { ddc?.writeSync(VCP.input, value) } else { ddc?.write(VCP.input, value) }
    }

    /// Re-sends the remembered values, e.g. after wake.
    func reapply() {
        guard ddc != nil else { return }
        if control == .ddc, defaults.object(forKey: "brightness.\(key)") != nil { setBrightness(brightness) }
        if defaults.object(forKey: "volume.\(key)") != nil { setVolume(volume) }
    }

    /// Turns HDR on or off. The picture blinks and the system reloads the mode list.
    func setHDR(_ on: Bool) {
        guard hdrSupported else { return }
        HDR.set(id, on)
        hdrOn = on
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self else { return }
            self.hdrOn = HDR.enabled(self.id)
            DisplayManager.shared.scheduleReload()
        }
    }

    // MARK: Optimal setup

    /// Native resolution at its highest refresh rate in the monitor's native timing, plus HDR where supported.
    func optimalPlan() -> OptimalPlan {
        let native = modes.first(where: \.isDefault)
            ?? modes.filter { !$0.res.hiDPI }.max { $0.cg.pixelWidth * $0.cg.pixelHeight < $1.cg.pixelWidth * $1.cg.pixelHeight }
        var target: Mode?
        var items: [OptimalPlan.Item] = []
        if let res = native?.res, let top = refreshRates(for: res).first, let best = bestMode(res, refresh: top) {
            let resOK = current?.res == res
            let rateOK = resOK && current?.refresh == top
            let timingOK = rateOK && (current?.id == best.id || current?.isDefault == best.isDefault)
            if !timingOK { target = best }
            items.append(.init(id: L("Resolution"), value: res.label, ok: resOK))
            items.append(.init(id: L("Refresh rate"), value: "\(top) Hz", ok: rateOK))
            if rateOK && !timingOK { items.append(.init(id: L("Timing"), value: L("Native variant"), ok: false)) }
        }
        if hdrSupported { items.append(.init(id: "HDR", value: L("On"), ok: hdrOn)) }
        return OptimalPlan(mode: target, enableHDR: hdrSupported && !hdrOn, items: items)
    }

    func applyOptimal() {
        let plan = optimalPlan()
        if let m = plan.mode { setMode(m) }
        if plan.enableHDR { setHDR(true) }
    }

    // MARK: Modes

    func reloadModes() {
        let opts = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        let all = (CGDisplayCopyAllDisplayModes(id, opts) as? [CGDisplayMode]) ?? []
        modes = all.filter { $0.isUsableForDesktopGUI() }.map(Mode.init)
        current = CGDisplayCopyDisplayMode(id).map(Mode.init)
    }

    var nativeRatio: Double {
        let w = Double(CGDisplayPixelsWide(id)), h = Double(CGDisplayPixelsHigh(id))
        if let big = modes.max(by: { $0.cg.pixelWidth < $1.cg.pixelWidth }) {
            return Double(big.cg.pixelWidth) / Double(big.cg.pixelHeight)
        }
        return h > 0 ? w / h : 16.0 / 9.0
    }

    /// Resolutions, largest first. By default only those matching the panel aspect ratio.
    func resolutions(allRatios: Bool) -> [Resolution] {
        let ratio = nativeRatio
        let set = Set(modes.map(\.res)).filter { allRatios || abs($0.ratio - ratio) / ratio < 0.03 }
        return set.sorted { ($0.width, $0.height, $1.hiDPI ? 1 : 0) > ($1.width, $1.height, $0.hiDPI ? 1 : 0) }
    }

    func refreshRates(for res: Resolution) -> [Int] {
        Array(Set(modes.filter { $0.res == res }.map(\.refresh))).sorted(by: >)
    }

    /// Best mode for a resolution: the requested refresh rate or the highest one.
    func bestMode(_ res: Resolution, refresh: Int?) -> Mode? {
        let c = modes.filter { $0.res == res }
        guard !c.isEmpty else { return nil }
        let want = refresh ?? current?.refresh
        let pool = c.filter { $0.refresh == want }
        let list = pool.isEmpty ? c.filter { $0.refresh == c.map(\.refresh).max() } : pool
        // A monitor can expose several variants of the same resolution and rate: prefer the native one, then 10 bit.
        return list.first(where: \.isDefault) ?? list.first(where: \.tenBit) ?? list.first
    }

    @discardableResult
    func setMode(_ mode: Mode) -> Bool {
        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success else { return false }
        CGConfigureDisplayWithDisplayMode(cfg, id, mode.cg, nil)
        let ok = CGCompleteDisplayConfiguration(cfg, .permanently) == .success
        if ok { current = mode }
        return ok
    }

    // MARK: Favorite resolutions

    var favorites: [String] {
        get { defaults.stringArray(forKey: "favorites.\(key)") ?? [] }
        set { defaults.set(newValue, forKey: "favorites.\(key)"); objectWillChange.send() }
    }

    func toggleFavorite(_ res: Resolution) {
        var f = favorites
        if let i = f.firstIndex(of: res.token) { f.remove(at: i) } else { f.append(res.token) }
        favorites = f
    }
}

final class DisplayManager: ObservableObject {
    static let shared = DisplayManager()
    @Published var displays: [Display] = []
    @Published var selectedKey: String? = UserDefaults.standard.string(forKey: "selectedDisplay") {
        didSet { UserDefaults.standard.set(selectedKey, forKey: "selectedDisplay") }
    }

    /// The display the panel shows: the chosen one while it is connected, otherwise the first detected.
    var selected: Display? { displays.first { $0.key == selectedKey } ?? displays.first }
    private var reloadWork: DispatchWorkItem?

    func reload(readHardware: Bool = true) {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &n)
        var services = DDCService.discover()
        var names: [CGDirectDisplayID: String] = [:]
        for s in NSScreen.screens {
            if let num = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID { names[num] = s.localizedName }
        }
        let externals = ids.prefix(Int(n)).filter { CGDisplayIsBuiltin($0) == 0 }
        var list: [Display] = []
        for id in ids.prefix(Int(n)) where CGDisplayMirrorsDisplay(id) == kCGNullDirectDisplay {
            var ddc: DDCService?
            if CGDisplayIsBuiltin(id) == 0 {
                let vendor = CGDisplayVendorNumber(id), model = CGDisplayModelNumber(id)
                if let i = services.firstIndex(where: { $0.edidVendor == vendor && $0.edidProduct == model }) {
                    ddc = services.remove(at: i)
                } else if externals.count == 1, services.count == 1 {
                    ddc = services.removeFirst()
                }
            }
            list.append(Display(id: id, name: names[id] ?? (CGDisplayIsBuiltin(id) != 0 ? L("Built-in Display") : L("Display")), ddc: ddc))
        }
        displays = list.sorted { !$0.isBuiltin && $1.isBuiltin }
        if readHardware {
            for d in list { DispatchQueue.global(qos: .userInitiated).async { d.readHardware() } }
        }
    }

    func scheduleReload() {
        reloadWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.reload() }
        reloadWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: w)
    }

    func display(at point: NSPoint) -> Display? {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }),
              let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
        return displays.first { $0.id == num }
    }

    func screen(for display: Display) -> NSScreen? {
        NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == display.id }
    }
}
