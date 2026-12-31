import Foundation
import Testing
import WMFTime
@testable import WMFData

/// Records the request and answers with a JSON body and the given headers.
private final class RecordingURLSession: WMFURLSession {

    private struct Task: WMFURLSessionDataTask {
        func resume() {}
    }

    private let headerFields: [String: String]
    private let recordedRequest = WMFLockIsolated<URLRequest?>(nil)

    init(headerFields: [String: String] = [:]) {
        self.headerFields = headerFields
    }

    var request: URLRequest? {
        recordedRequest.value
    }

    func wmfDataTask(with request: URLRequest, completionHandler: @escaping @Sendable (Data?, URLResponse?, Error?) -> Void) -> WMFURLSessionDataTask {
        recordedRequest.value = request
        let response = HTTPURLResponse(url: URL(string: "https://example.org")!, statusCode: 200, httpVersion: nil, headerFields: headerFields)
        completionHandler(Data(#"{"commonv1": {}, "iosv1": {}}"#.utf8), response, nil)
        return Task()
    }

    func clearCachedData() {}
}

private struct DecodedBody: Decodable, Sendable {}

struct WMFServerTimeTests {

    private let url = URL(string: "https://example.org/time")!

    // MARK: - Cache policy of the basic service

    @Test
    func theBasicServiceSendsAGETWithTheCachePolicyOfTheRequest() async throws {
        let session = RecordingURLSession()
        let request = WMFBasicServiceRequest(url: url, method: .GET, acceptType: .json, cachePolicy: .reloadIgnoringLocalCacheData)

        _ = try await decodedGET(WMFBasicService(urlSession: session), request)

        #expect(session.request?.cachePolicy == .reloadIgnoringLocalCacheData)
    }

    @Test
    func theBasicServiceSendsAPOSTWithTheCachePolicyOfTheRequest() async throws {
        let session = RecordingURLSession()
        let request = WMFBasicServiceRequest(url: url, method: .POST, contentType: .json, acceptType: .json, cachePolicy: .reloadIgnoringLocalCacheData)

        let _: DecodedBody = try await withCheckedThrowingContinuation { continuation in
            WMFBasicService(urlSession: session).performDecodablePOST(request: request) { continuation.resume(with: $0) }
        }

        #expect(session.request?.cachePolicy == .reloadIgnoringLocalCacheData)
    }

    @Test
    func theBasicServiceKeepsTheDefaultPolicyWhenTheRequestHasNone() async throws {
        let session = RecordingURLSession()
        let request = WMFBasicServiceRequest(url: url, method: .GET, acceptType: .json)

        _ = try await decodedGET(WMFBasicService(urlSession: session), request)

        #expect(session.request?.cachePolicy == .useProtocolCachePolicy)
    }

    private func decodedGET(_ service: WMFBasicService, _ request: WMFBasicServiceRequest) async throws -> DecodedBody {
        try await withCheckedThrowingContinuation { continuation in
            service.performDecodableGET(request: request) { continuation.resume(with: $0) }
        }
    }

    // MARK: - Network gateway

    @Test
    func theGatewayKeepsTheURLAndTheCachePolicyAndReturnsTheHeaders() async throws {
        let session = RecordingURLSession(headerFields: ["Date": "Thu, 31 Dec 2026 12:22:07 GMT", "Age": "217"])
        let gateway = WMFServiceServerTimeNetworkGateway(basicService: { WMFBasicService(urlSession: session) })
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let headers = try await gateway.fetchHeaders(request: request)

        #expect(headers["date"] == "Thu, 31 Dec 2026 12:22:07 GMT")
        #expect(headers["age"] == "217")
        #expect(session.request?.url == url)
        #expect(session.request?.httpMethod == "GET")
        #expect(session.request?.cachePolicy == .reloadIgnoringLocalCacheData)
    }

    @Test
    func theGatewayThrowsWhenTheServiceIsNotTheBasicService() async {
        let gateway = WMFServiceServerTimeNetworkGateway(basicService: { nil })

        await #expect(throws: WMFDataControllerError.self) {
            try await gateway.fetchHeaders(request: URLRequest(url: url))
        }
    }

    // MARK: - Config

    private let english = WMFLanguage(languageCode: "en", languageVariantCode: nil)

    @Test
    func theTimeSourceIsTheFeatureConfigOfThePrimaryAppLanguage() throws {
        let config = WMFTimeConfig(primaryAppLanguage: { [english] in english }, serviceEnvironment: { .production })

        #expect(try config.timeSourceURL() == URL(string: "https://en.wikipedia.org/api/rest_v1/feed/configuration"))
    }

    @Test
    func theTimeSourceFollowsTheStagingEnvironment() throws {
        let config = WMFTimeConfig(primaryAppLanguage: { [english] in english }, serviceEnvironment: { .staging })

        #expect(try config.timeSourceURL().host == "test.wikipedia.org")
    }

    @Test
    func thereIsNoTimeSourceBeforeTheAppHasALanguage() {
        let config = WMFTimeConfig(primaryAppLanguage: { nil }, serviceEnvironment: { .production })

        #expect(throws: WMFDataControllerError.self) {
            try config.timeSourceURL()
        }
    }

    // MARK: - The parts together

    @Test
    func theClockSynchronizesThroughTheBasicService() async throws {
        let session = RecordingURLSession(headerFields: ["Date": "Thu, 31 Dec 2026 12:22:07 GMT", "Age": "217"])
        let gateway = WMFServiceServerTimeNetworkGateway(basicService: { WMFBasicService(urlSession: session) })
        let config = WMFTimeConfig(primaryAppLanguage: { [english] in english }, serviceEnvironment: { .production })
        let clock = SyncedServerClock(gateway: ServerTimeAdapter(networkGateway: gateway, config: config))
        #expect(clock.now == nil)

        let synchronized = try await clock.synchronize()

        let sentDate = try #require(ISO8601DateFormatter().date(from: "2026-12-31T12:25:44Z"))
        #expect(synchronized == sentDate)
        #expect(session.request?.url == URL(string: "https://en.wikipedia.org/api/rest_v1/feed/configuration"))
        #expect(session.request?.cachePolicy == .reloadIgnoringLocalCacheData)
        let now = try #require(clock.now)
        #expect(now >= sentDate)
    }
}
