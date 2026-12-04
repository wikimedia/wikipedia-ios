import Foundation

/// Utility for making API calls that update prebuilt lists of information about different language Wikipedias
struct WikipediaLanguageCommandLineUtilityAPI {

    // Norwegian (Bokmål) has a different ISO code than its subdomain. The app uses the ISO code to fill preferredLanguages from the iOS device languages, and to select the correct article language from the langlinks endpoint.
    // https://phabricator.wikimedia.org/T276645
    // https://phabricator.wikimedia.org/T272193
    //
    // Alemannisch uses "als" in MediaWiki, but ISO 639-3 assigns "als" to Albanian (Tosk). The standard code is "gsw".
    // Locale.localizedString(forWikipediaLanguageCode:) in WMFData handles the display name of "als".
    // https://phabricator.wikimedia.org/T398296
    private static let alternativeISOCodes = ["no": "nb", "als": "gsw"]

    // These codes are old names of a Wikipedia that is in the list with its current subdomain. Their subdomains redirect to the current one.
    // Users can have these codes in their saved languages, so the codes stay in the list while the current Wikipedia is open.
    private static let legacyLanguageCodes = ["yue": "zh-yue", "be-x-old": "be-tarask"]

    // The site matrix does not return testwiki and test2wiki.
    private static let testWikipedias = [
        Wikipedia(languageCode: "test", languageName: "Test", localName: "Test", altISOCode: nil),
        Wikipedia(languageCode: "test2", languageName: "Test 2", localName: "Test 2", altISOCode: nil)
    ]

    private static let maximumAttempts = 5
    private static let maximumSecondsBetweenAttempts: Double = 120

    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpAdditionalHeaders = ["User-Agent": "wikipedia-ios Update Languages tool (https://github.com/wikimedia/wikipedia-ios)"]
        configuration.timeoutIntervalForRequest = 30
        session = URLSession(configuration: configuration)
    }

    func getSites() async throws -> [Wikipedia] {
        let siteMatrixURL = URL(string: "https://meta.wikimedia.org/w/api.php?action=sitematrix&smsiteprop=url%7Cdbname%7Ccode%7Csitename%7Clang&format=json&formatversion=2&origin=*")!
        let data = try await getData(from: siteMatrixURL)
        // Codable cannot decode this response, because "sitematrix" is a dictionary with arbitrary keys and values of mixed types:
        // "sitematrix": {
        //    "count": 951,
        //    "0": { "code": "aa", "name": "Qafár af", ... },
        //    "1": { "code": "ab", "name": "аԥсшәа", ... },
        //    "specials": [ ... ]
        // }
        guard let jsonObject = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let siteMatrix = jsonObject["sitematrix"] as? [String: Any] else {
            throw WikipediaLanguageUtilityAPIError.unexpectedSiteMatrix
        }
        let wikipedias = Self.wikipedias(from: siteMatrix)
        guard !wikipedias.isEmpty else {
            throw WikipediaLanguageUtilityAPIError.unexpectedSiteMatrix
        }
        return wikipedias + Self.testWikipedias
    }

    /// A language is in the list only when it has an open site on wikipedia.org. The language code is the subdomain of that site.
    /// This rule excludes closed Wikipedias, and languages that only have other projects or an Incubator wiki.
    static func wikipedias(from siteMatrix: [String: Any]) -> [Wikipedia] {
        var wikipediasByLanguageCode: [String: Wikipedia] = [:]
        let languages = siteMatrix.values.compactMap { $0 as? [String: Any] }
        for language in languages {
            guard let name = language["name"] as? String,
                  let localName = language["localname"] as? String,
                  let sites = language["site"] as? [[String: Any]] else {
                continue
            }
            for site in sites {
                guard let languageCode = openWikipediaLanguageCode(of: site) else {
                    continue
                }
                wikipediasByLanguageCode[languageCode] = Wikipedia(languageCode: languageCode, languageName: name, localName: localName, altISOCode: alternativeISOCodes[languageCode])
            }
        }
        for (legacyLanguageCode, currentLanguageCode) in legacyLanguageCodes {
            guard let current = wikipediasByLanguageCode[currentLanguageCode] else {
                continue
            }
            wikipediasByLanguageCode[legacyLanguageCode] = Wikipedia(languageCode: legacyLanguageCode, languageName: current.languageName, localName: current.localName, altISOCode: nil)
        }
        return Array(wikipediasByLanguageCode.values)
    }

    private static func openWikipediaLanguageCode(of site: [String: Any]) -> String? {
        guard let urlString = site["url"] as? String,
              let host = URLComponents(string: urlString)?.host,
              host.hasSuffix(".wikipedia.org"),
              let languageCode = host.components(separatedBy: ".").first else {
            return nil
        }
        // The API sets "closed" only on closed sites.
        let isClosed = (site["closed"] as? Bool) ?? (site["closed"] != nil)
        return isClosed ? nil : languageCode
    }

    func getSiteInfo(with languageCode: String) async throws -> SiteInfo {
        let siteInfoURL = URL(string: "https://\(languageCode).wikipedia.org/w/api.php?action=query&format=json&prop=&list=&meta=siteinfo&siprop=namespaces%7Cgeneral%7Cnamespacealiases%7Cmagicwords&formatversion=2&origin=*")!
        let data = try await getData(from: siteInfoURL)
        return try JSONDecoder().decode(SiteInfo.self, from: data)
    }

    private func getData(from url: URL) async throws -> Data {
        var attempt = 1
        while true {
            var secondsBeforeNextAttempt = Double(attempt) * 2
            do {
                let (data, response) = try await session.data(from: url)
                guard let httpResponse = response as? HTTPURLResponse else {
                    throw WikipediaLanguageUtilityAPIError.unexpectedResponse(url, statusCode: nil)
                }
                guard httpResponse.statusCode != 200 else {
                    return data
                }
                // The API sends "Retry-After" in seconds when the tool is above the rate limit.
                if let retryAfter = httpResponse.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) {
                    secondsBeforeNextAttempt = min(retryAfter + 1, Self.maximumSecondsBetweenAttempts)
                }
                throw WikipediaLanguageUtilityAPIError.unexpectedResponse(url, statusCode: httpResponse.statusCode)
            } catch {
                guard attempt < Self.maximumAttempts else {
                    throw error
                }
                try await Task.sleep(nanoseconds: UInt64(secondsBeforeNextAttempt * 1_000_000_000))
                attempt += 1
            }
        }
    }
}

enum WikipediaLanguageUtilityAPIError: Error {
    case unexpectedSiteMatrix
    case unexpectedResponse(URL, statusCode: Int?)
}

struct SiteInfo: Codable, Sendable {
    struct Namespace: Codable, Sendable {
        let id: Int
        let name: String
        let canonical: String?
    }
    struct NamespaceAlias: Codable, Sendable {
        let id: Int
        let alias: String
    }
    struct General: Codable, Sendable {
        let mainpage: String
    }
    struct MagicWord: Codable, Sendable {
        let name: String
        let aliases: [String]
    }
    struct Query: Codable, Sendable {
        let general: General
        let namespaces: [String: Namespace]
        let namespacealiases: [NamespaceAlias]
        let magicwords: [MagicWord]
    }
    let query: Query
}
