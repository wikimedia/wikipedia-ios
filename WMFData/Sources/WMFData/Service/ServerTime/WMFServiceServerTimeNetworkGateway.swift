import Foundation
import WMFTime

/// Sends the server time request of WMFTime through the basic service.
public struct WMFServiceServerTimeNetworkGateway: ServerTimeNetworkGateway {

    /// Any JSON body decodes to this type. Only the headers of the response are used.
    private struct IgnoredBody: Decodable, Sendable {}

    private let basicService: @Sendable () -> WMFBasicService?

    /// The gateway needs `WMFBasicService` itself, because that service applies the cache policy of
    /// the request. A different `WMFService` reads the URL only and ignores the policy.
    ///
    /// The default reads the service of the environment at each fetch. Thus a run with network
    /// fixtures, which replaces that service, keeps the request in the fixtures.
    public init(basicService: @escaping @Sendable () -> WMFBasicService? = { WMFDataEnvironment.current.basicService as? WMFBasicService }) {
        self.basicService = basicService
    }

    public func fetchHeaders(request: URLRequest) async throws -> [String: String] {
        guard let basicService = basicService() else {
            throw WMFDataControllerError.basicServiceUnavailable
        }

        let serviceRequest = WMFBasicServiceRequest(url: request.url, method: .GET, acceptType: .json, cachePolicy: request.cachePolicy)
        return try await withCheckedThrowingContinuation { continuation in
            basicService.performDecodableGETWithResponse(request: serviceRequest) { (result: Result<WMFServiceResponse<IgnoredBody>, Error>) in
                continuation.resume(with: result.map(\.headers))
            }
        }
    }
}
