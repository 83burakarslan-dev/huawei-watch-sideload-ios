import Foundation

// In-app language (English, Turkish, Spanish, Catalan, German, French, Portuguese, Russian, Simplified Chinese), chosen from the globe menu on the main screen.
// The first launch follows the phone's language; English is the default for everything else.
//
// Calls stay L("English", "Turkish"). The other languages come from the tables in Translations.swift, keyed by the
// English text with %@ in place of each interpolated value. A text missing from a table (e.g. a new one) shows in English.
enum AppLanguage: String, CaseIterable, Identifiable {
    case english = "en"
    case turkish = "tr"
    case spanish = "es"
    case catalan = "ca"
    case german = "de"
    case french = "fr"
    case portuguese = "pt"
    case russian = "ru"
    case chineseSimplified = "zh-Hans"

    static let storageKey = "appLanguage"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .english: return "English"
        case .turkish: return "Türkçe"
        case .spanish: return "Español"
        case .catalan: return "Català"
        case .german: return "Deutsch"
        case .french: return "Français"
        case .portuguese: return "Português"
        case .russian: return "Русский"
        case .chineseSimplified: return "简体中文"
        }
    }

    // Set for one evaluation (see inEnglish): the log is always English, so logs pasted into issues read the same
    @TaskLocal static var forced: AppLanguage?

    /// The English text of whatever `text` builds with L(…). Pieces built earlier in another language (a label kept
    /// in a variable, an error made before) are put back in English from what L(…) recently returned.
    static func inEnglish(_ text: () -> String) -> String {
        let english = $forced.withValue(.english) { text() }
        return current == .english ? english : RecentTexts.toEnglish(english)
    }

    static var current: AppLanguage {
        if let forced { return forced }
        if let saved = UserDefaults.standard.string(forKey: storageKey), let language = AppLanguage(rawValue: saved) {
            return language
        }
        let phone = Locale.preferredLanguages.first ?? "en"
        return allCases.first { phone.hasPrefix($0.rawValue) } ?? .english
    }
}

/// The English text of an L("…") call: the template (with %@ for each value) and the values, so it can be translated.
struct LocalizedText: ExpressibleByStringInterpolation {
    var key: String
    var english: String
    var values: [String]

    init(stringLiteral value: String) {
        key = value
        english = value
        values = []
    }

    init(stringInterpolation: Interpolation) {
        key = stringInterpolation.key
        english = stringInterpolation.english
        values = stringInterpolation.values
    }

    struct Interpolation: StringInterpolationProtocol {
        var key = ""
        var english = ""
        var values: [String] = []

        init(literalCapacity: Int, interpolationCount: Int) {}

        mutating func appendLiteral(_ literal: String) {
            key += literal
            english += literal
        }

        mutating func appendInterpolation<T>(_ value: T) {
            let text = "\(value)"
            key += "%@"
            english += text
            values.append(text)
        }
    }

    func translated(_ table: [String: String]) -> String {
        guard let template = table[key] else { return english }
        guard !values.isEmpty else { return template }
        // Puts the values in place of each %@ (or %1$@, %2$@… when a translation changes their order)
        var result = ""
        var next = 0
        var rest = Substring(template)
        while let percent = rest.firstIndex(of: "%") {
            result += rest[..<percent]
            let after = rest[rest.index(after: percent)...]
            if after.hasPrefix("@") {
                result += next < values.count ? values[next] : ""
                next += 1
                rest = after.dropFirst()
            } else if let dollar = after.firstIndex(of: "$"), let n = Int(after[..<dollar]),
                      after[after.index(after: dollar)...].hasPrefix("@") {
                result += (1...values.count).contains(n) ? values[n - 1] : ""
                rest = after[after.index(dollar, offsetBy: 2)...]
            } else {
                result += "%"
                rest = after
            }
        }
        return result + rest
    }
}

/// What L(…) recently returned in another language, with the English text, so log lines can be made English.
enum RecentTexts {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var english: [String: String] = [:]

    static func remember(_ shown: String, english text: String) {
        // Short pieces ("VAR", "bayt") could match inside unrelated text
        guard shown != text, shown.count >= 6 else { return }
        lock.lock(); defer { lock.unlock() }
        if english.count > 4000 { english.removeAll() }
        english[shown] = text
    }

    static func toEnglish(_ line: String) -> String {
        lock.lock()
        let found = english.filter { line.contains($0.key) }
        lock.unlock()
        // Longest first, so a whole sentence wins over a piece of it
        return found.sorted { $0.key.count > $1.key.count }.reduce(line) { $0.replacingOccurrences(of: $1.key, with: $1.value) }
    }
}

/// Picks the text for the in-app language.
/// No String overload: Swift 6.4 picks it even for interpolated literals, so their translations were lost.
/// For a text kept in a variable, pass LocalizedText(stringLiteral: variable).
func L(_ english: LocalizedText, _ turkish: String) -> String {
    let shown = localized(english, turkish)
    if AppLanguage.forced == nil { RecentTexts.remember(shown, english: english.english) }
    return shown
}

private func localized(_ english: LocalizedText, _ turkish: String) -> String {
    switch AppLanguage.current {
    case .english: return english.english
    case .turkish: return turkish
    case .spanish: return english.translated(Translations.spanish)
    case .catalan: return english.translated(Translations.catalan)
    case .german: return english.translated(Translations.german)
    case .french: return english.translated(Translations.french)
    case .portuguese: return english.translated(Translations.portuguese)
    case .russian: return english.translated(Translations.russian)
    case .chineseSimplified: return english.translated(Translations.chineseSimplified)
    }
}


enum AppInfo {
    // CFBundleDisplayName, so a fork or a private build can carry its own name
    static var displayName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "HuaSideload"
    }
}

/// "45%", in Turkish "%45"
func percentText(_ fraction: Double) -> String {
    let percent = Int(fraction * 100)
    return AppLanguage.current == .turkish ? "%\(percent)" : "\(percent)%"
}
