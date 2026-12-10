import Foundation

/// Builds the list that a treatment reader sees: the lexical list from the prefix and full text results, merged
/// with the semantic results. It works on page IDs, and the caller turns them into rows.
public enum WMFSemanticSearchInterleavedList {

    public enum Source: String, Sendable, Equatable {
        case lexicalPrefix
        case lexicalFullText
        case semantic
    }

    public struct Item: Sendable, Equatable {
        public let pageID: Int
        public let source: Source

        public init(pageID: Int, source: Source) {
            self.pageID = pageID
            self.source = source
        }
    }

    /// What the semantic request came back with.
    public enum SemanticResponse: Sendable, Equatable {
        /// The page IDs of the semantic results, in rank order. Can be empty.
        case results([Int])
        case timedOut
        case failed
        case rateLimited
    }

    public struct Result: Sendable {
        public let items: [Item]
        /// How the list came out.
        public let state: WMFSemanticSearchInterleaveState
        /// Why the semantic request gave no answer. Nil when it answered, also with no results.
        public let semanticFailure: WMFSemanticSearchFailure?
        /// Nil when the semantic request gave no answer, and the list is the lexical list alone.
        public let merge: WMFInterleaveResult<Item>?
    }

    /// - Parameters:
    ///   - prefix: The page IDs of the prefix results, in rank order.
    ///   - fullText: The page IDs of the full text results, or nil if the request was not made or failed.
    ///   - lexicalFailed: True when the lexical requests gave no list because of a failure.
    ///   - semantic: What the semantic request came back with.
    ///   - seed: The seed of the merge.
    ///   - configuration: The numbers of the list.
    public static func build(prefix: [Int], fullText: [Int]?, lexicalFailed: Bool = false, semantic: SemanticResponse, seed: UInt64, configuration: WMFSemanticSearchInterleavedConfiguration = .default) -> Result {
        let lexical = WMFLexicalListBuilder.build(
            prefix: prefix.map { Item(pageID: $0, source: .lexicalPrefix) },
            fullText: fullText?.map { Item(pageID: $0, source: .lexicalFullText) },
            fullTextThreshold: configuration.fullTextThreshold,
            pageID: { $0.pageID }
        )

        let semanticPageIDs: [Int]
        switch semantic {
        case .results(let pageIDs):
            semanticPageIDs = pageIDs
        case .timedOut:
            return lexicalOnly(lexical, lexicalFailed: lexicalFailed, semanticFailure: .timeout, listLength: configuration.listLength)
        case .failed:
            return lexicalOnly(lexical, lexicalFailed: lexicalFailed, semanticFailure: .error, listLength: configuration.listLength)
        case .rateLimited:
            return lexicalOnly(lexical, lexicalFailed: lexicalFailed, semanticFailure: .rateLimited, listLength: configuration.listLength)
        }

        let merge = WMFSearchResultsInterleaver.merge(
            lexical: lexical,
            semantic: semanticPageIDs.map { Item(pageID: $0, source: .semantic) },
            listLength: configuration.listLength,
            seed: seed,
            pageID: { $0.pageID }
        )
        let state = lexicalFailed ? .semanticOnlyError : state(lexicalIsEmpty: lexical.isEmpty, semanticIsEmpty: semanticPageIDs.isEmpty)
        return Result(items: merge.slots.map(\.item), state: state, semanticFailure: nil, merge: merge)
    }

    private static func lexicalOnly(_ lexical: [Item], lexicalFailed: Bool, semanticFailure: WMFSemanticSearchFailure, listLength: Int) -> Result {
        let state: WMFSemanticSearchInterleaveState
        if lexicalFailed {
            state = .error
        } else if lexical.isEmpty {
            state = .lexicalOnlyEmpty
        } else {
            state = semanticFailure.lexicalOnlyState
        }
        return Result(items: Array(lexical.prefix(listLength)), state: state, semanticFailure: semanticFailure, merge: nil)
    }

    /// The state of a list when the semantic request answered.
    private static func state(lexicalIsEmpty: Bool, semanticIsEmpty: Bool) -> WMFSemanticSearchInterleaveState {
        switch (lexicalIsEmpty, semanticIsEmpty) {
        case (false, false): return .full
        case (true, false): return .semanticOnly
        case (false, true): return .lexicalOnly
        case (true, true): return WMFSemanticSearchInterleaveState.none
        }
    }
}
