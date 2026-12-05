import AppKit
import SwiftUI

/// What the level indicator is showing.
enum HUDKind {
    case volume, brightness
    var title: String { self == .volume ? L("Volume") : L("Brightness") }
}

final class HUDModel: ObservableObject {
    @Published var kind: HUDKind = .volume
    @Published var value: Double = 0
    @Published var muted = false
    @Published var displayName = ""
    @Published var displaySymbol = "display"
}

/// Level indicator shown in the centre of the screen after a key press: a compact row in the active
/// palette with the same slider the panel uses and the percentage.
final class HUD {
    static let shared = HUD()
    private var panel: NSPanel?
    private var hosting: NSHostingView<HUDView>?
    private let model = HUDModel()
    private var hideWork: DispatchWorkItem?

    func show(_ kind: HUDKind, value: Double, muted: Bool = false, display: Display?, on screen: NSScreen?) {
        model.kind = kind
        model.value = value
        model.muted = muted
        model.displayName = display?.name ?? "Display"
        model.displaySymbol = display?.kind.symbol ?? "display"

        let p = panel ?? {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.level = .screenSaver
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            let host = NSHostingView(rootView: HUDView(model: model))
            p.contentView = host
            hosting = host
            panel = p
            return p
        }()
        let size = hosting?.fittingSize ?? NSSize(width: 352, height: 160)
        if let f = (screen ?? NSScreen.main)?.frame {
            p.setFrame(NSRect(x: f.midX - size.width / 2, y: f.midY - size.height / 2, width: size.width, height: size.height), display: true)
        }
        p.alphaValue = 1
        p.orderFrontRegardless()
        hideWork?.cancel()
        let w = DispatchWorkItem { [weak p] in
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; p?.animator().alphaValue = 0 }, completionHandler: { p?.orderOut(nil) })
        }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: w)
    }
}

struct HUDView: View {
    @ObservedObject var model: HUDModel
    @ObservedObject private var themes = ThemeStore.shared

    private var symbol: String {
        switch model.kind {
        case .brightness: return "sun.max.fill"
        case .volume: return model.muted || model.value == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill"
        }
    }

    var body: some View {
        // One compact row: the panel's slider and the percentage. The colours come from the active palette.
        HStack(spacing: 12) {
            BrandSlider(symbol: symbol, value: .constant(model.muted ? 0 : model.value))
            Text(verbatim: "\(Int(((model.muted ? 0 : model.value) * 100).rounded()))%")
                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                .foregroundStyle(Brand.cardText)
                .frame(width: 50, height: 26)
                // A chip of the card colour keeps the number readable over bright parts of an illustration.
                .background(Brand.card, in: Capsule())
        }
        .padding(.horizontal, 16)
        .frame(width: 320, height: 58)
        // A small container would only show the calm middle of the illustration, so anchor it to the top, where the motif is.
        .panelGlass(cornerRadius: 20, imageAlignment: .top)
        .id(themes.token)
        .padding(PanelMetrics.shadowPad)
        .environment(\.colorScheme, Brand.isLight ? .light : .dark)
    }
}
