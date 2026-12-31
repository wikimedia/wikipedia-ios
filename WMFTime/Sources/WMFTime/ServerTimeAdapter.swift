import Foundation

/// Gets the server's time from the `Date` and `Age` headers of a response.
public struct ServerTimeAdapter: ServerTimeGateway {

    private let networkGateway: any ServerTimeNetworkGateway
    private let config: any ServerTimeConfig

    public init(networkGateway: any ServerTimeNetworkGateway, config: any ServerTimeConfig) {
        self.networkGateway = networkGateway
        self.config = config
    }

    public func fetch() async throws -> ServerTime {
        var request = URLRequest(url: try config.timeSourceURL())
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let headers = try await networkGateway.fetchHeaders(request: request)
        return try Self.serverTime(from: headers)
    }

    /// Header names are not case sensitive, and HTTP/2 sends them in lower case.
    static func serverTime(from headers: [String: String]) throws -> ServerTime {
        var values: [String: String] = [:]
        for (name, value) in headers {
            values[name.lowercased()] = value
        }

        guard let dateValue = values["date"] else {
            throw ServerTimeError.missingDateHeader
        }
        guard let creationDate = date(fromHeaderValue: dateValue) else {
            throw ServerTimeError.unreadableDateHeader(dateValue)
        }

        // No `Age` header means that the response did not come from a cache.
        let age = values["age"].flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? 0
        return ServerTime(creationDate: creationDate, timeElapsed: .seconds(max(0, age)))
    }

    /// The first format is the one that servers must send. HTTP also asks receivers to accept the two
    /// obsolete formats.
    private static let headerDateFormats = [
        "EEE, dd MMM yyyy HH:mm:ss 'GMT'",
        "EEEE, dd-MMM-yy HH:mm:ss 'GMT'",
        "EEE MMM d HH:mm:ss yyyy"
    ]

    private static func date(fromHeaderValue value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        for format in headerDateFormats {
            formatter.dateFormat = format
            if let date = formatter.date(from: value.trimmingCharacters(in: .whitespaces)) {
                return date
            }
        }
        return nil
    }
}
