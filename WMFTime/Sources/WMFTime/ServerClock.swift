import Foundation

/// A clock that follows the server's time, so that the time does not depend on the date and time
/// that are set on the device.
public protocol ServerClock: Sendable {

    /// The server's time now. Nil when the clock has not synchronized yet in this process.
    var now: Date? { get }

    /// Fetches the server's time and returns the server's time now.
    @discardableResult
    func synchronize() async throws -> Date
}

public extension ServerClock {

    /// The server's time now. Synchronizes first when the clock has no time yet.
    func synchronizedNow() async throws -> Date {
        if let now {
            return now
        }
        return try await synchronize()
    }
}
