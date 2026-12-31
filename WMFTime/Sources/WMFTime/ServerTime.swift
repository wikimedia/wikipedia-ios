import Foundation

/// What one response says about the server's time.
public struct ServerTime: Sendable, Equatable {

    /// When the server created the response. This is the `Date` header.
    public let creationDate: Date

    /// How long caches held the response after the server created it. This is the `Age` header.
    public let timeElapsed: Duration

    public init(creationDate: Date, timeElapsed: Duration = .zero) {
        self.creationDate = creationDate
        self.timeElapsed = timeElapsed
    }

    /// The server's time when the response was sent to the device.
    var sentDate: Date {
        creationDate.addingTimeInterval(timeElapsed.timeInterval)
    }
}

public enum ServerTimeError: Error, Equatable, Sendable {
    case missingDateHeader
    case unreadableDateHeader(String)
}

extension Duration {
    var timeInterval: TimeInterval {
        TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
    }
}
