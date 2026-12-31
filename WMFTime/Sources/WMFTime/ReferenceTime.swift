import Foundation

/// A server time and the local reading that was taken with it. The local reading comes from a clock
/// that the user cannot set and that continues while the device sleeps.
struct ReferenceTime: Sendable {
    let serverTimestamp: Date
    let localTimestamp: ContinuousClock.Instant

    func serverDate(at localInstant: ContinuousClock.Instant) -> Date {
        serverTimestamp.addingTimeInterval(localTimestamp.duration(to: localInstant).timeInterval)
    }
}
