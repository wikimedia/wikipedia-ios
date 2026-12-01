import Foundation
import WMFData

/// Everything the shared web game host needs to know about a particular game.
///
/// The games share one bridge protocol, so the differences between them are the URL they are
/// served from and where their saved state lives.
public struct WMFWebGameConfig: Sendable {
    public let baseURL: URL
    public let webGame: WMFWebGame

    public init(baseURL: URL, webGame: WMFWebGame) {
        self.baseURL = baseURL
        self.webGame = webGame
    }
}
