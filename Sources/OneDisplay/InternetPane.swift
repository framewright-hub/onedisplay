import SwiftUI
import Network

private func digits(_ number: Double) -> String {
    number.formatted(.number.precision(.fractionLength(number >= 1000 ? 0 : 1)))
}

struct InternetTile: View {
    @ObservedObject private var net = Internet.shared
    @ObservedObject private var ui = PanelState.shared
    let inPanel: Bool

    private var transfer: String {
        guard net.link != nil else { return L("Offline") }
        guard let rate = net.samples.last else { return "…" }
        let small = max(rate.down, rate.up) < 100_000
        let scale = small ? 1e3 : 1e6
        return "↓\(digits(rate.down / scale)) ↑\(digits(rate.up / scale)) " + (small ? "KB/s" : "MB/s")
    }

    var body: some View {
        Button {
            if inPanel { PanelController.shared.toggleSide(.internet) }
            else { MainWindowController.shared.show(section: .internet) }
        } label: {
            Tile(symbol: net.link == nil ? "wifi.slash" : net.link?.type == .wifi ? "wifi" : "network",
                 title: L("Internet"), value: transfer, action: net.running ? L("Testing…") : L("Speed test"),
                 highlighted: inPanel && ui.side == .internet)
        }.buttonStyle(.plain)
        .background(Brand.bg.opacity(Brand.premium ? 0.7 : 0), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct TransferChart: View {
    let title: String
    let values: [Double]
    let color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Brand.cardText)
            let value = values.last ?? 0
            let small = value < 100_000
            Text(values.isEmpty ? "…" : digits(value / (small ? 1e3 : 1e6)) + (small ? " KB/s" : " MB/s"))
                .font(.system(size: 17, weight: .semibold).monospacedDigit()).foregroundStyle(color)
            Canvas { context, size in
                let peak = max(1000, values.max() ?? 0)
                var path = Path()
                let step = size.width / 60
                let start = size.width - CGFloat(values.count) * step
                path.move(to: CGPoint(x: start, y: size.height))
                for (i, sample) in values.enumerated() {
                    path.addLine(to: CGPoint(x: start + CGFloat(i + 1) * step,
                                            y: (size.height - 2) * (1 - sample / peak) + 1))
                }
                context.stroke(path, with: .color(color), lineWidth: 1.6)
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
                context.fill(path, with: .linearGradient(Gradient(colors: [color.opacity(0.5), .clear]),
                                                         startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }.frame(height: 32).accessibilityHidden(true)
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .padding(10).glassPane(cornerRadius: 14)
    }
}

struct InternetPane: View {
    @ObservedObject private var net = Internet.shared
    private var wifi: Bool { net.link?.type == .wifi }
    private var connection: String {
        guard let link = net.link else { return L("Offline") }
        if wifi { return net.ssid ?? "Wi-Fi" }
        return link.type == .wiredEthernet ? "Ethernet" : link.name
    }
    private var result: SpeedResult? { net.running || net.failed ? nil : net.result }
    private var status: String {
        if net.running { return L("Testing…") }
        if net.failed { return L("Test failed") }
        if result != nil { return "✓ " + L("Test complete") }
        return net.link == nil ? L("Offline") : L("Ready")
    }

    var body: some View {
        VStack(spacing: 12) {
            Card {
                HStack {
                    Image(systemName: wifi ? "wifi" : "network").foregroundStyle(Brand.cardIcon)
                    Text(verbatim: connection).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    if net.ssid != nil {
                        Text("Wi-Fi").foregroundStyle(Brand.cardMuted)
                    } else if net.canRequestName {
                        Button(L("Show Wi-Fi name")) { net.requestName() }
                            .buttonStyle(.plain).foregroundStyle(Brand.cardAction)
                    }
                }.foregroundStyle(Brand.cardText)
            }
            HStack {
                Text(L("Live traffic"))
                Spacer()
                Text(L("Last 60 s")).fontWeight(.regular).foregroundStyle(Brand.muted)
            }.foregroundStyle(Brand.text).onBackdrop()
            HStack(spacing: 8) {
                TransferChart(title: "↓ " + L("Download"), values: net.samples.map(\.down), color: Brand.cardAction)
                TransferChart(title: "↑ " + L("Upload"), values: net.samples.map(\.up), color: Brand.cardValue)
            }
            Card {
                VStack(spacing: 10) {
                    HStack {
                        Text(L("Speed test"))
                        Spacer()
                        if let result {
                            Text(result.date.formatted(date: .numeric, time: .shortened))
                                .font(.system(size: 11)).foregroundStyle(Brand.cardMuted)
                        }
                    }
                    dial
                    metric("arrow.up", L("Upload"), result.map { digits($0.up) + " Mb/s" })
                    metric("waveform.path.ecg", L("Latency"), result?.latency.map { "\(Int($0.rounded())) ms" })
                    Button {
                        if net.running { net.cancel() } else { net.start() }
                    } label: {
                        Text(net.running ? L("Cancel") : result == nil ? L("Start test") : L("Test again"))
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .foregroundStyle(Brand.onAccent).background(Brand.accent, in: Capsule())
                    }.buttonStyle(.plain).disabled(net.link == nil).opacity(net.link == nil ? 0.5 : 1)
                }.foregroundStyle(Brand.cardText)
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .onAppear { net.refreshName() }
    }

    private var dial: some View {
        let reading = net.running ? net.samples.last.map { $0.down * 8 / 1e6 } : result?.down
        return ZStack {
            Circle().trim(from: 0, to: 0.75)
                .stroke(Brand.track, style: StrokeStyle(lineWidth: 10, lineCap: .round))
            Circle().trim(from: 0, to: net.running ? 0.75 * ((reading ?? 0) / ((reading ?? 0) + 50)) : result == nil ? 0 : 0.75)
                .stroke(Brand.accent, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .animation(.easeInOut(duration: 0.45), value: reading)
            Circle().trim(from: 0, to: 0.75)
                .stroke(Brand.cardMuted, style: StrokeStyle(lineWidth: 4, dash: [1, 9])).padding(11)
        }
        .frame(width: 174, height: 174).rotationEffect(.degrees(135))
        .overlay {
            VStack(spacing: 4) {
                Text(L("Download")).foregroundStyle(Brand.cardMuted)
                Text(reading.map(digits) ?? "···")
                    .font(.system(size: 40, weight: .semibold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.55).frame(width: 142)
                Text("Mb/s")
                Text(status).foregroundStyle(Brand.cardAction).padding(.top, 5)
            }.font(.system(size: 12)).offset(y: 8)
        }
        .frame(maxWidth: .infinity)
    }

    private func metric(_ symbol: String, _ label: String, _ value: String?) -> some View {
        VStack {
            Divider()
            HStack {
                Image(systemName: symbol).frame(width: 18).foregroundStyle(Brand.cardIcon)
                Text(label)
                Spacer()
                Text(value ?? "···").monospacedDigit().foregroundStyle(Brand.cardValue)
            }
        }
    }
}
