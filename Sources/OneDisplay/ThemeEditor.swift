import AppKit
import SwiftUI

extension Color {
    /// 0xRRGGBB in sRGB.
    var hex: UInt32 {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .black
        let r = UInt32((min(max(c.redComponent, 0), 1) * 255).rounded())
        let g = UInt32((min(max(c.greenComponent, 0), 1) * 255).rounded())
        let b = UInt32((min(max(c.blueComponent, 0), 1) * 255).rounded())
        return r << 16 | g << 8 | b
    }
}

/// Colour maths for the palette creator. All components are 0...1.
enum ColorMath {
    static func rgb(h: Double, s: Double, b: Double) -> (r: Double, g: Double, b: Double) {
        let hh = (h.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1) * 6
        let i = Int(hh), f = hh - Double(Int(hh))
        let p = b * (1 - s), q = b * (1 - s * f), t = b * (1 - s * (1 - f))
        switch i % 6 {
        case 0: return (b, t, p)
        case 1: return (q, b, p)
        case 2: return (p, b, t)
        case 3: return (p, q, b)
        case 4: return (t, p, b)
        default: return (b, p, q)
        }
    }

    /// Hue is nil for greys, where it is undefined; callers keep the previous hue then.
    static func hsb(r: Double, g: Double, b: Double) -> (h: Double?, s: Double, b: Double) {
        let maxV = max(r, g, b), minV = min(r, g, b), d = maxV - minV
        let s = maxV == 0 ? 0 : d / maxV
        guard d > 0.0001 else { return (nil, s, maxV) }
        var h: Double
        if maxV == r { h = (g - b) / d } else if maxV == g { h = 2 + (b - r) / d } else { h = 4 + (r - g) / d }
        h /= 6
        if h < 0 { h += 1 }
        return (h, s, maxV)
    }

    /// Plain device conversion, without a print profile.
    static func cmyk(r: Double, g: Double, b: Double) -> (c: Double, m: Double, y: Double, k: Double) {
        let k = 1 - max(r, g, b)
        guard k < 0.9999 else { return (0, 0, 0, 1) }
        return ((1 - r - k) / (1 - k), (1 - g - k) / (1 - k), (1 - b - k) / (1 - k), k)
    }

    static func rgb(c: Double, m: Double, y: Double, k: Double) -> (r: Double, g: Double, b: Double) {
        ((1 - c) * (1 - k), (1 - m) * (1 - k), (1 - y) * (1 - k))
    }

    static func hex(r: Double, g: Double, b: Double) -> UInt32 {
        UInt32((r * 255).rounded()) << 16 | UInt32((g * 255).rounded()) << 8 | UInt32((b * 255).rounded())
    }
}

/// Working colours of the palette creator. They start from the saved Custom palette, or from navy, a
/// lighter navy and brass. Each colour is kept as hue, saturation and brightness, so the hue survives
/// when a colour is dragged to grey or black.
final class ThemeEditor: ObservableObject {
    static let shared = ThemeEditor()

    enum Slot: Int, CaseIterable, Identifiable {
        case background, card, accent
        var id: Int { rawValue }
        var title: String { [L("Background"), L("Cards"), L("Accent")][rawValue] }
        var note: String { [L("Dominant colour of the panels"), L("Tiles, cards and buttons"), L("Sliders, values, active items")][rawValue] }
    }

    @Published var hsb: [[Double]]
    @Published var active: Slot = .accent
    /// Text being typed into the code fields. A field shows its draft while it is edited and the
    /// formatted colour otherwise.
    @Published var drafts: [String: String] = [:]
    @Published var status: String?

    private init() {
        let saved = ThemeStore.shared.customColors
        let start: [UInt32] = [UInt32(saved?[0] ?? 0x102A45), UInt32(saved?[1] ?? 0x24405F), UInt32(saved?[2] ?? 0xB8873A)]
        hsb = start.map { hex in
            let v = ColorMath.hsb(r: Double((hex >> 16) & 0xFF) / 255, g: Double((hex >> 8) & 0xFF) / 255, b: Double(hex & 0xFF) / 255)
            return [v.h ?? 0, v.s, v.b]
        }
    }

    // MARK: Reading

    func rgb(_ slot: Slot) -> (r: Double, g: Double, b: Double) {
        let v = hsb[slot.rawValue]
        return ColorMath.rgb(h: v[0], s: v[1], b: v[2])
    }

    func hex(_ slot: Slot) -> UInt32 { let c = rgb(slot); return ColorMath.hex(r: c.r, g: c.g, b: c.b) }
    func color(_ slot: Slot) -> Color { Color(hex: hex(slot)) }

    var draft: Theme { Theme.custom(background: hex(.background), card: hex(.card), accent: hex(.accent)) }

    // MARK: Changing the active colour

    /// From the colour field and the hue bar.
    func setHSB(h: Double? = nil, s: Double? = nil, b: Double? = nil) {
        var v = hsb[active.rawValue]
        if let h { v[0] = min(max(h, 0), 0.9999) }
        if let s { v[1] = min(max(s, 0), 1) }
        if let b { v[2] = min(max(b, 0), 1) }
        hsb[active.rawValue] = v
        drafts = [:]
        status = nil
    }

    private func setRGB(_ r: Double, _ g: Double, _ b: Double, keeping key: String) {
        let v = ColorMath.hsb(r: r, g: g, b: b)
        hsb[active.rawValue] = [v.h ?? hsb[active.rawValue][0], v.s, v.b]
        drafts = drafts.filter { $0.key == key }
        status = nil
    }

    /// Formatted value of a code field for the active colour.
    func formatted(_ key: String) -> String {
        let c = rgb(active)
        let k = ColorMath.cmyk(r: c.r, g: c.g, b: c.b)
        switch key {
        case "hex": return String(format: "%06X", hex(active))
        case "r": return "\(Int((c.r * 255).rounded()))"
        case "g": return "\(Int((c.g * 255).rounded()))"
        case "b": return "\(Int((c.b * 255).rounded()))"
        case "c": return "\(Int((k.c * 100).rounded()))"
        case "m": return "\(Int((k.m * 100).rounded()))"
        case "y": return "\(Int((k.y * 100).rounded()))"
        default: return "\(Int((k.k * 100).rounded()))"
        }
    }

    /// Applies typed text. Returns false when the text is not a complete, valid value yet.
    @discardableResult
    func apply(_ key: String, _ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let c = rgb(active)
        if key == "hex" {
            let digits = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
            guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return false }
            setRGB(Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255, keeping: key)
            return true
        }
        guard let number = Double(trimmed.replacingOccurrences(of: ",", with: ".")) else { return false }
        if ["r", "g", "b"].contains(key) {
            guard (0...255).contains(number) else { return false }
            let v = number / 255
            setRGB(key == "r" ? v : c.r, key == "g" ? v : c.g, key == "b" ? v : c.b, keeping: key)
            return true
        }
        guard (0...100).contains(number) else { return false }
        var k = ColorMath.cmyk(r: c.r, g: c.g, b: c.b)
        let v = number / 100
        switch key {
        case "c": k.c = v
        case "m": k.m = v
        case "y": k.y = v
        default: k.k = v
        }
        let out = ColorMath.rgb(c: k.c, m: k.m, y: k.y, k: k.k)
        setRGB(out.r, out.g, out.b, keeping: key)
        return true
    }

    func text(_ key: String) -> Binding<String> {
        Binding(get: { self.drafts[key] ?? self.formatted(key) },
                set: { new in
                    guard new != (self.drafts[key] ?? self.formatted(key)) else { return }
                    self.drafts[key] = new
                    self.apply(key, new)
                })
    }

    func select(_ slot: Slot) {
        active = slot
        drafts = [:]
    }

    func save() {
        ThemeStore.shared.saveCustom(background: hex(.background), card: hex(.card), accent: hex(.accent))
        drafts = [:]
        status = L("Saved and applied as Custom.")
    }
}

/// Palette creator: three colours, an in-app colour picker with code fields, a small live preview and
/// one saved result, always called Custom.
struct CustomPaletteCard: View {
    @ObservedObject private var editor = ThemeEditor.shared
    @ObservedObject private var themes = ThemeStore.shared

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    ForEach(ThemeEditor.Slot.allCases) { slot in
                        let on = editor.active == slot
                        Button { editor.select(slot) } label: {
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(editor.color(slot)).frame(width: 22, height: 22)
                                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.white.opacity(0.6), lineWidth: 1))
                                Text(slot.title).font(.system(size: 12.5, weight: on ? .semibold : .regular)).foregroundStyle(Brand.cardText)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                            .frame(height: 34)
                            .background(Brand.cardControl, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(on ? Brand.state : Color.clear, lineWidth: 1.5))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(slot.note)
                    }
                }
                Text(editor.active.note).font(.system(size: 11)).foregroundStyle(Brand.cardMuted)

                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 9) {
                        ColorField(editor: editor)
                        HueBar(editor: editor)
                    }
                    ThemePreview(theme: editor.draft)
                }

                VStack(alignment: .leading, spacing: 7) {
                    codeRow("HEX", [("hex", 84)], prefix: "#")
                    codeRow("RGB", [("r", 50), ("g", 50), ("b", 50)])
                    codeRow("CMYK", [("c", 50), ("m", 50), ("y", 50), ("k", 50)])
                }

                Divider().overlay(Brand.cardMuted.opacity(0.35))
                HStack(spacing: 10) {
                    Text(editor.status ?? (themes.customColors == nil ? L("Saved as one palette called Custom.") : L("Saving replaces your current Custom palette.")))
                        .font(.system(size: 11.5)).foregroundStyle(Brand.cardMuted).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    SmallButton(title: L("Save as Custom"), primary: true) { editor.save() }
                }
            }
        }
    }

    private func codeRow(_ title: String, _ fields: [(String, CGFloat)], prefix: String? = nil) -> some View {
        HStack(spacing: 7) {
            Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Brand.cardMuted).frame(width: 44, alignment: .leading)
            ForEach(fields, id: \.0) { key, width in
                HStack(spacing: 2) {
                    if let prefix { Text(prefix).font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(Brand.cardMuted) }
                    TextField("", text: editor.text(key))
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(Brand.cardText)
                }
                .padding(.horizontal, 8)
                .frame(width: width, height: 26)
                .background(Brand.track, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .help(key == "hex" ? L("Six hex digits") : (["r", "g", "b"].contains(key) ? L("%@: 0 to 255", key.uppercased()) : L("%@: 0 to 100", key.uppercased())))
            }
            Spacer(minLength: 0)
        }
    }
}

/// Saturation across, brightness down, for the active colour's hue.
struct ColorField: View {
    @ObservedObject var editor: ThemeEditor
    private let size = CGSize(width: 236, height: 132)

    var body: some View {
        let v = editor.hsb[editor.active.rawValue]
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        ZStack(alignment: .topLeading) {
            shape.fill(Color(hue: v[0], saturation: 1, brightness: 1))
            shape.fill(LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing))
            shape.fill(LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom))
            Circle().strokeBorder(Color.white, lineWidth: 2)
                .background(Circle().fill(editor.color(editor.active)))
                .frame(width: 16, height: 16)
                .shadow(color: .black.opacity(0.5), radius: 1.5)
                .offset(x: CGFloat(v[1]) * size.width - 8, y: CGFloat(1 - v[2]) * size.height - 8)
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { g in
            editor.setHSB(s: Double(g.location.x / size.width), b: 1 - Double(g.location.y / size.height))
        })
        .help(L("Drag to choose saturation and brightness"))
    }
}

struct HueBar: View {
    @ObservedObject var editor: ThemeEditor
    private let size = CGSize(width: 236, height: 16)

    var body: some View {
        let hue = editor.hsb[editor.active.rawValue][0]
        ZStack(alignment: .leading) {
            Capsule().fill(LinearGradient(colors: stride(from: 0.0, through: 1.0, by: 1.0 / 12).map { Color(hue: $0, saturation: 1, brightness: 1) },
                                          startPoint: .leading, endPoint: .trailing))
            Circle().strokeBorder(Color.white, lineWidth: 2)
                .background(Circle().fill(Color(hue: hue, saturation: 1, brightness: 1)))
                .frame(width: 18, height: 18)
                .shadow(color: .black.opacity(0.5), radius: 1.5)
                .offset(x: CGFloat(hue) * size.width - 9)
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { g in editor.setHSB(h: Double(g.location.x / size.width)) })
        .help(L("Drag to choose the hue"))
    }
}

/// A miniature of the panel drawn in a given palette, independent of the active one.
struct ThemePreview: View {
    let theme: Theme

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("OneDisplay").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.text)
                Spacer()
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(theme.accent).frame(width: 16, height: 12)
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(L("Brightness")).font(.system(size: 9, weight: .semibold)).foregroundStyle(theme.cardText)
                    Spacer()
                    Text(verbatim: "70%").font(.system(size: 8.5, weight: .medium)).foregroundStyle(theme.cardValue)
                }
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.track)
                    Capsule().fill(theme.accent).frame(width: 98)
                    Circle().fill(Color.white).frame(width: 9, height: 9).offset(x: 88)
                }
                .frame(height: 11)
            }
            .padding(7)
            .background(theme.card, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(theme.cardEdgeTop, lineWidth: 0.8))
            HStack(spacing: 6) {
                ForEach([L("Resolution"), "HDR"], id: \.self) { title in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(theme.cardText)
                        Text(verbatim: title == "HDR" ? L("On") : "3440 × 1440").font(.system(size: 7.5, weight: .medium)).foregroundStyle(theme.cardValue)
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.card, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(title == "HDR" ? theme.state : theme.cardEdgeTop, lineWidth: 0.8))
                }
            }
            HStack(spacing: 5) {
                Text(L("Settings")).font(.system(size: 8, weight: .semibold)).foregroundStyle(theme.onAccent)
                    .padding(.horizontal, 7).frame(height: 15).background(theme.accent, in: Capsule())
                Text(L("Updates")).font(.system(size: 8, weight: .semibold)).foregroundStyle(theme.controlText)
                    .padding(.horizontal, 7).frame(height: 15).background(theme.control, in: Capsule())
                Spacer()
            }
        }
        .padding(10)
        .frame(width: 176)
        .background(theme.bg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
    }
}
