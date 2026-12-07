import Foundation

/// Command line tool for updating prebuilt language lists and lookup tables used in the app
struct WikipediaLanguageCommandLineUtility {

    enum UpdateError: Error {
        case missingSiteInfo([String])
        /// A key of the redirect map is now the subdomain of a Wikipedia. The map is out of date.
        case redirectIsASite(String)
        /// A value of the redirect map is not the subdomain of a Wikipedia. The map is out of date.
        case missingRedirectTarget(String)
    }

    private static let nanosecondsBetweenRequests: UInt64 = 350_000_000

    private static let recognizedMagicWordNames: Set<String> = [
        "img_thumbnail", "img_framed", "img_frameless", "img_right", "img_left", "img_center", "img_none", "img_alt", "img_baseline",
        "img_border", "img_bottom", "img_middle", "img_sub", "img_super", "img_text_bottom", "img_text_top", "img_top", "img_upright"
    ]

    private let codeDirectoryURL: URL
    private let api = WikipediaLanguageCommandLineUtilityAPI()

    /// - Parameter path: the path to the wikipedia-ios project folder
    init(path: String) {
        codeDirectoryURL = URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent("Wikipedia/Code", isDirectory: true)
    }

    private var languagesFileURL: URL {
        codeDirectoryURL.appendingPathComponent("wikipedia-languages.json")
    }

    private var namespacesDirectoryURL: URL {
        codeDirectoryURL.appendingPathComponent("wikipedia-namespaces", isDirectory: true)
    }

    private var magicWordsDirectoryURL: URL {
        codeDirectoryURL.appendingPathComponent("wikipedia-magicwords", isDirectory: true)
    }

    /// Generates all the necessary files. It writes no file if the data of a language is missing.
    func run() async throws {
        let sites = try await api.getSites().sorted { $0.languageCode < $1.languageCode }
        var siteInfoLookups = try await getSiteInfoLookups(for: sites)
        let openSites = sites.filter { $0.isClosed != true }
        let closedSites = sites.filter { $0.isClosed == true }
        let languageCodes = Set(openSites.map(\.languageCode))
        let previousLanguageCodes = readPreviousLanguageCodes()

        // A subdomain that redirects to a Wikipedia in the list gets a copy of the files of that Wikipedia.
        for (redirectedLanguageCode, currentLanguageCode) in WikipediaLanguageCommandLineUtilityAPI.currentLanguageCodesByRedirectedLanguageCode {
            guard siteInfoLookups[redirectedLanguageCode] == nil else {
                throw UpdateError.redirectIsASite(redirectedLanguageCode)
            }
            guard let siteInfoLookup = siteInfoLookups[currentLanguageCode] else {
                throw UpdateError.missingRedirectTarget(currentLanguageCode)
            }
            siteInfoLookups[redirectedLanguageCode] = siteInfoLookup
        }

        try write(sites, to: languagesFileURL)
        for (languageCode, siteInfoLookup) in siteInfoLookups {
            try write(siteInfoLookup.namespaceInfo, to: namespacesDirectoryURL.appendingPathComponent("\(languageCode).json"))
            try write(siteInfoLookup.magicWordInfo, to: magicWordsDirectoryURL.appendingPathComponent("\(languageCode).json"))
        }
        let dataFileLanguageCodes = Set(siteInfoLookups.keys)
        try removeFiles(in: namespacesDirectoryURL, keeping: dataFileLanguageCodes)
        try removeFiles(in: magicWordsDirectoryURL, keeping: dataFileLanguageCodes)

        print("Languages: \(openSites.count)")
        print("Closed: \(closedSites.map(\.languageCode).joined(separator: ", "))")
        print("Added: \(languageCodes.subtracting(previousLanguageCodes).sorted().joined(separator: ", "))")
        print("Removed: \(previousLanguageCodes.subtracting(languageCodes).sorted().joined(separator: ", "))")
    }

    private func getSiteInfoLookups(for sites: [Wikipedia]) async throws -> [String: WikipediaSiteInfoLookup] {
        var siteInfoLookups: [String: WikipediaSiteInfoLookup] = [:]
        var failedLanguageCodes: [String] = []

        // The requests are sequential and have an interval between them, so that the tool stays below the API rate limit.
        for site in sites {
            do {
                let siteInfo = try await api.getSiteInfo(with: site.languageCode)
                siteInfoLookups[site.languageCode] = Self.siteInfoLookup(from: siteInfo)
            } catch {
                print("Error fetching site info for \(site.languageCode): \(error)")
                failedLanguageCodes.append(site.languageCode)
            }
            try await Task.sleep(nanoseconds: Self.nanosecondsBetweenRequests)
        }

        guard failedLanguageCodes.isEmpty else {
            throw UpdateError.missingSiteInfo(failedLanguageCodes)
        }
        return siteInfoLookups
    }

    static func siteInfoLookup(from siteInfo: SiteInfo) -> WikipediaSiteInfoLookup {
        let query = siteInfo.query
        var namespaces = [String: PageNamespace](minimumCapacity: query.namespaces.count + query.namespacealiases.count)
        // The order is fixed, so that two names with the same uppercase form always give the same result.
        for namespace in query.namespaces.values.sorted(by: { $0.id < $1.id }) {
            namespaces[namespace.name.uppercased()] = PageNamespace(rawValue: namespace.id)
            guard let canonical = namespace.canonical else {
                continue
            }
            namespaces[canonical.uppercased()] = PageNamespace(rawValue: namespace.id)
        }
        for namespaceAlias in query.namespacealiases {
            namespaces[namespaceAlias.alias.uppercased()] = PageNamespace(rawValue: namespaceAlias.id)
        }

        var magicWords = query.magicwords
            .filter { recognizedMagicWordNames.contains($0.name) }
            .map { MagicWord(name: $0.name, aliases: $0.aliases) }
        var fileNamespaceMagicWords = query.namespacealiases.filter { $0.id == PageNamespace.file.rawValue }.map(\.alias)
        if let fileNamespaceMagicWord = query.namespaces[String(PageNamespace.file.rawValue)]?.name {
            fileNamespaceMagicWords.insert(fileNamespaceMagicWord, at: 0)
        }
        magicWords.append(MagicWord(name: "file_namespace", aliases: fileNamespaceMagicWords))

        let namespaceInfo = WikipediaSiteInfoLookup.NamespaceInfo(namespace: namespaces, mainpage: query.general.mainpage.uppercased())
        return WikipediaSiteInfoLookup(namespaceInfo: namespaceInfo, magicWordInfo: magicWords)
    }

    /// The codes of the open Wikipedias in the file before this run. A language that changes from open to closed is in "Removed".
    private func readPreviousLanguageCodes() -> Set<String> {
        guard let data = try? Data(contentsOf: languagesFileURL),
              let wikipedias = try? JSONDecoder().decode([Wikipedia].self, from: data) else {
            return []
        }
        return Set(wikipedias.filter { $0.isClosed != true }.map(\.languageCode))
    }

    private func write<T: Encodable>(_ value: T, to fileURL: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: fileURL, options: .atomic)
    }

    private func removeFiles(in directoryURL: URL, keeping languageCodes: Set<String>) throws {
        let fileURLs = try FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil)
        for fileURL in fileURLs where fileURL.pathExtension == "json" && !languageCodes.contains(fileURL.deletingPathExtension().lastPathComponent) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }
}
