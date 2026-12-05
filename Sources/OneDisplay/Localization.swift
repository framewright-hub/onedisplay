import Foundation

/// Interface languages. English is the language of the source; the others come from `Strings.table`.
enum Language: String, CaseIterable, Identifiable {
    case english = "en", polish = "pl", german = "de", dutch = "nl", japanese = "ja", finnish = "fi"

    var id: String { rawValue }

    /// The language's own name, as shown in the picker.
    var nativeName: String {
        switch self {
        case .english: return "English"
        case .polish: return "Polski"
        case .german: return "Deutsch"
        case .dutch: return "Nederlands"
        case .japanese: return "日本語"
        case .finnish: return "Suomi"
        }
    }

    /// Position of this language's column in `Strings.table`, nil for English.
    var column: Int? {
        switch self {
        case .english: return nil
        case .polish: return 0
        case .german: return 1
        case .dutch: return 2
        case .japanese: return 3
        case .finnish: return 4
        }
    }

    /// The first of the user's preferred system languages that OneDisplay speaks, else English.
    static var system: Language {
        for code in Locale.preferredLanguages {
            if let match = Language(rawValue: String(code.prefix(2)).lowercased()) { return match }
        }
        return .english
    }
}

/// The chosen language. "system" follows macOS; anything else is one of `Language`.
final class LanguageStore: ObservableObject {
    static let shared = LanguageStore()
    static let systemChoice = "system"
    /// Command line output stays in English whatever the interface language is.
    static var forceEnglish = false

    @Published var choice: String {
        didSet {
            guard choice != oldValue else { return }
            if persists { UserDefaults.standard.set(choice, forKey: "language") }
            resolve()
            NotificationCenter.default.post(name: .languageChanged, object: nil)
        }
    }
    private(set) var language: Language = .english
    private var persists = true

    /// Switches the language for this launch only, without saving it. Used to check live switching.
    func preview(_ code: String) {
        persists = false
        choice = code
        persists = true
    }

    private init() {
        // ONEDISPLAY_LANG overrides the saved choice for one launch (used for screenshots).
        choice = ProcessInfo.processInfo.environment["ONEDISPLAY_LANG"] ?? UserDefaults.standard.string(forKey: "language") ?? LanguageStore.systemChoice
        resolve()
    }

    private func resolve() { language = Language(rawValue: choice) ?? Language.system }

    func translate(_ key: String) -> String {
        guard !LanguageStore.forceEnglish, let column = language.column, let row = Strings.table[key], row.count > column else { return key }
        return row[column]
    }
}

extension Notification.Name {
    static let languageChanged = Notification.Name("OneDisplayLanguageChanged")
}

/// The text for `key` in the chosen language. The key is the English text itself, so a missing
/// translation falls back to English. Extra arguments fill `%@` and `%d` placeholders.
func L(_ key: String, _ args: CVarArg...) -> String {
    let text = LanguageStore.shared.translate(key)
    return args.isEmpty ? text : String(format: text, arguments: args)
}
