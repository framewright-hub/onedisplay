import Foundation
import CoreLocation
import CoreWLAN
import Network

struct SpeedResult {
    let down, up: Double
    let latency: Double?
    let date = Date()

    init?(_ data: Data) {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (json["error_code"] as? Int ?? 0) == 0,
              let d = json["dl_throughput"] as? Double, d > 0,
              let u = json["ul_throughput"] as? Double, u > 0 else { return nil }
        down = d / 1e6
        up = u / 1e6
        latency = (json["base_rtt"] as? Double).flatMap { $0 > 0 ? $0 : nil }
    }
}

struct Traffic {
    let time: TimeInterval
    let down, up: Double

    // Read 64-bit counters, so a busy connection doesn't wrap every 4 GB.
    static func counters(_ index: Int) -> Traffic? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, Int32(index)]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        return buffer.withUnsafeMutableBytes { bytes in
            guard sysctl(&mib, 6, bytes.baseAddress, &length, nil, 0) == 0 else { return nil }
            var offset = 0
            while offset + MemoryLayout<if_msghdr2>.size <= length {
                let header = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                guard header.ifm_msglen > 0 else { break }
                if header.ifm_type == RTM_IFINFO2 && header.ifm_index == index {
                    return Traffic(time: ProcessInfo.processInfo.systemUptime,
                                   down: Double(header.ifm_data.ifi_ibytes), up: Double(header.ifm_data.ifi_obytes))
                }
                offset += Int(header.ifm_msglen)
            }
            return nil
        }
    }

    func rate(since old: Traffic) -> Traffic? {
        let dt = time - old.time
        guard dt > 0, dt < 3, down >= old.down, up >= old.up else { return nil }
        return Traffic(time: time, down: (down - old.down) / dt, up: (up - old.up) / dt)
    }
}

final class Internet: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = Internet()
    @Published private(set) var link: NWInterface?
    @Published private(set) var ssid: String?
    @Published private(set) var samples: [Traffic] = []
    @Published private(set) var result: SpeedResult?
    @Published private(set) var running = false
    @Published private(set) var failed = false
    @Published private(set) var canRequestName = false
    private let monitor = NWPathMonitor()
    private var previous: Traffic?
    private var task: Process?
    private var timer: Timer?
    private lazy var location: CLLocationManager = {
        let manager = CLLocationManager()
        manager.delegate = self
        return manager
    }()

    override init() {
        super.init()
        monitor.pathUpdateHandler = { [weak self] path in
            let active = path.availableInterfaces.first { path.usesInterfaceType($0.type) && $0.type != .loopback }
            self?.setLink(path.status == .satisfied ? active : nil)
        }
        monitor.start(queue: .main)
    }

    private func setLink(_ newLink: NWInterface?) {
        if newLink != link {
            reset()
            link = newLink
        }
        refreshName()
        beginSampling()
    }

    private func beginSampling() {
        if link != nil && timer == nil {
            sample()
            let clock = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.sample() }
            clock.tolerance = 0.1
            RunLoop.main.add(clock, forMode: .common)
            timer = clock
        }
    }

    private func reset() {
        cancel()
        timer?.invalidate()
        timer = nil
        previous = nil
        samples = []
        result = nil
        failed = false
    }

    // Only the optional Wi-Fi name needs permission. Never request coordinates.
    func requestName() { location.requestWhenInUseAuthorization() }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { refreshName() }

    func refreshName() {
        guard let link, link.type == .wifi else {
            ssid = nil
            canRequestName = false
            return
        }
        canRequestName = location.authorizationStatus == .notDetermined
        guard location.authorizationStatus == .authorizedAlways else {
            ssid = nil
            return
        }
        let name = CWWiFiClient.shared().interface(withName: link.name)?.ssid()
        if let old = ssid, let name, old != name {
            reset()
            beginSampling()
        }
        ssid = name
    }

    private func sample() {
        guard let link else { return }
        let current = Traffic.counters(link.index)
        defer { previous = current }
        guard let previous, let current, let rate = current.rate(since: previous) else {
            if !samples.isEmpty { samples = [] }
            return
        }
        samples = Array((samples + [rate]).suffix(60).filter { rate.time - $0.time < 60 })
    }

    func cancel() {
        let old = task
        task = nil
        if let old, old.isRunning { old.terminate() }
        running = false
    }

    func start() {
        guard link != nil, task == nil else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/networkQuality")
        process.arguments = ["-c"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        failed = false
        task = process
        running = true
        do {
            try process.run()
        } catch {
            task = nil
            running = false
            failed = true
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let measurement = process.terminationStatus == 0 ? SpeedResult(data) : nil
            DispatchQueue.main.async { [weak self] in
                guard let self, self.task === process else { return }
                self.task = nil
                self.running = false
                self.result = measurement
                self.failed = measurement == nil
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) { [weak self, weak process] in
            guard let self, let process, self.task === process else { return }
            self.cancel()
            self.failed = true
        }
    }
}
