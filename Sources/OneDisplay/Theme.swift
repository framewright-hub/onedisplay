import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

/// One colour palette. Roles are split into "on the panel background" and "inside a card",
/// because some palettes use light cards with dark text.
struct Theme: Identifiable {
    let id: String
    let name: String

    // Panel background and what sits directly on it.
    let bg: Color
    let text: Color
    let muted: Color
    let icon: Color
    let status: Color

    // Cards and their content.
    let card: Color
    let cardEdgeTop: Color
    let cardEdgeBottom: Color
    let cardText: Color
    let cardMuted: Color
    let cardValue: Color
    let cardAction: Color
    let cardIcon: Color
    let cardControl: Color
    let cardControlText: Color

    // Accent (about 10% of the surface): sliders, active and selected states, primary actions.
    let accent: Color
    let onAccent: Color
    /// Colour of "on" states such as HDR enabled. Usually the accent.
    let state: Color
    let toggleTint: Color

    // Controls on the background.
    let track: Color
    let control: Color
    let controlText: Color

    /// Premium palettes have an illustrated background and a shine on hover.
    var premium = false
    /// File name (without extension) of the background image in the app bundle, for premium palettes.
    var background: String? = nil
    /// Light palettes switch system controls to the light appearance.
    var isLight = false
    /// Supporting colour shown in the palette picker when the card fill is translucent.
    var swatch: Color? = nil

    /// Three swatches shown in the palette picker: dominant, supporting, accent.
    var swatches: [Color] { [bg, swatch ?? card.opacity(1), accent] }
}

extension Theme {
    private static let white = Color(hex: 0xFFFFFF)

    static let standard: [Theme] = [framewright, midnight, coral, slate, royalGold, electricLime]
    static let premiumSet: [Theme] = [midnightLuxe, sageSerenity, burgundyElegance, oceanBlue, burgundyCream, lavenderRoyal]
    /// Country themes: a national landmark scene along the bottom, an element of the flag in the top
    /// left corner, and the flag's colours as the palette.
    static let countries: [Theme] = [unitedStates, poland, germany, finland, netherlands, japan]

    /// Built in palettes. The user's own palette, when saved, is added by `ThemeStore`.
    static let all: [Theme] = standard + premiumSet + countries

    /// Poland: deep crimson night sky, the Tatra mountains with a highland chalet, the flag in the corner.
    static let poland: Theme = {
        let wine = Color(hex: 0x2B0A14), crimson = Color(hex: 0xDC143C), soft = Color(hex: 0xEBCDD3)
        return Theme(id: "poland", name: "Poland",
                     bg: wine, text: white, muted: soft, icon: soft, status: soft,
                     card: Color(hex: 0x3E1220, opacity: 0.62), cardEdgeTop: white.opacity(0.34), cardEdgeBottom: white.opacity(0.08),
                     cardText: white, cardMuted: soft, cardValue: soft, cardAction: white, cardIcon: soft,
                     cardControl: white.opacity(0.14), cardControlText: white,
                     accent: crimson, onAccent: white, state: crimson, toggleTint: crimson,
                     track: Color.black.opacity(0.4), control: Color(hex: 0x3E1220, opacity: 0.72), controlText: white,
                     premium: true, background: "poland", swatch: Color(hex: 0xF4F6FA))
    }()

    /// Germany: warm near black night sky, the Brandenburg Gate softly lit, the flag in the corner.
    static let germany: Theme = {
        let night = Color(hex: 0x14100E), gold = Color(hex: 0xE0A800), soft = Color(hex: 0xEADFCB)
        return Theme(id: "germany", name: "Germany",
                     bg: night, text: white, muted: soft, icon: soft, status: soft,
                     card: Color(hex: 0x2A231D, opacity: 0.62), cardEdgeTop: white.opacity(0.32), cardEdgeBottom: white.opacity(0.08),
                     cardText: white, cardMuted: soft, cardValue: gold, cardAction: white, cardIcon: soft,
                     cardControl: white.opacity(0.14), cardControlText: white,
                     accent: gold, onAccent: night, state: gold, toggleTint: gold,
                     track: Color.black.opacity(0.42), control: Color(hex: 0x2A231D, opacity: 0.72), controlText: white,
                     premium: true, background: "germany", swatch: Color(hex: 0xC8102E))
    }()

    /// Shared shape of a country theme on a dark ground: translucent cards, white text, one accent.
    private static func country(id: String, name: String, ground: UInt32, cardHex: UInt32, soft: UInt32, accent: UInt32,
                                onAccent: Color, valuesInAccent: Bool, swatch: UInt32) -> Theme {
        let softColor = Color(hex: soft), accentColor = Color(hex: accent)
        return Theme(id: id, name: name,
                     bg: Color(hex: ground), text: white, muted: softColor, icon: softColor, status: softColor,
                     card: Color(hex: cardHex, opacity: 0.62), cardEdgeTop: white.opacity(0.33), cardEdgeBottom: white.opacity(0.08),
                     cardText: white, cardMuted: softColor, cardValue: valuesInAccent ? accentColor : softColor, cardAction: white, cardIcon: softColor,
                     cardControl: white.opacity(0.14), cardControlText: white,
                     accent: accentColor, onAccent: onAccent, state: accentColor, toggleTint: accentColor,
                     track: Color.black.opacity(0.4), control: Color(hex: cardHex, opacity: 0.72), controlText: white,
                     premium: true, background: id, swatch: Color(hex: swatch))
    }

    /// Finland: deep blue night, a lake with pines and a sauna cabin, a ribbon of northern lights.
    static let finland = country(id: "finland", name: "Finland", ground: 0x081A33, cardHex: 0x12294A, soft: 0xC9D8EE, accent: 0x6FB1F0,
                                 onAccent: Color(hex: 0x081A33), valuesInAccent: true, swatch: 0xF4F6FA)

    /// Netherlands: navy night with an orange glow, windmills along a canal.
    static let netherlands = country(id: "netherlands", name: "Netherlands", ground: 0x0B1B3A, cardHex: 0x15284C, soft: 0xCBD5EA, accent: 0xF28C28,
                                     onAccent: Color(hex: 0x0B1B3A), valuesInAccent: true, swatch: 0xF4F6FA)

    /// Japan: indigo night with a crimson glow, a torii gate standing in calm water.
    static let japan = country(id: "japan", name: "Japan", ground: 0x120F1E, cardHex: 0x221C33, soft: 0xDCD3E6, accent: 0xE0364A,
                               onAccent: white, valuesInAccent: false, swatch: 0xF4F6FA)

    /// United States: navy night sky, the Statue of Liberty and a skyline at dusk, stars in the corner.
    static let unitedStates: Theme = {
        let navy = Color(hex: 0x0A2342), red = Color(hex: 0xC8323F), soft = Color(hex: 0xB9C7E0)
        return Theme(id: "united-states", name: "United States",
                     bg: navy, text: white, muted: soft, icon: soft, status: soft,
                     card: Color(hex: 0x10284E, opacity: 0.62), cardEdgeTop: white.opacity(0.34), cardEdgeBottom: white.opacity(0.08),
                     cardText: white, cardMuted: soft, cardValue: soft, cardAction: white, cardIcon: soft,
                     cardControl: white.opacity(0.14), cardControlText: white,
                     accent: red, onAccent: white, state: red, toggleTint: red,
                     track: Color.black.opacity(0.38), control: Color(hex: 0x10284E, opacity: 0.72), controlText: white,
                     premium: true, background: "united-states", swatch: Color(hex: 0xF4F6FA))
    }()

    /// Relative luminance of an sRGB colour given as 0xRRGGBB, from 0 (black) to 1 (white).
    static func luminance(_ hex: UInt32) -> Double {
        func channel(_ v: UInt32) -> Double {
            let c = Double(v) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel((hex >> 16) & 0xFF) + 0.7152 * channel((hex >> 8) & 0xFF) + 0.0722 * channel(hex & 0xFF)
    }

    /// The user's palette, built from three colours: background, cards and accent. Text colours are
    /// chosen for contrast against whichever of the three they sit on.
    static func custom(background: UInt32, card: UInt32, accent: UInt32, cardOpacity: Double = 1) -> Theme {
        func ink(on hex: UInt32) -> Color { luminance(hex) > 0.42 ? Color(hex: 0x14181F) : Color(hex: 0xF6F7F9) }
        let bg = Color(hex: background), cardColor = Color(hex: card, opacity: cardOpacity), accentColor = Color(hex: accent)
        let text = ink(on: background), cardText = ink(on: card)
        let lightBackground = luminance(background) > 0.42
        // The accent is used for values on cards only when it stands out from the card colour.
        let accentReadsOnCard = abs(luminance(accent) - luminance(card)) > 0.18
        return Theme(id: "custom", name: "Custom",
                     bg: bg, text: text, muted: text.opacity(0.66), icon: text.opacity(0.78), status: text.opacity(0.66),
                     card: cardColor, cardEdgeTop: cardText.opacity(0.3), cardEdgeBottom: cardText.opacity(0.08),
                     cardText: cardText, cardMuted: cardText.opacity(0.68), cardValue: accentReadsOnCard ? accentColor : cardText,
                     cardAction: cardText, cardIcon: cardText.opacity(0.8),
                     cardControl: cardText.opacity(0.14), cardControlText: cardText,
                     accent: accentColor, onAccent: ink(on: accent), state: accentColor, toggleTint: accentColor,
                     track: Color.black.opacity(lightBackground ? 0.14 : 0.3), control: cardColor, controlText: cardText,
                     isLight: lightBackground)
    }

    /// Midnight Luxe: near black, cool grey, gold, cream.
    static let midnightLuxe: Theme = {
        let black = Color(hex: 0x171717), gold = Color(hex: 0xD4AF37), cream = Color(hex: 0xF5E6C8), soft = Color(hex: 0xB4AC9A)
        return Theme(id: "midnight-luxe", name: "Midnight Luxe",
                     bg: black, text: cream, muted: soft, icon: gold, status: gold,
                     card: Color(hex: 0x1C1C1E, opacity: 0.64), cardEdgeTop: gold.opacity(0.5), cardEdgeBottom: gold.opacity(0.14),
                     cardText: cream, cardMuted: soft, cardValue: gold, cardAction: cream, cardIcon: gold,
                     cardControl: cream.opacity(0.12), cardControlText: cream,
                     accent: gold, onAccent: black, state: gold, toggleTint: gold,
                     track: Color.black.opacity(0.55), control: Color(hex: 0x1C1C1E, opacity: 0.72), controlText: cream,
                     premium: true, background: "midnight-luxe", swatch: Color(hex: 0x6B7280))
    }()

    /// Sage Serenity: deep green, sage, pale sage, cream. The only light palette.
    static let sageSerenity: Theme = {
        let deep = Color(hex: 0x243B35), mid = Color(hex: 0x4C6B5D), cream = Color(hex: 0xF1E9D2)
        return Theme(id: "sage-serenity", name: "Sage Serenity",
                     bg: Color(hex: 0xC9D4C4), text: deep, muted: mid, icon: mid, status: mid,
                     card: white.opacity(0.52), cardEdgeTop: white.opacity(0.95), cardEdgeBottom: deep.opacity(0.14),
                     cardText: deep, cardMuted: mid, cardValue: mid, cardAction: deep, cardIcon: mid,
                     cardControl: deep.opacity(0.12), cardControlText: deep,
                     accent: deep, onAccent: cream, state: deep, toggleTint: deep,
                     track: deep.opacity(0.18), control: white.opacity(0.6), controlText: deep,
                     premium: true, background: "sage-serenity", isLight: true, swatch: Color(hex: 0x6B8E7B))
    }()

    /// Burgundy Elegance: dark burgundy, wine, dusty pink, blush.
    static let burgundyElegance: Theme = {
        let burgundy = Color(hex: 0x4A1525), pink = Color(hex: 0xC98B9B), blush = Color(hex: 0xF4E6E8), rose = Color(hex: 0xE7B4C0)
        return Theme(id: "burgundy-elegance", name: "Burgundy Elegance",
                     bg: burgundy, text: blush, muted: rose, icon: rose, status: rose,
                     card: Color(hex: 0x3A0F1C, opacity: 0.6), cardEdgeTop: blush.opacity(0.4), cardEdgeBottom: blush.opacity(0.08),
                     cardText: blush, cardMuted: rose, cardValue: rose, cardAction: blush, cardIcon: pink,
                     cardControl: blush.opacity(0.14), cardControlText: blush,
                     accent: pink, onAccent: burgundy, state: pink, toggleTint: pink,
                     track: Color.black.opacity(0.36), control: Color(hex: 0x3A0F1C, opacity: 0.7), controlText: blush,
                     premium: true, background: "burgundy-elegance", swatch: Color(hex: 0x7A2946))
    }()

    /// Ocean Blue: deep navy, royal blue, sky blue, pale blue.
    static let oceanBlue: Theme = {
        let navy = Color(hex: 0x0B2545), sky = Color(hex: 0x5B9BD5), pale = Color(hex: 0xDCEAF7), soft = Color(hex: 0x8FBCE6)
        return Theme(id: "ocean-blue", name: "Ocean Blue",
                     bg: navy, text: pale, muted: soft, icon: soft, status: soft,
                     card: Color(hex: 0x081C38, opacity: 0.6), cardEdgeTop: pale.opacity(0.4), cardEdgeBottom: pale.opacity(0.08),
                     cardText: pale, cardMuted: soft, cardValue: soft, cardAction: pale, cardIcon: sky,
                     cardControl: pale.opacity(0.14), cardControlText: pale,
                     accent: sky, onAccent: navy, state: sky, toggleTint: sky,
                     track: Color.black.opacity(0.36), control: Color(hex: 0x081C38, opacity: 0.7), controlText: pale,
                     premium: true, background: "ocean-blue", swatch: Color(hex: 0x134074))
    }()

    /// Burgundy Cream: deep burgundy with cream silk and red blossoms, cream accent.
    static let burgundyCream: Theme = {
        let burgundy = Color(hex: 0x5C0B24), cream = Color(hex: 0xFFF4E6), soft = Color(hex: 0xE6CDB9), gold = Color(hex: 0xD9B77E)
        return Theme(id: "burgundy-cream", name: "Burgundy Cream",
                     bg: burgundy, text: cream, muted: soft, icon: gold, status: gold,
                     card: Color(hex: 0x3D0718, opacity: 0.62), cardEdgeTop: cream.opacity(0.42), cardEdgeBottom: cream.opacity(0.09),
                     cardText: cream, cardMuted: soft, cardValue: gold, cardAction: cream, cardIcon: gold,
                     cardControl: cream.opacity(0.14), cardControlText: cream,
                     accent: cream, onAccent: Color(hex: 0x4A0A1E), state: cream, toggleTint: gold,
                     track: Color.black.opacity(0.38), control: Color(hex: 0x3D0718, opacity: 0.74), controlText: cream,
                     premium: true, background: "burgundy-cream", swatch: Color(hex: 0x6A0D2A))
    }()

    /// Lavender Royal: pale lavender with royal purple silk and lavender sprigs. A light palette.
    static let lavenderRoyal: Theme = {
        let deep = Color(hex: 0x3B0A66), royal = Color(hex: 0x6A0DAD), mid = Color(hex: 0x6B45A0), pale = Color(hex: 0xF5EEFF)
        return Theme(id: "lavender-royal", name: "Lavender Royal",
                     bg: Color(hex: 0xE6D5FF), text: deep, muted: mid, icon: royal, status: royal,
                     card: white.opacity(0.56), cardEdgeTop: white.opacity(0.95), cardEdgeBottom: royal.opacity(0.16),
                     cardText: deep, cardMuted: mid, cardValue: royal, cardAction: deep, cardIcon: royal,
                     cardControl: royal.opacity(0.12), cardControlText: deep,
                     accent: royal, onAccent: pale, state: royal, toggleTint: royal,
                     track: royal.opacity(0.16), control: white.opacity(0.64), controlText: deep,
                     premium: true, background: "lavender-royal", isLight: true, swatch: Color(hex: 0xC9A0FF))
    }()

    /// Framewright brand: navy, brass, cyan, off-white. Dark translucent cards.
    static let framewright: Theme = {
        let navy = Color(hex: 0x102A45), brass = Color(hex: 0xB8873A), cyan = Color(hex: 0x6FA9CC), off = Color(hex: 0xF5F6F7)
        return Theme(id: "framewright", name: "Framewright",
                     bg: navy, text: off, muted: off.opacity(0.62), icon: cyan, status: brass,
                     card: off.opacity(0.07), cardEdgeTop: off.opacity(0.28), cardEdgeBottom: off.opacity(0.05),
                     cardText: off, cardMuted: off.opacity(0.62), cardValue: brass, cardAction: cyan, cardIcon: cyan,
                     cardControl: off.opacity(0.10), cardControlText: off,
                     accent: brass, onAccent: navy, state: brass, toggleTint: brass,
                     track: off.opacity(0.12), control: off.opacity(0.10), controlText: off)
    }()

    /// Midnight Navy, Champagne, Dusty Rose, Pearl White.
    static let midnight: Theme = {
        let navy = Color(hex: 0x192A56), champagne = Color(hex: 0xF7D794), rose = Color(hex: 0xEDA6A3), pearl = Color(hex: 0xFCFBFB)
        let soft = Color(hex: 0xAEB9D6)
        return Theme(id: "midnight", name: "Midnight",
                     bg: navy, text: pearl, muted: soft, icon: soft, status: rose,
                     card: Color(hex: 0x33477A, opacity: 0.55), cardEdgeTop: pearl.opacity(0.24), cardEdgeBottom: pearl.opacity(0.05),
                     cardText: pearl, cardMuted: soft, cardValue: champagne, cardAction: pearl, cardIcon: soft,
                     cardControl: pearl.opacity(0.12), cardControlText: pearl,
                     accent: champagne, onAccent: navy, state: rose, toggleTint: champagne,
                     track: Color.black.opacity(0.24), control: Color(hex: 0x33477A), controlText: pearl)
    }()

    /// Coral and navy.
    static let coral: Theme = {
        let navy = Color(hex: 0x172A46), coral = Color(hex: 0xFF6B5B), soft = Color(hex: 0x9DB0CC)
        return Theme(id: "coral", name: "Coral Navy",
                     bg: navy, text: white, muted: soft, icon: soft, status: soft,
                     card: Color(hex: 0x2B4670, opacity: 0.55), cardEdgeTop: white.opacity(0.22), cardEdgeBottom: white.opacity(0.05),
                     cardText: white, cardMuted: soft, cardValue: coral, cardAction: Color(hex: 0xC9D6EA), cardIcon: soft,
                     cardControl: white.opacity(0.12), cardControlText: white,
                     accent: coral, onAccent: navy, state: coral, toggleTint: coral,
                     track: Color.black.opacity(0.24), control: Color(hex: 0x2B4670), controlText: white)
    }()

    /// Slate: Slate Navy, Deep Slate, Blue Gray, Cool Mist, Frost White. No colour accent.
    static let slate: Theme = {
        let navy = Color(hex: 0x0F172A), deep = Color(hex: 0x334155), gray = Color(hex: 0x94A3B8), mist = Color(hex: 0xE2E8F0), frost = Color(hex: 0xF8FAFC)
        return Theme(id: "slate", name: "Slate",
                     bg: navy, text: frost, muted: gray, icon: mist, status: gray,
                     card: deep.opacity(0.45), cardEdgeTop: gray.opacity(0.38), cardEdgeBottom: gray.opacity(0.08),
                     cardText: frost, cardMuted: gray, cardValue: gray, cardAction: mist, cardIcon: mist,
                     cardControl: deep, cardControlText: frost,
                     accent: mist, onAccent: navy, state: frost, toggleTint: gray,
                     track: deep, control: deep, controlText: frost)
    }()

    /// Navy, blue and gold in a 60/30/10 split.
    static let royalGold: Theme = {
        let navy = Color(hex: 0x14315F), blue = Color(hex: 0x2E6FB7), gold = Color(hex: 0xE3A72F), pale = Color(hex: 0xE6F1FB)
        return Theme(id: "royal-gold", name: "Royal Gold",
                     bg: navy, text: white, muted: Color(hex: 0xB5D4F4), icon: Color(hex: 0xB5D4F4), status: Color(hex: 0xB5D4F4),
                     card: blue, cardEdgeTop: white.opacity(0.32), cardEdgeBottom: white.opacity(0.05),
                     cardText: white, cardMuted: pale, cardValue: pale, cardAction: white, cardIcon: white,
                     cardControl: navy, cardControlText: white,
                     accent: gold, onAccent: navy, state: gold, toggleTint: gold,
                     track: navy, control: blue, controlText: white)
    }()

    /// Deep navy, electric blue and lime in a 60/30/10 split.
    static let electricLime: Theme = {
        let navy = Color(hex: 0x01112B), blue = Color(hex: 0x023FFC), lime = Color(hex: 0x8BED02)
        return Theme(id: "electric-lime", name: "Electric Lime",
                     bg: navy, text: white, muted: Color(hex: 0x9FB4E8), icon: Color(hex: 0x9FB4E8), status: Color(hex: 0x9FB4E8),
                     card: blue, cardEdgeTop: white.opacity(0.30), cardEdgeBottom: white.opacity(0.05),
                     cardText: white, cardMuted: Color(hex: 0xD6E0FF), cardValue: lime, cardAction: white, cardIcon: white,
                     cardControl: navy, cardControlText: white,
                     accent: lime, onAccent: navy, state: lime, toggleTint: lime,
                     track: navy, control: blue, controlText: white)
    }()
}

final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()
    @Published var id: String {
        didSet { UserDefaults.standard.set(id, forKey: "theme") }
    }

    /// The one palette the user can define: background, cards and accent as 0xRRGGBB. Saving again replaces it.
    @Published private(set) var customColors: [Int]?
    private(set) var customTheme: Theme?
    /// Bumped when the Custom palette is saved again, so views redraw even though the palette id is unchanged.
    @Published private(set) var revision = 0

    private init() {
        // ONEDISPLAY_THEME overrides the saved choice for one launch (used for screenshots).
        id = ProcessInfo.processInfo.environment["ONEDISPLAY_THEME"] ?? UserDefaults.standard.string(forKey: "theme") ?? Theme.framewright.id
        // ONEDISPLAY_CUSTOM=RRGGBB,RRGGBB,RRGGBB supplies a Custom palette for one launch without saving it.
        let override = ProcessInfo.processInfo.environment["ONEDISPLAY_CUSTOM"]?.split(separator: ",").compactMap { Int($0, radix: 16) }
        if let saved = override ?? (UserDefaults.standard.array(forKey: "customTheme") as? [Int]), saved.count == 3 {
            customColors = saved
            // With a background image supplied for a preview (ONEDISPLAY_BG) the cards go translucent, as in the illustrated palettes.
            let translucent = override != nil && ProcessInfo.processInfo.environment["ONEDISPLAY_BG"] != nil
            customTheme = Theme.custom(background: UInt32(saved[0]), card: UInt32(saved[1]), accent: UInt32(saved[2]), cardOpacity: translucent ? 0.6 : 1)
        }
    }

    var current: Theme {
        if id == "custom", let customTheme { return customTheme }
        return Theme.all.first { $0.id == id } ?? .framewright
    }

    /// Palettes offered under "Standard": the built in ones, then Custom once it has been saved.
    var standardChoices: [Theme] { Theme.standard + (customTheme.map { [$0] } ?? []) }

    /// Value views key on, so they rebuild when the palette or the Custom colours change.
    var token: String { "\(id)-\(revision)-\(LanguageStore.shared.language.rawValue)" }

    /// Makes every view that keys on `token` rebuild, after the interface language changed.
    func languageDidChange() { revision += 1 }

    /// Saves the Custom palette, replacing any earlier one, and switches to it.
    func saveCustom(background: UInt32, card: UInt32, accent: UInt32) {
        let colors = [Int(background), Int(card), Int(accent)]
        UserDefaults.standard.set(colors, forKey: "customTheme")
        customTheme = Theme.custom(background: background, card: card, accent: accent)
        customColors = colors
        revision += 1
        id = "custom"
    }
}

/// Colours of the active palette, by role.
enum Brand {
    private static var t: Theme { ThemeStore.shared.current }
    static var bg: Color { t.bg }
    static var text: Color { t.text }
    static var muted: Color { t.muted }
    static var icon: Color { t.icon }
    static var status: Color { t.status }
    static var card: Color { t.card }
    static var cardEdgeTop: Color { t.cardEdgeTop }
    static var cardEdgeBottom: Color { t.cardEdgeBottom }
    static var cardText: Color { t.cardText }
    static var cardMuted: Color { t.cardMuted }
    static var cardValue: Color { t.cardValue }
    static var cardAction: Color { t.cardAction }
    static var cardIcon: Color { t.cardIcon }
    static var cardControl: Color { t.cardControl }
    static var cardControlText: Color { t.cardControlText }
    static var accent: Color { t.accent }
    static var onAccent: Color { t.onAccent }
    static var state: Color { t.state }
    static var toggleTint: Color { t.toggleTint }
    static var track: Color { t.track }
    static var control: Color { t.control }
    static var controlText: Color { t.controlText }
    static var premium: Bool { t.premium }
    static var isLight: Bool { t.isLight }

    private static var imageCache: [String: NSImage] = [:]
    /// Background illustration of the active palette, if it has one and the app bundle contains it.
    static var backgroundImage: NSImage? {
        // ONEDISPLAY_BG=<file> previews a background that is not bundled yet, for one launch.
        if let path = ProcessInfo.processInfo.environment["ONEDISPLAY_BG"] {
            if let cached = imageCache[path] { return cached }
            guard let image = NSImage(contentsOfFile: path) else { return nil }
            imageCache[path] = image
            return image
        }
        guard let name = t.background else { return nil }
        if let cached = imageCache[name] { return cached }
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "backgrounds"),
              let image = NSImage(contentsOf: url) else { return nil }
        imageCache[name] = image
        return image
    }
}
