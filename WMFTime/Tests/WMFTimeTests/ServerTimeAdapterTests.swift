import Foundation
import Testing
@testable import WMFTime

struct ServerTimeAdapterTests {

    @Test
    func theRequestUsesTheConfigURLAndIgnoresTheLocalCache() async throws {
        let network = TestNetworkGateway(headers: ["date": "Thu, 31 Dec 2026 12:22:07 GMT"])
        let adapter = ServerTimeAdapter(networkGateway: network, config: TestConfig())

        _ = try await adapter.fetch()

        let request = try #require(network.sentRequests.first)
        #expect(network.sentRequests.count == 1)
        #expect(request.url == URL(string: "https://example.org/time"))
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
    }

    @Test
    func aConfigErrorStopsTheFetchBeforeTheNetwork() async {
        let network = TestNetworkGateway(headers: [:])
        let adapter = ServerTimeAdapter(networkGateway: network, config: TestConfig(url: nil))

        await #expect(throws: TestError.self) {
            try await adapter.fetch()
        }
        #expect(network.sentRequests.isEmpty)
    }

    @Test
    func dateAndAgeAreRead() throws {
        let serverTime = try ServerTimeAdapter.serverTime(from: ["date": "Thu, 31 Dec 2026 12:22:07 GMT", "age": "217"])

        #expect(serverTime == ServerTime(creationDate: date("2026-12-31T12:22:07Z"), timeElapsed: .seconds(217)))
    }

    @Test
    func headerNamesAreNotCaseSensitive() throws {
        let serverTime = try ServerTimeAdapter.serverTime(from: ["Date": "Thu, 31 Dec 2026 12:22:07 GMT", "AGE": "5"])

        #expect(serverTime == ServerTime(creationDate: date("2026-12-31T12:22:07Z"), timeElapsed: .seconds(5)))
    }

    @Test(arguments: [nil, "soon", "-3"])
    func anAgeThatIsMissingOrNotUsableIsZero(age: String?) throws {
        var headers = ["date": "Thu, 31 Dec 2026 12:22:07 GMT"]
        headers["age"] = age

        let serverTime = try ServerTimeAdapter.serverTime(from: headers)

        #expect(serverTime.timeElapsed == .zero)
    }

    @Test(arguments: ["Thursday, 31-Dec-26 12:22:07 GMT", "Thu Dec 31 12:22:07 2026"])
    func theObsoleteDateFormatsAreRead(value: String) throws {
        let serverTime = try ServerTimeAdapter.serverTime(from: ["date": value])

        #expect(serverTime.creationDate == date("2026-12-31T12:22:07Z"))
    }

    @Test
    func aMissingDateThrows() {
        #expect(throws: ServerTimeError.missingDateHeader) {
            try ServerTimeAdapter.serverTime(from: ["age": "5"])
        }
    }

    @Test
    func aDateThatCannotBeReadThrows() {
        #expect(throws: ServerTimeError.unreadableDateHeader("yesterday")) {
            try ServerTimeAdapter.serverTime(from: ["date": "yesterday"])
        }
    }
}
