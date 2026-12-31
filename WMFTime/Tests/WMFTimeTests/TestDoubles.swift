import Foundation
import os
@testable import WMFTime

/// Local readings that a test moves forward by hand.
final class TestLocalTime: Sendable {
    private let start = ContinuousClock.now
    private let offset = OSAllocatedUnfairLock(initialState: Duration.zero)

    var now: ContinuousClock.Instant {
        start.advanced(by: offset.withLock { $0 })
    }

    func advance(by duration: Duration) {
        offset.withLock { $0 += duration }
    }
}

struct TestError: Error, Equatable {}

/// Answers each fetch with the next result in the list.
actor TestServerTimeGateway: ServerTimeGateway {
    private var results: [Result<ServerTime, TestError>]
    private(set) var fetchCount = 0

    init(_ results: [Result<ServerTime, TestError>]) {
        self.results = results
    }

    func fetch() async throws -> ServerTime {
        fetchCount += 1
        return try results.removeFirst().get()
    }
}

/// Holds each fetch until the test releases it. A fetch that starts after the release is answered
/// at once, so that a test with a wrong count fails and does not wait forever.
actor HeldServerTimeGateway: ServerTimeGateway {
    private var waiting: [CheckedContinuation<ServerTime, Never>] = []
    private var released: ServerTime?
    private(set) var fetchCount = 0

    func fetch() async throws -> ServerTime {
        fetchCount += 1
        if let released {
            return released
        }
        return await withCheckedContinuation { waiting.append($0) }
    }

    func release(_ serverTime: ServerTime) {
        released = serverTime
        waiting.forEach { $0.resume(returning: serverTime) }
        waiting = []
    }
}

final class TestNetworkGateway: ServerTimeNetworkGateway {
    private let headers: [String: String]
    private let requests = OSAllocatedUnfairLock(initialState: [URLRequest]())

    init(headers: [String: String]) {
        self.headers = headers
    }

    var sentRequests: [URLRequest] {
        requests.withLock { $0 }
    }

    func fetchHeaders(request: URLRequest) async throws -> [String: String] {
        requests.withLock { $0.append(request) }
        return headers
    }
}

struct TestConfig: ServerTimeConfig {
    var url: URL? = URL(string: "https://example.org/time")

    func timeSourceURL() throws -> URL {
        guard let url else {
            throw TestError()
        }
        return url
    }
}

func date(_ string: String) -> Date {
    ISO8601DateFormatter().date(from: string)!
}
