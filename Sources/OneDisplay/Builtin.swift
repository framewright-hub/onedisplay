import Foundation
import CoreGraphics
import CoreAudio

/// Brightness the system itself controls (built-in panels, Apple displays, HDR monitors) through the
/// private DisplayServices framework, loaded dynamically.
enum SystemBrightness {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let getFn: GetFn? = dlsym(handle, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetFn.self) }
    private static let setFn: SetFn? = dlsym(handle, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: SetFn.self) }

    private typealias CanFn = @convention(c) (CGDirectDisplayID) -> Bool
    private static let canFn: CanFn? = dlsym(handle, "DisplayServicesCanChangeBrightness").map { unsafeBitCast($0, to: CanFn.self) }

    /// True when macOS can change this display's brightness on its own (it then also handles the keys and its own indicator).
    static func available(_ id: CGDirectDisplayID) -> Bool { getFn != nil && setFn != nil && (canFn?(id) ?? false) }

    static func get(_ id: CGDirectDisplayID) -> Double? {
        var v: Float = 0
        guard let f = getFn, f(id, &v) == 0 else { return nil }
        return Double(v)
    }

    @discardableResult
    static func set(_ id: CGDirectDisplayID, _ value: Double) -> Bool {
        guard let f = setFn else { return false }
        return f(id, Float(value)) == 0
    }
}

enum AudioOutput {
    /// True when the default audio output goes over HDMI or DisplayPort, i.e. through a monitor.
    static func isDisplay() -> Bool {
        var dev = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr else { return false }
        var transport: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        addr.mSelector = kAudioDevicePropertyTransportType
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &transport) == noErr else { return false }
        return transport == kAudioDeviceTransportTypeDisplayPort || transport == kAudioDeviceTransportTypeHDMI
    }
}

/// HDR through private SkyLight functions (loaded dynamically).
enum HDR {
    private typealias Query = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Bool, Int32, Int32) -> Int32
    private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static func query(_ name: String) -> Query? { dlsym(handle, name).map { unsafeBitCast($0, to: Query.self) } }
    private static let supportedFn = query("SLSDisplaySupportsHDRMode")
    private static let enabledFn = query("SLSDisplayIsHDRModeEnabled")
    private static let setFn: SetFn? = dlsym(handle, "SLSDisplaySetHDRModeEnabled").map { unsafeBitCast($0, to: SetFn.self) }

    static func supported(_ id: CGDirectDisplayID) -> Bool { setFn != nil && (supportedFn?(id) ?? false) }
    static func enabled(_ id: CGDirectDisplayID) -> Bool { enabledFn?(id) ?? false }
    static func set(_ id: CGDirectDisplayID, _ on: Bool) { _ = setFn?(id, on, 0, 0) }
}
