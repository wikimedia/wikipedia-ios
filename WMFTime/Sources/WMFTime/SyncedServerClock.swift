import Foundation
import os

/// A server clock that keeps one server time with the local reading that was taken with it. The
/// server's time now is that server time plus the local time that has passed since.
///
/// The reference is kept in memory only. A process cannot continue through a restart of the
/// device, so the local readings of one process can always be compared.
public final class SyncedServerClock: ServerClock {

    private struct State: Sendable {
        var referenceTime: ReferenceTime?
        var synchronization: Task<Date, any Error>?
    }

    private let gateway: any ServerTimeGateway
    private let localNow: @Sendable () -> ContinuousClock.Instant
    private let state = OSAllocatedUnfairLock(initialState: State())

    public convenience init(gateway: any ServerTimeGateway) {
        let systemClock = ContinuousClock()
        self.init(gateway: gateway, localNow: { systemClock.now })
    }

    /// Tests supply the local readings, so that they do not have to wait for time to pass.
    init(gateway: any ServerTimeGateway, localNow: @escaping @Sendable () -> ContinuousClock.Instant) {
        self.gateway = gateway
        self.localNow = localNow
    }

    public var now: Date? {
        let localInstant = localNow()
        return state.withLock { $0.referenceTime?.serverDate(at: localInstant) }
    }

    /// Callers that arrive while a fetch runs wait for that fetch. They do not start another one.
    @discardableResult
    public func synchronize() async throws -> Date {
        let synchronization = state.withLock { state in
            if let running = state.synchronization {
                return running
            }
            let started = Task { [self] in
                try await fetchAndSync()
            }
            state.synchronization = started
            return started
        }
        return try await synchronization.value
    }

    private func fetchAndSync() async throws -> Date {
        defer {
            state.withLock { $0.synchronization = nil }
        }
        let serverTime = try await gateway.fetch()
        return sync(serverTime)
    }

    /// The local reading is taken when the response has arrived, which is after the server made it.
    /// Thus the clock can be late by the time that the response took, but it is not early.
    ///
    /// A fetched time that is earlier than the time the clock has now is not used, so that the clock
    /// does not go back.
    private func sync(_ serverTime: ServerTime) -> Date {
        let localInstant = localNow()
        let fetched = ReferenceTime(serverTimestamp: serverTime.sentDate, localTimestamp: localInstant)
        return state.withLock { state in
            if let current = state.referenceTime?.serverDate(at: localInstant), current > fetched.serverTimestamp {
                return current
            }
            state.referenceTime = fetched
            return fetched.serverTimestamp
        }
    }
}
