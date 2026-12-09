import Foundation

/// The numbers of the semantic search interleaved experiment's treatment arm. Only readers who see the
/// interleaved list use them. Everyone else keeps the numbers of the regular search.
///
/// The remote feature config gives the numbers. `WMFSemanticSearchInterleavedDataController.configuration`
/// reads them. Read it one time for each search, so one search uses one set of numbers.
public struct WMFSemanticSearchInterleavedConfiguration: Sendable, Equatable {

    /// The numbers that apply when the remote feature config has none.
    public static let `default` = WMFSemanticSearchInterleavedConfiguration(
        listLength: 10,
        debounceMilliseconds: 500,
        semanticTimeoutMilliseconds: 5000,
        generation: 0
    )

    /// How many results the merged list shows.
    public let listLength: Int
    /// How long the search waits after the last keystroke.
    public let debounceMilliseconds: Int
    /// How long the semantic request can take before the reader gets the lexical list.
    public let semanticTimeoutMilliseconds: Int
    /// The version of the remote settings that gave these numbers. 0 means the app defaults.
    public let generation: Int

    /// How many results the semantic request asks for.
    public var semanticResultsLimit: Int { listLength }
    /// How many results each lexical request (prefix and full text) asks for.
    public var lexicalResultsLimit: Int { listLength }
    /// Full text only tops up a prefix list that returned fewer results than this. The backend rebuilds the
    /// lexical list from the search IDs, so this must stay equal to the lexical request limit.
    public var fullTextThreshold: Int { listLength }

    public init(listLength: Int, debounceMilliseconds: Int, semanticTimeoutMilliseconds: Int, generation: Int) {
        self.listLength = listLength
        self.debounceMilliseconds = debounceMilliseconds
        self.semanticTimeoutMilliseconds = semanticTimeoutMilliseconds
        self.generation = generation
    }

    /// A remote number that cannot work (a list with no rows, a timeout of zero) gets the default.
    init(remote: WMFFeatureConfigResponse.IOS.SemanticSearchInterleaved) {
        let defaults = Self.default
        self.init(
            listLength: remote.listLength > 0 ? remote.listLength : defaults.listLength,
            debounceMilliseconds: remote.debounceMillis >= 0 ? remote.debounceMillis : defaults.debounceMilliseconds,
            semanticTimeoutMilliseconds: remote.timeoutMillis > 0 ? remote.timeoutMillis : defaults.semanticTimeoutMilliseconds,
            generation: remote.generation
        )
    }
}
