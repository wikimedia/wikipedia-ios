import XCTest

@testable import WMFData
@testable import WMFDataMocks

/// Tests for the page search and nearby search of `WMFArticleSearchDataController`.
final class WMFArticleSearchDataControllerPageSearchTests: XCTestCase {

    private let enProject = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))

    private func controller(fixture: String) -> WMFArticleSearchDataController {
        WMFArticleSearchDataController(basicService: WMFMockBasicService(jsonResourceName: fixture))
    }

    // MARK: - Page search

    func testSearchPagesDecodesResultsInIndexOrder() async throws {
        let response = try await controller(fixture: "article-search-prefix-get").searchPages(term: "Barack", project: enProject, limit: 6, fullText: false)

        XCTAssertEqual(response.results.count, 6)
        XCTAssertEqual(response.results.map(\.index), [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(response.results.first?.title, "Barack Obama")
    }

    func testSearchPagesDecodesFields() async throws {
        let response = try await controller(fixture: "article-search-prefix-get").searchPages(term: "Barack", project: enProject, limit: 6, fullText: false)
        let first = response.results[0]

        XCTAssertEqual(first.pageID, 534366)
        XCTAssertEqual(first.namespace, 0)
        XCTAssertTrue(first.isMainNamespace)
        XCTAssertEqual(first.description, "President of the United States from 2009 to 2017")
        XCTAssertEqual(first.revisionID, 1372672213)
        XCTAssertEqual(first.displayTitle, "<span class=\"mw-page-title-main\">Barack Obama</span>", "The display title comes from pageprops")
        XCTAssertEqual(first.thumbnail?.width, 320)
        XCTAssertEqual(first.thumbnailURL?.host, "upload.wikimedia.org")
        XCTAssertNil(first.coordinate)
        XCTAssertNil(first.extract)
    }

    func testSearchPagesDecodesCoordinateWithKilometerDimension() async throws {
        let response = try await controller(fixture: "article-search-prefix-get").searchPages(term: "Barack", project: enProject, limit: 6, fullText: false)
        let coordinate = response.results.first { $0.title == "Barack Obama Sr." }?.coordinate

        XCTAssertEqual(coordinate?.latitude, 41.878)
        XCTAssertEqual(coordinate?.longitude, -87.6298)
        XCTAssertEqual(coordinate?.type, "landmark")
        XCTAssertEqual(coordinate?.dimension, 2000)
        XCTAssertNil(coordinate?.distance)
    }

    func testSearchPagesDecodesRedirects() async throws {
        let response = try await controller(fixture: "article-search-prefix-get").searchPages(term: "Barack", project: enProject, limit: 6, fullText: false)

        XCTAssertEqual(response.redirects, [WMFArticleSearchRedirect(from: "Barack Hussein Obama", to: "Barack Obama")])
    }

    func testSearchPagesWithoutResultsReturnsNothing() async throws {
        let response = try await controller(fixture: "article-search-empty-get").searchPages(term: "asad", project: enProject, limit: 6, fullText: false)

        XCTAssertTrue(response.results.isEmpty)
        XCTAssertTrue(response.redirects.isEmpty)
        XCTAssertNil(response.searchID)
    }

    func testSearchPagesAcceptsCommons() async throws {
        let response = try await controller(fixture: "article-search-prefix-get").searchPages(term: "Barack", project: .commons, namespace: 6, limit: 6, fullText: true)
        XCTAssertEqual(response.results.count, 6)
    }

    /// The API reports an error in the body of a 200 response. The search must fail, not return an empty result.
    func testSearchPagesWithAPIErrorBodyThrows() async {
        do {
            _ = try await controller(fixture: "article-search-error-get").searchPages(term: "Barack", project: enProject, limit: 6, fullText: false)
            XCTFail("Expected an error")
        } catch {
            guard case WMFDataControllerError.mediaWikiResponseError(let mediaWikiError) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(mediaWikiError.code, "cirrussearch-backend-error")
        }
    }

    func testSearchNearbyWithAPIErrorBodyThrows() async {
        do {
            _ = try await controller(fixture: "article-search-error-get").searchNearby(project: enProject, latitude: 48.8566, longitude: 2.3522, radius: 1000, limit: 5)
            XCTFail("Expected an error")
        } catch {
            guard case WMFDataControllerError.mediaWikiResponseError = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    /// Without `errorformat=html` the API reports errors in a shape that the response model does not decode.
    func testSearchPagesAsksForHTMLErrorFormat() async throws {
        let service = CapturingSearchService()
        let controller = WMFArticleSearchDataController(basicService: service)

        _ = try await controller.searchPages(term: "Barack", project: enProject, limit: 6, fullText: false)

        let parameters = try XCTUnwrap(service.capturedParameters.first)
        XCTAssertEqual(parameters["errorformat"] as? String, "html")
        XCTAssertEqual(parameters["errorsuselocal"] as? String, "1")
    }

    func testSearchPagesRejectsWikidata() async {
        do {
            _ = try await controller(fixture: "article-search-prefix-get").searchPages(term: "Barack", project: .wikidata, limit: 6, fullText: false)
            XCTFail("Expected an error")
        } catch {
            guard case WMFDataControllerError.unsupportedProject = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }
    }

    // MARK: - Snippets

    func testFullTextSearchAsksForSnippetAndSectionTitleInsteadOfExtracts() async throws {
        let service = CapturingSearchService()
        let controller = WMFArticleSearchDataController(basicService: service)

        _ = try await controller.searchPages(term: "cat", project: enProject, limit: 6, fullText: true, includesSnippets: true)

        let parameters = try XCTUnwrap(service.capturedParameters.first)
        XCTAssertEqual(parameters["gsrprop"] as? String, "redirecttitle|snippet|sectiontitle")
        XCTAssertNil(parameters["exintro"])
        XCTAssertNil(parameters["exchars"])
        XCTAssertFalse((parameters["prop"] as? String ?? "").contains("extracts"))
    }

    func testFullTextSearchWithoutSnippetsAsksOnlyForRedirects() async throws {
        let service = CapturingSearchService()
        let controller = WMFArticleSearchDataController(basicService: service)

        _ = try await controller.searchPages(term: "cat", project: enProject, limit: 6, fullText: true)

        XCTAssertEqual(try XCTUnwrap(service.capturedParameters.first)["gsrprop"] as? String, "redirecttitle")
    }

    func testPrefixSearchNeverAsksForSnippets() async throws {
        let service = CapturingSearchService()
        let controller = WMFArticleSearchDataController(basicService: service)

        _ = try await controller.searchPages(term: "cat", project: enProject, limit: 6, fullText: false, includesSnippets: true)

        let parameters = try XCTUnwrap(service.capturedParameters.first)
        XCTAssertNil(parameters["gsrprop"])
        XCTAssertEqual(parameters["generator"] as? String, "prefixsearch")
    }

    func testSearchPagesDecodesSnippetAndSectionTitle() async throws {
        let json = """
        {"query":{"pages":[
            {"pageid":1,"ns":0,"title":"Cat","index":1,"snippet":"The cat is a mammal","sectiontitle":"Behavior"},
            {"pageid":2,"ns":0,"title":"Dog","index":2,"snippet":"","sectiontitle":""},
            {"pageid":3,"ns":0,"title":"Fox","index":3}
        ]}}
        """
        let controller = WMFArticleSearchDataController(basicService: CapturingSearchService(json: json))

        let results = try await controller.searchPages(term: "cat", project: enProject, limit: 6, fullText: true, includesSnippets: true).results

        XCTAssertEqual(results[0].snippet, "The cat is a mammal")
        XCTAssertEqual(results[0].sectionTitle, "Behavior")
        XCTAssertEqual(results[1].snippet, "")
        XCTAssertNil(results[2].snippet)
        XCTAssertNil(results[2].sectionTitle)
    }

    // MARK: - Nearby search

    func testSearchNearbySortsByDistance() async throws {
        let results = try await controller(fixture: "article-search-nearby-get").searchNearby(project: enProject, latitude: 48.8566, longitude: 2.3522, radius: 1000, limit: 5)

        XCTAssertEqual(results.count, 5)
        XCTAssertEqual(results.map { $0.coordinate?.distance }, [0, 2.2, 7.6, 7.6, 11.1])
        XCTAssertEqual(results.last?.title, "Paris")
    }

    func testSearchNearbyDecodesExtractAndDimension() async throws {
        let results = try await controller(fixture: "article-search-nearby-get").searchNearby(project: enProject, latitude: 48.8566, longitude: 2.3522, radius: 1000, limit: 5)
        let paris = results.first { $0.title == "Paris" }

        XCTAssertEqual(paris?.coordinate?.dimension, 10000)
        XCTAssertEqual(paris?.coordinate?.type, "city")
        XCTAssertEqual(paris?.extract?.hasPrefix("Paris is the capital"), true)
        XCTAssertEqual(paris?.extract?.hasSuffix("..."), false, "The API ellipsis is removed")
    }

    // MARK: - The distance parameter

    /// The full text branch must ask for the distance. Without the parameter the API gives no
    /// distance, thus every result reports zero metres and the sort order is wrong.
    func testNearbyFullTextSearchAsksForTheDistance() async throws {
        let service = CapturingSearchService()
        let controller = WMFArticleSearchDataController(basicService: service)

        _ = try await controller.searchNearby(project: enProject, latitude: 48.8566, longitude: 2.3522, radius: 1000, term: "cafe", limit: 5)

        let parameters = try XCTUnwrap(service.capturedParameters.first)
        XCTAssertEqual(parameters["generator"] as? String, "search", "A search term uses the full text branch")
        XCTAssertEqual(parameters["codistancefrompoint"] as? String, "48.856600|2.352200")
    }

    func testNearbyGeoSearchAsksForTheDistance() async throws {
        let service = CapturingSearchService()
        let controller = WMFArticleSearchDataController(basicService: service)

        _ = try await controller.searchNearby(project: enProject, latitude: 48.8566, longitude: 2.3522, radius: 1000, limit: 5)

        let parameters = try XCTUnwrap(service.capturedParameters.first)
        XCTAssertEqual(parameters["generator"] as? String, "geosearch")
        XCTAssertEqual(parameters["codistancefrompoint"] as? String, "48.856600|2.352200")
    }

    // MARK: - Helpers

    func testDimensionParsing() {
        XCTAssertEqual(WMFArticleSearchCoordinate.meters(fromDimension: "1000"), 1000)
        XCTAssertEqual(WMFArticleSearchCoordinate.meters(fromDimension: "2km"), 2000)
        XCTAssertEqual(WMFArticleSearchCoordinate.meters(fromDimension: "500m"), 500)
        XCTAssertNil(WMFArticleSearchCoordinate.meters(fromDimension: "0"))
        XCTAssertNil(WMFArticleSearchCoordinate.meters(fromDimension: "abc"))
    }

    func testExtractCleaning() {
        XCTAssertEqual(WMFArticleSearchResult.cleanExtract("A cat..."), "A cat")
        XCTAssertEqual(WMFArticleSearchResult.cleanExtract("A cat."), "A cat.")
        XCTAssertNil(WMFArticleSearchResult.cleanExtract("..."))
        XCTAssertNil(WMFArticleSearchResult.cleanExtract(nil))
    }
}

/// Records the parameters of each request and answers with one fixture.
private final class CapturingSearchService: WMFService, @unchecked Sendable {
    private let data: Data
    private(set) var capturedParameters: [[String: Any]] = []

    /// The tests assert the request parameters, thus an empty result is enough.
    init(json: String = "{\"query\":{\"pages\":[]}}") {
        data = Data(json.utf8)
    }

    func perform<R: WMFServiceRequest>(request: R, completion: @escaping (Result<Data, Error>) -> Void) {
        capturedParameters.append(request.parameters ?? [:])
        completion(.success(data))
    }

    func perform<R: WMFServiceRequest>(request: R, completion: @escaping (Result<[String: Any]?, Error>) -> Void) {
        capturedParameters.append(request.parameters ?? [:])
        completion(.success(try? JSONSerialization.jsonObject(with: data) as? [String: Any]))
    }

    func performDecodableGET<R: WMFServiceRequest, T: Decodable>(request: R, completion: @escaping (Result<T, Error>) -> Void) {
        capturedParameters.append(request.parameters ?? [:])
        do {
            completion(.success(try JSONDecoder().decode(T.self, from: data)))
        } catch {
            completion(.failure(error))
        }
    }

    func performDecodablePOST<R: WMFServiceRequest, T: Decodable>(request: R, completion: @escaping (Result<T, Error>) -> Void) {
        performDecodableGET(request: request, completion: completion)
    }

    func clearCachedData() {
    }
}
