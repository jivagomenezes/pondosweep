import Foundation

/// Inglês é o idioma principal; português entra quando o idioma preferido do Mac é português.
enum L10n {
    static let isPortuguese: Bool = {
        let first = Locale.preferredLanguages.first?.lowercased() ?? "en"
        return first.hasPrefix("pt")
    }()

    static var locale: Locale { Locale(identifier: isPortuguese ? (Locale.current.language.region?.identifier == "PT" ? "pt_PT" : "pt_BR") : "en_US") }
}

/// Texto da interface: `L("English", "Português")`.
func L(_ en: String, _ pt: String) -> String { L10n.isPortuguese ? pt : en }
