import Foundation
import Testing
@testable import WMFTime

struct SyncedServerClockTests {

    private let localTime = TestLocalTime()
    private let serverDate = date("2026-12-31T12:00:00Z")

    private func makeClock(_ gateway: any ServerTimeGateway) -> SyncedServerClock {
        SyncedServerClock(gateway: gateway, localNow: { [localTime] in localTime.now })
    }

    @Test
    func nowIsNilBeforeTheClockSynchronizes() {
        let clock = makeClock(TestServerTimeGateway([]))

        #expect(clock.now == nil)
    }

    @Test
    func synchronizeAddsTheTimeInCachesToTheCreationDate() async throws {
        let gateway = TestServerTimeGateway([.success(ServerTime(creationDate: serverDate, timeElapsed: .seconds(217)))])
        let clock = makeClock(gateway)

        let synchronized = try await clock.synchronize()

        #expect(synchronized == serverDate.addingTimeInterval(217))
        #expect(clock.now == serverDate.addingTimeInterval(217))
    }

    @Test
    func nowMovesForwardWithLocalTime() async throws {
        let clock = makeClock(TestServerTimeGateway([.success(ServerTime(creationDate: serverDate))]))
        try await clock.synchronize()

        localTime.advance(by: .seconds(3600))

        #expect(clock.now == serverDate.addingTimeInterval(3600))
    }

    @Test
    func synchronizedNowFetchesOnlyWhenTheClockHasNoTime() async throws {
        let gateway = TestServerTimeGateway([.success(ServerTime(creationDate: serverDate))])
        let clock = makeClock(gateway)

        let first = try await clock.synchronizedNow()
        localTime.advance(by: .seconds(60))
        let second = try await clock.synchronizedNow()

        #expect(first == serverDate)
        #expect(second == serverDate.addingTimeInterval(60))
        #expect(await gateway.fetchCount == 1)
    }

    @Test
    func aFailedFetchThrowsAndTheNextOneCanSucceed() async throws {
        let gateway = TestServerTimeGateway([.failure(TestError()), .success(ServerTime(creationDate: serverDate))])
        let clock = makeClock(gateway)

        await #expect(throws: TestError.self) {
            try await clock.synchronize()
        }
        #expect(clock.now == nil)

        try await clock.synchronize()
        #expect(clock.now == serverDate)
    }

    @Test
    func callersThatArriveDuringAFetchShareIt() async throws {
        let gateway = HeldServerTimeGateway()
        let clock = makeClock(gateway)

        let first = Task { try await clock.synchronize() }
        try await waitUntil { await gateway.fetchCount == 1 }
        let second = Task { try await clock.synchronize() }
        // The second caller cannot be observed from outside. Give it time to reach the clock.
        try await Task.sleep(for: .milliseconds(100))
        await gateway.release(ServerTime(creationDate: serverDate))

        #expect(try await first.value == serverDate)
        #expect(try await second.value == serverDate)
        #expect(await gateway.fetchCount == 1)
    }

    @Test
    func anEarlierServerTimeDoesNotMoveTheClockBack() async throws {
        let gateway = TestServerTimeGateway([
            .success(ServerTime(creationDate: serverDate)),
            .success(ServerTime(creationDate: serverDate.addingTimeInterval(5)))
        ])
        let clock = makeClock(gateway)
        try await clock.synchronize()
        localTime.advance(by: .seconds(10))

        let synchronized = try await clock.synchronize()

        #expect(synchronized == serverDate.addingTimeInterval(10))
        #expect(clock.now == serverDate.addingTimeInterval(10))
    }

    @Test
    func aLaterServerTimeMovesTheClockForward() async throws {
        let gateway = TestServerTimeGateway([
            .success(ServerTime(creationDate: serverDate)),
            .success(ServerTime(creationDate: serverDate.addingTimeInterval(60)))
        ])
        let clock = makeClock(gateway)
        try await clock.synchronize()
        localTime.advance(by: .seconds(10))

        let synchronized = try await clock.synchronize()

        #expect(synchronized == serverDate.addingTimeInterval(60))
        #expect(clock.now == serverDate.addingTimeInterval(60))
    }

    private func waitUntil(_ condition: @Sendable () async -> Bool) async throws {
        for _ in 0..<200 {
            if await condition() {
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("The condition did not become true in 2 seconds.")
    }
}
