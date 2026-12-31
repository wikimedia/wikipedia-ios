import Foundation

/// Where the clock gets the server's time.
public protocol ServerTimeGateway: Sendable {
    func fetch() async throws -> ServerTime
}

/// The network of the app that uses this package.
public protocol ServerTimeNetworkGateway: Sendable {

    /// Sends the request and returns the header fields of the response.
    ///
    /// The implementation must send the request with its cache policy. A response from the cache on
    /// the device has an old `Date` header, which makes the clock late.
    func fetchHeaders(request: URLRequest) async throws -> [String: String]
}

/// Settings that the app supplies.
public protocol ServerTimeConfig: Sendable {

    /// The URL to ask for the server's time. Any URL on a server that the app trusts is correct,
    /// because only the response headers are read.
    func timeSourceURL() throws -> URL
}
