import Foundation

/// How the list came out. The raw values go out as `interleave_state` and must match Android. Only `full` lists
/// count toward preference credit. The control arm has no state: it shows today's list with no semantic request.
public enum WMFSemanticSearchInterleaveState: String, Sendable, Equatable, CaseIterable {
    /// Both retrievers answered and the lists were merged.
    case full
    /// Semantic answered with no results and lexical returned results; the list is lexical only.
    case lexicalOnly = "lexical_only"
    /// The semantic request did not arrive within the timeout; the list is lexical only.
    case lexicalOnlyTimeout = "lexical_only_timeout"
    /// The semantic request failed or the backend was unavailable; the list is lexical only.
    case lexicalOnlyError = "lexical_only_error"
    /// The semantic request was rate limited; the list is lexical only.
    case lexicalOnlyRateLimited = "lexical_only_rate_limited"
    /// The semantic request gave no answer and lexical returned nothing: the existing empty state shows.
    /// `WMFSemanticSearchFailure` says why semantic gave no answer.
    case lexicalOnlyEmpty = "lexical_only_empty"
    /// Lexical returned nothing and semantic returned results.
    case semanticOnly = "semantic_only"
    /// Both answered with no results: the existing empty state shows.
    case none
}

/// Why the semantic request gave no answer. The raw values go out as `semantic_failure` and must match Android.
public enum WMFSemanticSearchFailure: String, Sendable, Equatable, CaseIterable {
    case timeout
    case error
    case rateLimited = "rate_limited"

    /// The state of a list that has lexical results after this failure.
    var lexicalOnlyState: WMFSemanticSearchInterleaveState {
        switch self {
        case .timeout: return .lexicalOnlyTimeout
        case .error: return .lexicalOnlyError
        case .rateLimited: return .lexicalOnlyRateLimited
        }
    }
}

/// The search IDs from the response headers of the three requests. Analytics looks them up to
/// rebuild the lists the merge worked with.
public struct WMFSemanticSearchInterleavedIDs: Sendable, Equatable {
    public let prefix: String?
    public let fullText: String?
    public let semantic: String?

    public init(prefix: String?, fullText: String?, semantic: String?) {
        self.prefix = prefix
        self.fullText = fullText
        self.semantic = semantic
    }
}

/// What the card of a result shows. The raw values go out as `result_state` and must match Android.
public enum WMFSemanticSearchInterleavedResultState: String, Sendable, Equatable, CaseIterable {
    /// A semantic result with the passage and the title of its section.
    case semanticSnippetAndSection = "sem_snippet_section"
    /// A semantic result with the passage and no section title.
    case semanticSnippetOnly = "sem_snippet_only"
    /// A lexical result with the start of the article.
    case lexicalIntro = "lex_intro"
    /// A lexical result with no start of the article, and with the article description.
    case lexicalDescriptionOnly = "lex_description_only"
    /// A lexical result with no start of the article and no article description.
    case lexicalNone = "lex_none"

    public static func semantic(sectionTitle: String?) -> WMFSemanticSearchInterleavedResultState {
        guard let sectionTitle, !sectionTitle.isEmpty else {
            return .semanticSnippetOnly
        }
        return .semanticSnippetAndSection
    }

    /// - Parameter isRedirect: A redirect with no start of the article is `lex_none`, also when the article has
    ///   a description. Android reports a redirect this way.
    public static func lexical(extract: String?, isRedirect: Bool, description: String?) -> WMFSemanticSearchInterleavedResultState {
        if let extract, !extract.isEmpty {
            return .lexicalIntro
        }
        if !isRedirect, let description, !description.isEmpty {
            return .lexicalDescriptionOnly
        }
        return .lexicalNone
    }
}

/// The interleaved list on screen, with the data that its events report.
public struct WMFSemanticSearchInterleavedListLog: Sendable, Equatable {

    public struct Row: Sendable, Equatable {
        public let pageID: Int
        /// The request that gave the result.
        public let source: WMFSemanticSearchInterleavedList.Source
        /// The retriever that put the result in the list.
        public let team: WMFInterleaveSearchType
        /// The rank of the result in the list of its own retriever. The first result has rank 1.
        public let teamRank: Int
        public let resultState: WMFSemanticSearchInterleavedResultState
        /// True when the card shows a thumbnail.
        public let hasImage: Bool
        /// Nil for a lexical result, and for a semantic result from the lead section.
        public let sectionTitle: String?
        /// The passage on the card. Nil for a lexical result.
        public let snippet: String?

        /// - Parameters:
        ///   - index: The index of the item in the list that the loader built.
        ///   - merge: Nil when the list is the lexical list alone. Then the rank is the place in that list.
        public init(item: WMFSemanticSearchInterleavedList.Item, index: Int, merge: WMFInterleaveResult<WMFSemanticSearchInterleavedList.Item>?, resultState: WMFSemanticSearchInterleavedResultState, hasImage: Bool, sectionTitle: String? = nil, snippet: String? = nil) {
            var slot: WMFInterleaveSlot<WMFSemanticSearchInterleavedList.Item>?
            if let merge, merge.slots.indices.contains(index) {
                slot = merge.slots[index]
            }
            self.pageID = item.pageID
            self.source = item.source
            self.team = slot?.searchType ?? .lexical
            self.teamRank = slot?.rank ?? index + 1
            self.resultState = resultState
            self.hasImage = hasImage
            self.sectionTitle = sectionTitle
            self.snippet = snippet
        }
    }

    /// One ID for each list that gets on screen. It joins the events of the list in the two streams.
    public let listID: String
    public let searchTerm: String
    /// The wiki of the search.
    public let project: WMFProject
    public let state: WMFSemanticSearchInterleaveState
    public let semanticFailure: WMFSemanticSearchFailure?
    public let searchIDs: WMFSemanticSearchInterleavedIDs
    /// The rows on screen, in display order.
    public let rows: [Row]
    /// The seed and the coin flips of the merge. Nil when the list is the lexical list alone.
    public let seed: String?
    public let coinFlips: String?
    public let listLength: Int
    /// The version of the remote settings that the search used. 0 means the app defaults.
    public let generation: Int

    public init(listID: String = UUID().uuidString.lowercased(), searchTerm: String, project: WMFProject, state: WMFSemanticSearchInterleaveState, semanticFailure: WMFSemanticSearchFailure?, searchIDs: WMFSemanticSearchInterleavedIDs, rows: [Row], merge: WMFInterleaveResult<WMFSemanticSearchInterleavedList.Item>?, configuration: WMFSemanticSearchInterleavedConfiguration) {
        self.listID = listID
        self.searchTerm = searchTerm
        self.project = project
        self.state = state
        self.semanticFailure = semanticFailure
        self.searchIDs = searchIDs
        self.rows = rows
        self.seed = merge?.seedLog
        self.coinFlips = merge?.coinFlipsLog
        self.listLength = configuration.listLength
        self.generation = configuration.generation
    }
}
