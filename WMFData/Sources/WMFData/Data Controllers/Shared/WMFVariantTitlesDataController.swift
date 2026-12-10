import Foundation

/// Looks up how page titles are written in a language variant, such as Traditional Chinese for
/// zh-Hant-TW. Titles from local sources (reading history, saved articles, page interests) are
/// canonical titles, which on a wiki with variants can be in another script than the reader's.
public actor WMFVariantTitlesDataController {

    public static let shared = WMFVariantTitlesDataController()

    /// The largest number of titles that one API request takes.
    static let maximumTitlesPerRequest = 50

    private let service: WMFService?

    public init(basicService: WMFService? = WMFDataEnvironment.current.basicService) {
        self.service = basicService
    }

    // MARK: - Response Models

    private struct Response: Codable, Sendable {
        let query: Query?

        struct Query: Codable, Sendable {
            let normalized: [Normalization]?
            let pages: [Page]?
        }

        struct Normalization: Codable, Sendable {
            let from: String
            let to: String
        }

        struct Page: Codable, Sendable {
            let title: String
            let missing: Bool?
            let varianttitles: [String: String]?
        }
    }

    // MARK: - Public API

    /// The variant title of each of the given titles that has one.
    ///
    /// - Returns: The variant titles, keyed by the given title in display form (spaces, not
    ///   underscores). Empty when the project has no language variant: then the canonical title is
    ///   already the one to show.
    public func fetchVariantTitles(titles: [String], project: WMFProject) async throws -> [String: String] {
        guard let languageVariantCode = project.languageVariantCode else { return [:] }

        var uniqueTitles: [String] = []
        var seen: Set<String> = []
        for title in titles.map(\.normalizedForDisplay) where !title.isEmpty && seen.insert(title).inserted {
            uniqueTitles.append(title)
        }
        guard !uniqueTitles.isEmpty else { return [:] }

        var variantTitles: [String: String] = [:]
        var start = 0
        while start < uniqueTitles.count {
            let end = min(start + Self.maximumTitlesPerRequest, uniqueTitles.count)
            let batch = Array(uniqueTitles[start..<end])
            let fetched = try await fetchVariantTitles(batch: batch, project: project, languageVariantCode: languageVariantCode)
            variantTitles.merge(fetched) { current, _ in current }
            start = end
        }
        return variantTitles
    }

    // MARK: - Private

    private func fetchVariantTitles(batch: [String], project: WMFProject, languageVariantCode: String) async throws -> [String: String] {
        guard let service else {
            throw WMFDataControllerError.basicServiceUnavailable
        }

        guard let url = URL.mediaWikiAPIURL(project: project) else {
            throw WMFDataControllerError.failureCreatingRequestURL
        }

        // No `converttitles`: the API must look up the canonical titles as they are.
        let parameters: [String: Any] = [
            "action": "query",
            "format": "json",
            "formatversion": "2",
            "titles": batch.joined(separator: "|"),
            "prop": "info",
            "inprop": "varianttitles",
            "origin": "*"
        ]

        let request = WMFBasicServiceRequest(url: url, method: .GET, languageVariantCode: project.languageVariantCode, parameters: parameters, acceptType: .json)

        try Task.checkCancellation()
        let cancellation = WMFRequestCancellation()
        let response: Response = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let task = service.performCancellableDecodableGET(request: request) { (result: Result<Response, Error>) in
                    continuation.resume(with: result)
                }
                cancellation.setTask(task)
            }
        } onCancel: {
            cancellation.cancel()
        }

        // The API answers with its own normalized form of a title, so map it back to the title asked for.
        var requestedTitleByResponseTitle: [String: String] = [:]
        for title in batch {
            requestedTitleByResponseTitle[title] = title
        }
        for normalization in response.query?.normalized ?? [] {
            let requested = normalization.from.normalizedForDisplay
            requestedTitleByResponseTitle[normalization.to] = requestedTitleByResponseTitle[requested] ?? requested
        }

        var variantTitles: [String: String] = [:]
        for page in response.query?.pages ?? [] where page.missing != true {
            guard let requested = requestedTitleByResponseTitle[page.title],
                  let variantTitle = WMFAcceptLanguageUtils.variantTitle(in: page.varianttitles, languageVariantCode: languageVariantCode) else {
                continue
            }
            variantTitles[requested] = variantTitle
        }
        return variantTitles
    }
}
