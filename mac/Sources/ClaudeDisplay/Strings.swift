import Foundation

/// Sprache der App und des Displays: Deutsch oder Englisch (Standard: wie das System).
enum Lang {
    /// "de" oder "en"
    static var current: String {
        switch AppSettings.shared.language {
        case "de": return "de"
        case "en": return "en"
        default: return (Locale.preferredLanguages.first ?? "de").hasPrefix("de") ? "de" : "en"
        }
    }
    static var english: Bool { current == "en" }
}

/// Übersetzt einen deutschen Text (der Text selbst ist der Schlüssel). Platzhalter: %@ und %d.
func tr(_ de: String, _ args: CVarArg...) -> String {
    let text = Lang.english ? (Translations.en[de] ?? de) : de
    return args.isEmpty ? text : String(format: text, arguments: args)
}
