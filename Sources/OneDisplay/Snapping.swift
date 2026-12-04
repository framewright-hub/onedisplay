import AppKit
import ApplicationServices
import Carbon.HIToolbox
import SwiftUI

// MARK: Model

/// A zone as a fraction of the usable screen area, origin at the top left.
struct SnapZone: Codable, Hashable {
    var x: Double
    var y: Double
    var w: Double
    var h: Double
}

struct SnapLayout: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var zones: [SnapZone]
    var custom = false

    static func grid(columns: Int, rows: Int) -> [SnapZone] {
        var zones: [SnapZone] = []
        for r in 0..<rows {
            for c in 0..<columns {
                zones.append(SnapZone(x: Double(c) / Double(columns), y: Double(r) / Double(rows), w: 1 / Double(columns), h: 1 / Double(rows)))
            }
        }
        return zones
    }

    private static func columns(_ widths: [Double]) -> [SnapZone] {
        var x = 0.0
        return widths.map { w in defer { x += w }; return SnapZone(x: x, y: 0, w: w, h: 1) }
    }

    static let presets: [SnapLayout] = [
        SnapLayout(id: "halves", name: "Halves", zones: grid(columns: 2, rows: 1)),
        SnapLayout(id: "thirds", name: "Thirds", zones: grid(columns: 3, rows: 1)),
        SnapLayout(id: "wide-centre", name: "Wide Centre", zones: columns([0.25, 0.5, 0.25])),
        SnapLayout(id: "two-thirds", name: "Two Thirds", zones: columns([2.0 / 3, 1.0 / 3])),
        SnapLayout(id: "main-stack", name: "Main + Stack", zones: [SnapZone(x: 0, y: 0, w: 0.6, h: 1), SnapZone(x: 0.6, y: 0, w: 0.4, h: 0.5), SnapZone(x: 0.6, y: 0.5, w: 0.4, h: 0.5)]),
        SnapLayout(id: "quarters", name: "Quarters", zones: grid(columns: 2, rows: 2)),
        SnapLayout(id: "six", name: "Six", zones: grid(columns: 3, rows: 2)),
    ]
}

// MARK: Desktops (Spaces)

/// macOS has no public API for Desktops. These private SkyLight calls only read which Desktop is active.
enum Desktops {
    struct Info: Hashable {
        let uuid: String
        /// 1 based position among the display's Desktops.
        let index: Int
    }

    private typealias ConnFn = @convention(c) () -> Int32
    private typealias CopyFn = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let connFn: ConnFn? = dlsym(handle, "CGSMainConnectionID").map { unsafeBitCast($0, to: ConnFn.self) }
    private static let copyFn: CopyFn? = dlsym(handle, "CGSCopyManagedDisplaySpaces").map { unsafeBitCast($0, to: CopyFn.self) }

    private static func entry(for displayID: CGDirectDisplayID) -> [String: Any]? {
        guard let connFn, let copyFn, let all = copyFn(connFn())?.takeRetainedValue() as? [[String: Any]], !all.isEmpty else { return nil }
        let uuid = CGDisplayCreateUUIDFromDisplayID(displayID).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
        // With "Displays have separate Spaces" off there is a single entry called "Main".
        return all.first { ($0["Display Identifier"] as? String) == uuid } ?? all.first
    }

    /// Regular Desktops of a display, in order. Full screen apps are left out.
    static func all(for displayID: CGDirectDisplayID) -> [Info] {
        guard let spaces = entry(for: displayID)?["Spaces"] as? [[String: Any]] else { return [] }
        let regular = spaces.filter { ($0["type"] as? Int ?? 0) == 0 }.compactMap { $0["uuid"] as? String }
        return regular.enumerated().map { Info(uuid: $1, index: $0 + 1) }
    }

    static func current(for displayID: CGDirectDisplayID) -> Info? {
        guard let uuid = (entry(for: displayID)?["Current Space"] as? [String: Any])?["uuid"] as? String else { return nil }
        return all(for: displayID).first { $0.uuid == uuid }
    }
}

// MARK: Store

/// Snapping settings. Layout assignments are saved per display and, optionally, per Desktop of that display.
final class SnapStore: ObservableObject {
    static let shared = SnapStore()
    private let defaults = UserDefaults.standard

    @Published var enabled: Bool {
        didSet {
            defaults.set(enabled, forKey: "snapEnabled")
            SnapEngine.shared.sync(prompt: enabled && !AXIsProcessTrusted())
        }
    }
    /// Space between zones and around them, in points.
    @Published var gap: Double { didSet { defaults.set(gap, forKey: "snapGap") } }
    @Published var customLayouts: [SnapLayout] {
        didSet { if let data = try? JSONEncoder().encode(customLayouts) { defaults.set(data, forKey: "snapCustomLayouts") } }
    }
    /// Scope key to layout id. A scope is a display key, or a display key plus a Desktop identifier.
    @Published var assignments: [String: String] { didSet { defaults.set(assignments, forKey: "snapAssignments") } }
    /// Bumped when the active Desktop changes, so views re-read the current Desktop.
    @Published var desktopTick = 0

    private init() {
        enabled = defaults.bool(forKey: "snapEnabled")
        gap = defaults.object(forKey: "snapGap") as? Double ?? 8
        customLayouts = (defaults.data(forKey: "snapCustomLayouts")).flatMap { try? JSONDecoder().decode([SnapLayout].self, from: $0) } ?? []
        assignments = defaults.dictionary(forKey: "snapAssignments") as? [String: String] ?? [:]
    }

    var layouts: [SnapLayout] { SnapLayout.presets + customLayouts }

    func layout(id: String?) -> SnapLayout? { layouts.first { $0.id == id } }

    static func scope(display: String, desktop: String?) -> String { desktop.map { "\(display)#\($0)" } ?? display }

    /// Layout chosen for exactly this scope, without falling back.
    func assigned(display: String, desktop: String?) -> SnapLayout? { layout(id: assignments[Self.scope(display: display, desktop: desktop)]) }

    /// Layout in effect: the Desktop's own choice, else the display's, else the first preset.
    func effective(display: String, desktop: String?) -> SnapLayout {
        (desktop.flatMap { assigned(display: display, desktop: $0) }) ?? assigned(display: display, desktop: nil) ?? SnapLayout.presets[0]
    }

    func assign(_ layout: SnapLayout?, display: String, desktop: String?) {
        var copy = assignments
        copy[Self.scope(display: display, desktop: desktop)] = layout?.id
        assignments = copy
    }

    func addGrid(columns: Int, rows: Int) {
        let layout = SnapLayout(id: "custom-\(UUID().uuidString.prefix(8))", name: "Grid \(columns) × \(rows)", zones: SnapLayout.grid(columns: columns, rows: rows), custom: true)
        customLayouts.append(layout)
    }

    func remove(_ layout: SnapLayout) {
        customLayouts.removeAll { $0.id == layout.id }
        assignments = assignments.filter { $0.value != layout.id }
    }
}

// MARK: Engine

/// Moves other apps' windows through the Accessibility API. Nothing here works without that permission.
final class SnapEngine {
    static let shared = SnapEngine()
    enum Direction { case left, right, up, down }

    private var hotKeys: [EventHotKeyRef?] = []
    private var handler: EventHandlerRef?
    private var monitors: [Any] = []
    private var retry: Timer?
    private(set) var active = false

    private var dragWindow: AXUIElement?
    private var dragStart: CGPoint?
    private var dragMoved = false
    private var lastDragCheck = Date.distantPast
    private let overlay = SnapOverlay()

    // MARK: Lifecycle

    func sync(prompt: Bool = false) {
        guard SnapStore.shared.enabled else { stop(); return }
        guard AXIsProcessTrusted() else {
            if prompt { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
            retry?.invalidate()
            retry = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
                guard SnapStore.shared.enabled else { t.invalidate(); return }
                if AXIsProcessTrusted() { t.invalidate(); self?.start() }
            }
            return
        }
        start()
    }

    private func start() {
        guard !active else { return }
        active = true
        registerHotKeys()
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in self?.dragged() } as Any)
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in self?.dragEnded() } as Any)
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] e in
            if !e.modifierFlags.contains(.shift) { self?.overlay.hide() }
        } as Any)
        NotificationCenter.default.post(name: .mediaKeysChanged, object: nil)
    }

    private func stop() {
        retry?.invalidate()
        guard active else { return }
        active = false
        hotKeys.forEach { if let k = $0 { UnregisterEventHotKey(k) } }
        hotKeys = []
        if let handler { RemoveEventHandler(handler) }
        handler = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        overlay.hide()
    }

    // MARK: Shortcuts (Control + Option + arrows, Return)

    private func registerHotKeys() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            SnapEngine.shared.hotKey(Int(id.id))
            return noErr
        }, 1, &spec, nil, &handler)
        for (i, key) in [kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Return].enumerated() {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey), EventHotKeyID(signature: OSType(0x4F444953), id: UInt32(i + 1)), GetApplicationEventTarget(), 0, &ref)
            hotKeys.append(ref)
        }
    }

    private func hotKey(_ id: Int) {
        switch id {
        case 1: move(.left)
        case 2: move(.right)
        case 3: move(.up)
        case 4: move(.down)
        default: fill()
        }
    }

    // MARK: Windows

    func frontWindow() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return window(ofPID: app.processIdentifier)
    }

    func window(ofPID pid: pid_t) -> AXUIElement? {
        let ax = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        for attribute in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            if AXUIElementCopyAttributeValue(ax, attribute as CFString, &value) == .success, let v = value, CFGetTypeID(v) == AXUIElementGetTypeID() {
                return (v as! AXUIElement)
            }
        }
        if AXUIElementCopyAttributeValue(ax, kAXWindowsAttribute as CFString, &value) == .success, let list = value as? [AXUIElement] { return list.first }
        return nil
    }

    /// Window frame in Accessibility coordinates: origin at the top left of the primary screen, y grows down.
    func frame(of window: AXUIElement) -> CGRect? {
        var p: CFTypeRef?, s: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &p) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &s) == .success else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &point), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    @discardableResult
    func setFrame(_ window: AXUIElement, _ rect: CGRect) -> Bool {
        var origin = rect.origin, size = rect.size
        guard let p = AXValueCreate(.cgPoint, &origin), let s = AXValueCreate(.cgSize, &size) else { return false }
        // Size, position, size again: some apps clamp the size to the screen they are still on.
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, s)
        let moved = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, p) == .success
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, s)
        return moved
    }

    // MARK: Geometry

    private var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    private func toAX(_ cocoa: CGRect) -> CGRect { CGRect(x: cocoa.minX, y: primaryHeight - cocoa.maxY, width: cocoa.width, height: cocoa.height) }

    func screen(containing axRect: CGRect) -> NSScreen? {
        let centre = CGPoint(x: axRect.midX, y: primaryHeight - axRect.midY)
        return NSScreen.screens.first { NSMouseInRect(centre, $0.frame, false) } ?? NSScreen.main
    }

    private func displayID(of screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? CGMainDisplayID()
    }

    func layout(for screen: NSScreen) -> SnapLayout {
        let id = displayID(of: screen)
        let key = DisplayManager.shared.displays.first { $0.id == id }?.key ?? "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))"
        return SnapStore.shared.effective(display: key, desktop: Desktops.current(for: id)?.uuid)
    }

    /// Zone rectangles of a screen in Accessibility coordinates, with the gap applied.
    func zoneRects(for screen: NSScreen) -> [CGRect] {
        let area = toAX(screen.visibleFrame)
        let gap = CGFloat(SnapStore.shared.gap)
        return layout(for: screen).zones.map { z in
            CGRect(x: area.minX + CGFloat(z.x) * area.width, y: area.minY + CGFloat(z.y) * area.height,
                   width: CGFloat(z.w) * area.width, height: CGFloat(z.h) * area.height).insetBy(dx: gap / 2, dy: gap / 2)
        }.map { r in
            // Half a gap between zones plus the same again at the screen edge gives an even gap everywhere.
            CGRect(x: max(r.minX, area.minX + gap), y: max(r.minY, area.minY + gap),
                   width: min(r.maxX, area.maxX - gap) - max(r.minX, area.minX + gap),
                   height: min(r.maxY, area.maxY - gap) - max(r.minY, area.minY + gap))
        }
    }

    // MARK: Actions

    @discardableResult
    func snap(_ window: AXUIElement, toZone index: Int) -> Bool {
        guard let frame = frame(of: window), let screen = screen(containing: frame) else { return false }
        let rects = zoneRects(for: screen)
        guard rects.indices.contains(index) else { return false }
        return setFrame(window, rects[index])
    }

    func fill() {
        guard let window = frontWindow(), let frame = frame(of: window), let screen = screen(containing: frame) else { return }
        let gap = CGFloat(SnapStore.shared.gap)
        setFrame(window, toAX(screen.visibleFrame).insetBy(dx: gap, dy: gap))
    }

    func move(_ direction: Direction) {
        guard let window = frontWindow(), let frame = frame(of: window), let screen = screen(containing: frame) else { return }
        let rects = zoneRects(for: screen)
        guard !rects.isEmpty else { return }
        let c = CGPoint(x: frame.midX, y: frame.midY)
        let eps: CGFloat = 12
        func score(_ r: CGRect) -> CGFloat? {
            switch direction {
            case .left: return r.midX < c.x - eps ? (c.x - r.midX) + abs(r.midY - c.y) * 2 : nil
            case .right: return r.midX > c.x + eps ? (r.midX - c.x) + abs(r.midY - c.y) * 2 : nil
            case .up: return r.midY < c.y - eps ? (c.y - r.midY) + abs(r.midX - c.x) * 2 : nil
            case .down: return r.midY > c.y + eps ? (r.midY - c.y) + abs(r.midX - c.x) * 2 : nil
            }
        }
        if let best = rects.compactMap({ r in score(r).map { ($0, r) } }).min(by: { $0.0 < $1.0 })?.1 {
            setFrame(window, best)
            return
        }
        // Nothing further that way: if the window is not in a zone yet, drop it into the nearest one; up fills the screen.
        let nearest = rects.min { hypot($0.midX - c.x, $0.midY - c.y) < hypot($1.midX - c.x, $1.midY - c.y) }!
        let inZone = abs(nearest.width - frame.width) < 24 && abs(nearest.height - frame.height) < 24 && hypot(nearest.midX - c.x, nearest.midY - c.y) < 24
        if !inZone { setFrame(window, nearest) } else if direction == .up { fill() }
    }

    // MARK: Shift + drag

    private func dragged() {
        guard NSEvent.modifierFlags.contains(.shift) else { overlay.hide(); return }
        if dragWindow == nil {
            dragWindow = frontWindow()
            dragStart = dragWindow.flatMap { frame(of: $0)?.origin }
        }
        if !dragMoved, Date().timeIntervalSince(lastDragCheck) > 0.06 {
            lastDragCheck = Date()
            // Only a real window move counts, so Shift + drag to select text never snaps anything.
            if let w = dragWindow, let now = frame(of: w)?.origin, let start = dragStart, hypot(now.x - start.x, now.y - start.y) > 12 { dragMoved = true }
        }
        guard dragMoved else { return }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) else { return }
        let rects = zoneRects(for: screen)
        let point = CGPoint(x: mouse.x, y: primaryHeight - mouse.y)
        overlay.show(on: screen, zones: layout(for: screen).zones, highlighted: rects.firstIndex { $0.insetBy(dx: -6, dy: -6).contains(point) })
    }

    private func dragEnded() {
        defer { dragWindow = nil; dragStart = nil; dragMoved = false; overlay.hide() }
        guard dragMoved, NSEvent.modifierFlags.contains(.shift), let window = dragWindow, let index = overlay.highlighted, let screen = overlay.screen else { return }
        let rects = zoneRects(for: screen)
        guard rects.indices.contains(index) else { return }
        let target = rects[index]
        // Let the app finish its own drag before placing the window.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in self?.setFrame(window, target) }
    }
}

// MARK: Overlay

final class SnapOverlayModel: ObservableObject {
    @Published var zones: [SnapZone] = []
    @Published var highlighted: Int?
}

/// Translucent zones drawn over the screen while a window is dragged with Shift held.
final class SnapOverlay {
    private var panel: NSPanel?
    private let model = SnapOverlayModel()
    private(set) var screen: NSScreen?
    var highlighted: Int? { model.highlighted }

    func show(on screen: NSScreen, zones: [SnapZone], highlighted: Int?) {
        let p = panel ?? {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.level = .statusBar
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            p.contentView = NSHostingView(rootView: SnapOverlayView(model: model))
            panel = p
            return p
        }()
        if model.zones != zones { model.zones = zones }
        if model.highlighted != highlighted { model.highlighted = highlighted }
        if self.screen != screen || !p.isVisible {
            self.screen = screen
            p.setFrame(screen.visibleFrame, display: true)
            p.orderFrontRegardless()
        }
    }

    func hide() {
        guard panel?.isVisible == true else { return }
        panel?.orderOut(nil)
        model.highlighted = nil
    }
}

struct SnapOverlayView: View {
    @ObservedObject var model: SnapOverlayModel
    @ObservedObject private var store = SnapStore.shared

    var body: some View {
        GeometryReader { g in
            let gap = CGFloat(store.gap)
            ZStack(alignment: .topLeading) {
                ForEach(Array(model.zones.enumerated()), id: \.offset) { index, z in
                    let on = index == model.highlighted
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Brand.accent.opacity(on ? 0.42 : 0.12))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Brand.accent.opacity(on ? 1 : 0.55), lineWidth: on ? 3 : 1.5))
                        .frame(width: max(CGFloat(z.w) * g.size.width - gap, 1), height: max(CGFloat(z.h) * g.size.height - gap, 1))
                        .offset(x: CGFloat(z.x) * g.size.width + gap / 2, y: CGFloat(z.y) * g.size.height + gap / 2)
                }
            }
        }
    }
}
