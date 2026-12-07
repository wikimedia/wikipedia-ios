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
