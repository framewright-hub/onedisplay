import Foundation
import IOKit
import CPrivate

/// VCP codes used by the app.
enum VCP {
    static let brightness: UInt8 = 0x10
    static let contrast: UInt8 = 0x12
    static let input: UInt8 = 0x60
    static let volume: UInt8 = 0x62
    static let mute: UInt8 = 0x8D
}

/// One DDC/CI connection to an external monitor (Apple Silicon, IOAVService).
final class DDCService {
    private let service: CFTypeRef
    private let queue = DispatchQueue(label: "onedisplay.ddc", qos: .userInitiated)
    private let lock = NSLock()
    private var pending: [UInt8: UInt16] = [:]
    private var draining = false

    let edidVendor: UInt32?
    let edidProduct: UInt32?

    init(service: CFTypeRef) {
        self.service = service
        var data: Unmanaged<CFData>?
        if IOAVServiceCopyEDID(service, &data) == KERN_SUCCESS, let d = data?.takeRetainedValue() as Data?, d.count >= 12 {
            edidVendor = UInt32(d[8]) << 8 | UInt32(d[9])
            edidProduct = UInt32(d[11]) << 8 | UInt32(d[10])
        } else {
            edidVendor = nil
            edidProduct = nil
        }
    }

    /// All external AV services visible in the IO registry.
    static func discover() -> [DDCService] {
        var result: [DDCService] = []
        var iter = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iter) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iter) }
        while case let entry = IOIteratorNext(iter), entry != 0 {
            defer { IOObjectRelease(entry) }
            let loc = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
            guard loc == "External" else { continue }
            if let svc = IOAVServiceCreateWithService(kCFAllocatorDefault, entry) {
                result.append(DDCService(service: svc))
            }
        }
        return result
    }

    private func communicate(send: [UInt8], replyLength: Int) -> [UInt8]? {
        var packet: [UInt8] = [UInt8(0x80 | (send.count + 1)), UInt8(send.count)] + send + [0]
        var chk: UInt8 = 0x6E ^ 0x51
        for i in 0..<(packet.count - 1) { chk ^= packet[i] }
        packet[packet.count - 1] = chk
        for _ in 0..<5 {
            var ok = false
            for _ in 0..<2 {
                usleep(10_000)
                ok = IOAVServiceWriteI2C(service, 0x37, 0x51, &packet, UInt32(packet.count)) == KERN_SUCCESS
            }
            if ok {
                if replyLength == 0 { return [] }
                var reply = [UInt8](repeating: 0, count: replyLength)
                usleep(40_000)
                if IOAVServiceReadI2C(service, 0x37, 0, &reply, UInt32(replyLength)) == KERN_SUCCESS {
                    var c: UInt8 = 0x50
                    for i in 0..<(replyLength - 1) { c ^= reply[i] }
                    if c == reply[replyLength - 1] { return reply }
                }
            }
            usleep(20_000)
        }
        return nil
    }

    /// Synchronous read. Returns the current and maximum value.
    func readSync(_ vcp: UInt8) -> (current: UInt16, max: UInt16)? {
        queue.sync {
            guard let r = communicate(send: [vcp], replyLength: 11), r[2] == 0x02, r[3] == 0, r[4] == vcp else { return nil }
            return (UInt16(r[8]) << 8 | UInt16(r[9]), UInt16(r[6]) << 8 | UInt16(r[7]))
        }
    }

    @discardableResult
    func writeSync(_ vcp: UInt8, _ value: UInt16) -> Bool {
        queue.sync { communicate(send: [vcp, UInt8(value >> 8), UInt8(value & 0xFF)], replyLength: 0) != nil }
    }

    /// Background write. Newer values for the same code replace queued ones, so a slider never floods the bus.
    func write(_ vcp: UInt8, _ value: UInt16) {
        lock.lock()
        pending[vcp] = value
        let start = !draining
        if start { draining = true }
        lock.unlock()
        guard start else { return }
        queue.async { [self] in
            while true {
                lock.lock()
                guard let (code, val) = pending.first else { draining = false; lock.unlock(); return }
                pending.removeValue(forKey: code)
                lock.unlock()
                _ = communicate(send: [code, UInt8(val >> 8), UInt8(val & 0xFF)], replyLength: 0)
            }
        }
    }
}
