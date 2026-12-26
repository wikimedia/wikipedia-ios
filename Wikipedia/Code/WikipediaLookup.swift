import Foundation
import WMFData
import WMF.WMFLogging
import CocoaLumberjackSwift

@objc class WikipediaLookup: NSObject {
    static let allWikipedias: [Wikipedia] = {
        guard let languagesFileURL = Bundle.wmf.url(forResource: "wikipedia-languages", withExtension: "json") else {
            return []
        }
        do {
            let data = try Data(contentsOf: languagesFileURL)
            return try JSONDecoder().decode([Wikipedia].self, from: data)
        } catch let error {
            DDLogError("Error decoding language list \(error)")
            return []
        }
    }()
    
    /// The languages that the user can add. Closed Wikipedias are not in this list.
    @objc static let allLanguageLinks: [MWKLanguageLink] = {
        return languageLinks(for: allWikipedias.filter { $0.isClosed != true })
    }()

    /// The languages of the closed Wikipedias. The user cannot add them, but a user who has one of them keeps it.
    @objc static let closedLanguageLinks: [MWKLanguageLink] = {
        return languageLinks(for: allWikipedias.filter { $0.isClosed == true })
    }()

    private static func languageLinks(for wikipedias: [Wikipedia]) -> [MWKLanguageLink] {
        return wikipedias.map { (wikipedia) -> MWKLanguageLink in
            var localizedName = wikipedia.localName
            if !wikipedia.languageCode.contains("-") {
                if let iOSLocalizedName = Locale.current.localizedString(forWikipediaLanguageCode: wikipedia.languageCode) {
                    localizedName = iOSLocalizedName
                }
            } else if !Locale.current.isEnglish {
                if let iOSLocalizedName = Locale.current.localizedString(forIdentifier: wikipedia.languageCode) {
                    localizedName = iOSLocalizedName
                }
            }
            return MWKLanguageLink(languageCode: wikipedia.languageCode, pageTitleText: "", name: wikipedia.languageName, localizedName: localizedName, languageVariantCode: nil, altISOCode: wikipedia.altISOCode)
        }
    }

    @objc static let allLanguageVariantsByWikipediaLanguageCode: [String:[MWKLanguageLink]] = {
        guard let languagesFileURL = Bundle.wmf.url(forResource: "wikipedia-language-variants", withExtension: "json") else {
            return [:]
        }
        do {
            let data = try Data(contentsOf: languagesFileURL)
            let entries = try JSONDecoder().decode([String : [WikipediaLanguageVariant]].self, from: data)
            return entries.mapValues { wikipediaLanguageVariants -> [MWKLanguageLink] in
                wikipediaLanguageVariants.map { wikipediaLanguageVariant in
 
                    var localizedName = wikipediaLanguageVariant.localName
                    if !Locale.current.isEnglish,
                        let iOSLocalizedName = Locale.current.localizedString(forIdentifier: wikipediaLanguageVariant.languageVariantCode) {
                        localizedName = iOSLocalizedName
                    }
                    
                    return MWKLanguageLink(languageCode: wikipediaLanguageVariant.languageCode, pageTitleText: "", name: wikipediaLanguageVariant.languageName, localizedName: localizedName, languageVariantCode: wikipediaLanguageVariant.languageVariantCode, altISOCode: nil)
                }
            }
        } catch let error {
            DDLogError("Error decoding language variant list \(error)")
            return [:]
        }
    }()
    
    static var allLanguageVariants: [WikipediaLanguageVariant]? {
        guard let languagesFileURL = Bundle.wmf.url(forResource: "wikipedia-language-variants", withExtension: "json") else {
            return nil
        }
        do {
            let data = try Data(contentsOf: languagesFileURL)
            let entries = try JSONDecoder().decode([String : [WikipediaLanguageVariant]].self, from: data)
            return entries.values.flatMap { $0 }
        } catch let error {
            DDLogError("Error decoding language variant list \(error)")
            return nil
        }
    }

    private static let legacyLanguageVariantCodesByLanguageVariantCode: [String: String] = {
        guard let allLanguageVariants else {
            return [:]
        }
        return Dictionary(allLanguageVariants.map { ($0.languageVariantCode, $0.legacyLanguageVariantCode) }, uniquingKeysWith: { first, _ in first })
    }()

    /// Returns the legacy MediaWiki variant code (e.g. zh-tw) for a BCP 47 language variant code (e.g. zh-Hant-TW)
    static func legacyLanguageVariantCode(for languageVariantCode: String) -> String? {
        return legacyLanguageVariantCodesByLanguageVariantCode[languageVariantCode]
    }
}
