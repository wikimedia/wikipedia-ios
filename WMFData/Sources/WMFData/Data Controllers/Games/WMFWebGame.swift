import Foundation

/// A web game the app can host. Each keeps its own saved state and is served from its own URL.
public enum WMFWebGame: String, CaseIterable, Sendable {
    case wikiRun = "WikiRun"
    case worldOfWikipedia = "World of Wikipedia"
}
