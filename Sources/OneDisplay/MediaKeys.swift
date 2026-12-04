import AppKit
import ApplicationServices

/// Intercepts the brightness and volume keys and routes them to the monitor over DDC.
/// Requires permission in System Settings > Privacy & Security > Accessibility.
final class MediaKeys {
    static let shared = MediaKeys()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var retry: Timer?
    private var tapMask: CGEventMask = 0

    var brightnessOn: Bool { UserDefaults.standard.bool(forKey: "keysBrightness") }
    var volumeOn: Bool { UserDefaults.standard.bool(forKey: "keysVolume") }
    var trusted: Bool { AXIsProcessTrusted() }
    var active: Bool { tap != nil }

    /// Starts or stops the event tap according to the settings.
    func sync(prompt: Bool = false) {
        guard brightnessOn || volumeOn else { stop(); return }
        if !trusted {
            if prompt { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
            retry?.invalidate()
            retry = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
                guard let self else { return }
                if self.trusted { t.invalidate(); self.start() }
            }
            return
        }
        start()
    }

    private func start() {
        // Volume keys arrive as system defined events. Brightness keys are ordinary key events (codes 144
        // and 145), so key events are only watched while the brightness option is on.
        let mask = CGEventMask(1 << 14) | (brightnessOn ? CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.keyUp.rawValue) : 0)
        if tap != nil && mask != tapMask { stop() }
        guard tap == nil else { return }
        tapMask = mask
        let cb: CGEventTapCallBack = { _, type, event, _ in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let t = MediaKeys.shared.tap { CGEvent.tapEnable(tap: t, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            if type == .keyDown || type == .keyUp {
                return MediaKeys.shared.handleKey(event, down: type == .keyDown) ? nil : Unmanaged.passUnretained(event)
            }
            return MediaKeys.shared.handle(event) ? nil : Unmanaged.passUnretained(event)
        }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: cb, userInfo: nil) else { return }
        tap = t
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        NotificationCenter.default.post(name: .mediaKeysChanged, object: nil)
    }

    private func stop() {
        retry?.invalidate()
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false) }
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        tap = nil
        source = nil
    }

    /// Returns true when the event was handled and must not reach the system.
    private func handle(_ cg: CGEvent) -> Bool {
        guard let e = NSEvent(cgEvent: cg), e.subtype.rawValue == 8 else { return false }
        let code = Int((e.data1 & 0xFFFF0000) >> 16)
        let down = ((e.data1 & 0xFF00) >> 8) == 0xA
        let mgr = DisplayManager.shared
        let fine = e.modifierFlags.contains([.shift, .option])
        let step = fine ? 1.0 / 64 : 1.0 / 16
        // Volume has its own step, chosen in settings. One percent is the finest a monitor's 0 to 100 scale allows.
        let chosen = KeySettings.shared.volumeStep
        let volumeStep = chosen == 0 ? step : (fine ? 0.01 : Double(chosen) / 100)
        let chosenBrightness = KeySettings.shared.brightnessStep
        let brightnessStep = chosenBrightness == 0 ? step : (fine ? 0.01 : Double(chosenBrightness) / 100)

        switch code {
        case 2, 3: // brightness up, down on keyboards that send them as media keys
            return brightnessKey(up: code == 2, down: down, step: brightnessStep)
        case 0, 1, 7: // volume up, down, mute
            guard volumeOn, AudioOutput.isDisplay(), let d = mgr.displays.first(where: { $0.hasVolume }) else { return false }
            if down {
                if code == 7 { d.setMuted(!d.muted) } else { d.setVolume(snap(d.volume + (code == 0 ? volumeStep : -volumeStep), volumeStep)) }
                HUD.shared.show(.volume, value: d.volume, muted: d.muted, display: d, on: mgr.screen(for: d))
            }
            return true
        default:
            return false
        }
    }

    /// Brightness keys as ordinary key events: 144 is brighter, 145 is dimmer. Every other key passes through untouched.
    private func handleKey(_ cg: CGEvent, down: Bool) -> Bool {
        let code = cg.getIntegerValueField(.keyboardEventKeycode)
        guard code == 144 || code == 145 else { return false }
        let fine = cg.flags.contains(.maskShift) && cg.flags.contains(.maskAlternate)
        let chosen = KeySettings.shared.brightnessStep
        let step = chosen == 0 ? (fine ? 1.0 / 64 : 1.0 / 16) : (fine ? 0.01 : Double(chosen) / 100)
        return brightnessKey(up: code == 144, down: down, step: step)
    }

    /// Taking the key over is what lets the app show its own indicator instead of the system one, also
    /// on displays macOS could dim by itself.
    private func brightnessKey(up: Bool, down: Bool, step: Double) -> Bool {
        let mgr = DisplayManager.shared
        guard brightnessOn, let d = mgr.display(at: NSEvent.mouseLocation) ?? mgr.displays.first else { return false }
        if down {
            if d.control == .system, let now = SystemBrightness.get(d.id) { d.brightness = now }
            d.setBrightness(snap(d.brightness + (up ? step : -step), step))
            HUD.shared.show(.brightness, value: d.brightness, display: d, on: mgr.screen(for: d))
        }
        return true
    }

    private func snap(_ v: Double, _ step: Double) -> Double { min(max((v / step).rounded() * step, 0), 1) }
}

extension Notification.Name {
    static let mediaKeysChanged = Notification.Name("onedisplay.mediaKeysChanged")
}
