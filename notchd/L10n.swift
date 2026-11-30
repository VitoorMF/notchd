import Foundation

/// Idioma da interface: português para quem usa o Mac em português, inglês para o resto.
///
/// Os textos ficam em português no código; a tradução está em `Localizable.xcstrings`.
/// Todo texto de interface passa por `tr("…")`, que busca no idioma escolhido aqui, e não
/// no que o macOS escolheria sozinho: sem isso, um Mac em alemão cairia no português.
enum L10n {
    /// Ajuste "Idioma" (em Geral): "pt-BR", "en" ou vazio para seguir o Mac.
    /// Também dá para forçar ao abrir: notchd -appLanguage en
    static let overrideKey = "appLanguage"

    /// O idioma em uso nesta execução ("pt-BR" ou "en"); só muda ao reabrir o app.
    static let language = resolve()

    /// O idioma que o ajuste e o Mac pedem agora (pode diferir de `language` até reabrir).
    static func resolve() -> String {
        if let forced = UserDefaults.standard.string(forKey: overrideKey), ["pt-BR", "en"].contains(forced) {
            return forced
        }
        // O primeiro idioma da lista do usuário que o app fala; nenhum dos dois, inglês.
        for preferred in Locale.preferredLanguages {
            if preferred.hasPrefix("pt") { return "pt-BR" }
            if preferred.hasPrefix("en") { return "en" }
        }
        return "en"
    }

    static var isPortuguese: Bool { language == "pt-BR" }

    /// Onde estão os textos do idioma escolhido.
    static let bundle: Bundle = {
        Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)) ?? .main
    }()

    /// Para datas e números. Usa a região do usuário quando ela é do mesmo idioma
    /// (inglês britânico continua britânico); senão, a região padrão do idioma.
    static let locale: Locale = {
        let code = isPortuguese ? "pt" : "en"
        if Locale.current.language.languageCode?.identifier == code { return .current }
        return Locale(identifier: isPortuguese ? "pt_BR" : "en_US")
    }()
}

/// O texto no idioma da interface. A chave é o próprio texto em português.
func tr(_ text: String.LocalizationValue) -> String {
    String(localized: text, bundle: L10n.bundle, locale: L10n.locale)
}
