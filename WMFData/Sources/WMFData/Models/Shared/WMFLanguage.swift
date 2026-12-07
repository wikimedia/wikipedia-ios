import Foundation

public struct WMFLanguage: Equatable, Codable, Sendable, Identifiable {
    public let languageCode: String
    public let languageVariantCode: String?

    public init(languageCode: String, languageVariantCode: String?) {
        self.languageCode = languageCode
        self.languageVariantCode = languageVariantCode
    }

    /// Uniquely identifies the language including its variant, so that for example `zh-hans` and
    /// `zh-hant` are distinct. Computed, so it is not part of the `Codable` representation.
    public var id: String {
        [languageCode, languageVariantCode].compactMap { $0 }.joined(separator: "-")
    }

    public var localizedName: String {
        Locale.current.localizedString(forWikipediaLanguageCode: languageCode) ?? languageCode
    }

    /// The language's name in that language itself, such as "العربية" for Arabic. Falls back to
    /// `localizedName` when the system has no name for the code.
    public var nativeName: String {
        Locale.nativeName(forWikipediaLanguageCode: languageCode) ?? localizedName
    }

    /// These codes are old names of a Wikipedia. Each old subdomain redirects to the current one.
    public static let currentLanguageCodesByLegacyLanguageCode = ["yue": "zh-yue", "be-x-old": "be-tarask", "mo": "ro"]

    /// The Wikimedia REST API does not redirect from an old Wikipedia subdomain. It returns an error.
    /// Use this host for a REST API request.
    /// - Returns: The host with the current language code. If the language code of the host is not an old name, the result is the same host.
    public static func currentWikipediaHost(for host: String) -> String {
        let wikipediaDomainSuffix = ".wikipedia.org"
        guard host.hasSuffix(wikipediaDomainSuffix) else {
            return host
        }
        let languageCode = String(host.dropLast(wikipediaDomainSuffix.count))
        guard let currentLanguageCode = currentLanguageCodesByLegacyLanguageCode[languageCode] else {
            return host
        }
        return currentLanguageCode + wikipediaDomainSuffix
    }

    var isRTL: Bool {
        switch languageCode.lowercased() {
        case "arc", "arz", "ar", "azb", "bcc", "bqi", "ckb", "dv", "fa", "glk", "lrc", "he", "khw", "ks", "mzn", "nqo", "pnb", "ps", "sd", "ug", "ur", "yi":
            return true
        case "kk" where languageVariantCode?.lowercased() == "arab":
            return true
        case "ku" where languageVariantCode?.lowercased() == "arab":
            return true
        default:
            return false
        }
    }
}
