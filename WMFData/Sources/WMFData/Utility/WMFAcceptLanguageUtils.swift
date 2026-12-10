import Foundation

public struct WMFAcceptLanguageUtils {

    /// Legacy MediaWiki codes for the regional Chinese variants, as in the app's wikipedia-language-variants.json
    private static let legacyChineseRegionalVariantCodes: [String: String] = [
        "zh-Hans-CN": "zh-cn",
        "zh-Hans-MY": "zh-my",
        "zh-Hans-SG": "zh-sg",
        "zh-Hant-HK": "zh-hk",
        "zh-Hant-MO": "zh-mo",
        "zh-Hant-TW": "zh-tw"
    ]

    /// Legacy MediaWiki codes for the Serbian variants, as in the app's wikipedia-language-variants.json
    private static let legacySerbianVariantCodes: [String: String] = [
        "sr-Cyrl": "sr-ec",
        "sr-Latn": "sr-el"
    ]

    /// The MediaWiki code for an app language variant code, such as "zh-tw" for "zh-Hant-TW" or
    /// "kk-cyrl" for "kk-Cyrl". The API keys `varianttitles` by these codes.
    public static func mediaWikiLanguageVariantCode(forLanguageVariantCode languageVariantCode: String) -> String {
        legacyChineseRegionalVariantCodes[languageVariantCode]
            ?? legacySerbianVariantCodes[languageVariantCode]
            ?? languageVariantCode.lowercased()
    }

    /// The title from an API `varianttitles` dictionary for an app language variant code. Nil when
    /// there is no variant code or the dictionary has no title for it.
    public static func variantTitle(in variantTitles: [String: String]?, languageVariantCode: String?) -> String? {
        guard let variantTitles, let languageVariantCode else { return nil }
        let title = variantTitles[languageVariantCode]
            ?? variantTitles[mediaWikiLanguageVariantCode(forLanguageVariantCode: languageVariantCode)]
        return title?.isEmpty == false ? title : nil
    }

    /// mobile-html, feed/featured and the page summary drop the region from BCP 47 codes (zh-Hant-TW is served as zh-hant), so regional
    /// Chinese variants send the legacy code first, e.g. "zh-tw,zh-Hant-TW;q=0.9", like the Android app (T359822). Others send the BCP 47 code only.
    public static func acceptLanguageHeaderValue(forLanguageVariantCode languageVariantCode: String) -> String {
        guard let legacyLanguageVariantCode = legacyChineseRegionalVariantCodes[languageVariantCode] else {
            return languageVariantCode
        }
        return "\(legacyLanguageVariantCode),\(languageVariantCode);q=0.9"
    }
}
