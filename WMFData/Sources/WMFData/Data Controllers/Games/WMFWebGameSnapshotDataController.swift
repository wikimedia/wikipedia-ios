import Foundation

/// Persists the saved state of the web games hosted in an app WebView, in the shared app-group
/// cache so a game resumes across launches and the same state stays readable from other processes.
///
/// The payload is opaque to the app: it stores and returns whatever the game wrote, and the game
/// decides whether it can still read an older layout.
public actor WMFWebGameSnapshotDataController {

    public struct Snapshot: Codable, Sendable, Equatable {
        public let version: Int
        public let values: [String: String]

        public init(version: Int, values: [String: String]) {
            self.version = version
            self.values = values
        }
    }

    public enum CustomError: Error {
        case unavailableStore
    }

    private static let fileName = "state"

    private let webGame: WMFWebGame
    private let injectedSharedCacheStore: WMFKeyValueStore?

    private var sharedCacheStore: WMFKeyValueStore? {
        injectedSharedCacheStore ?? WMFDataEnvironment.current.sharedCacheStore
    }

    public init(webGame: WMFWebGame, sharedCacheStore: WMFKeyValueStore? = nil) {
        self.webGame = webGame
        self.injectedSharedCacheStore = sharedCacheStore
    }

    public func loadSnapshot() throws -> Snapshot? {
        guard let sharedCacheStore else { return nil }
        return try sharedCacheStore.load(key: webGame.directoryName, Self.fileName)
    }

    public func saveSnapshot(_ snapshot: Snapshot) throws {
        guard let sharedCacheStore else { throw CustomError.unavailableStore }
        try sharedCacheStore.save(key: webGame.directoryName, Self.fileName, value: snapshot)
    }

    public func clearSnapshot() throws {
        guard let sharedCacheStore else { return }
        try sharedCacheStore.remove(key: webGame.directoryName, Self.fileName)
    }
}

private extension WMFWebGame {

    /// The cache directory this game's saved state lives in.
    var directoryName: String {
        switch self {
        case .wikiRun:
            return WMFSharedCacheDirectoryNames.wikiRun.rawValue
        case .worldOfWikipedia:
            return WMFSharedCacheDirectoryNames.worldOfWikipedia.rawValue
        }
    }
}
