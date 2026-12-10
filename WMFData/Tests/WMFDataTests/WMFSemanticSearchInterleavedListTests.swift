import Foundation
import Testing
@testable import WMFData

struct WMFSemanticSearchInterleavedListTests {

    private let seed: UInt64 = 42

    @Test
    func aFailedSemanticRequestLeavesTheLexicalListCutToTheListLength() {
        let prefix = Array(1...10)
        let result = WMFSemanticSearchInterleavedList.build(prefix: prefix, fullText: nil, semantic: .failed, seed: seed)

        #expect(result.items.map(\.pageID) == prefix)
        #expect(result.items.allSatisfy { $0.source == .lexicalPrefix })
        #expect(result.merge == nil)
        #expect(result.state == .lexicalOnlyError)
        #expect(result.semanticFailure == .error)
    }

    @Test
    func eachSemanticFailureHasItsOwnStateAndItsOwnFailure() {
        let timedOut = WMFSemanticSearchInterleavedList.build(prefix: [1, 2], fullText: nil, semantic: .timedOut, seed: seed)
        let failed = WMFSemanticSearchInterleavedList.build(prefix: [1, 2], fullText: nil, semantic: .failed, seed: seed)
        let rateLimited = WMFSemanticSearchInterleavedList.build(prefix: [1, 2], fullText: nil, semantic: .rateLimited, seed: seed)

        #expect(timedOut.state == .lexicalOnlyTimeout)
        #expect(failed.state == .lexicalOnlyError)
        #expect(rateLimited.state == .lexicalOnlyRateLimited)
        #expect(timedOut.semanticFailure == .timeout)
        #expect(failed.semanticFailure == .error)
        #expect(rateLimited.semanticFailure == .rateLimited)
        #expect([timedOut, failed, rateLimited].allSatisfy { $0.items.map(\.pageID) == [1, 2] && $0.merge == nil })
    }

    @Test
    func fullTextOnlyTopsUpAShortPrefixList() {
        let full = WMFSemanticSearchInterleavedList.build(prefix: Array(1...10), fullText: Array(11...20), semantic: .failed, seed: seed)
        #expect(full.items.map(\.pageID) == Array(1...10), "A prefix list that fills the threshold is not topped up")

        let short = WMFSemanticSearchInterleavedList.build(prefix: [1, 2, 3], fullText: [3, 4, 5, 6, 7, 8, 9, 10, 11, 12], semantic: .failed, seed: seed)
        #expect(short.items.map(\.pageID) == Array(1...10))
        #expect(short.items.prefix(3).allSatisfy { $0.source == .lexicalPrefix })
        #expect(short.items.dropFirst(3).allSatisfy { $0.source == .lexicalFullText })
    }

    @Test
    func listLengthOfTheConfigurationSetsTheLengthAndTheFullTextThreshold() {
        let configuration = WMFSemanticSearchInterleavedConfiguration(listLength: 4, debounceMilliseconds: 500, semanticTimeoutMilliseconds: 5000, generation: 1)

        let merged = WMFSemanticSearchInterleavedList.build(prefix: Array(1...10), fullText: nil, semantic: .results(Array(101...110)), seed: seed, configuration: configuration)
        #expect(merged.items.count == 4)

        let full = WMFSemanticSearchInterleavedList.build(prefix: [1, 2, 3, 4], fullText: [5, 6], semantic: .failed, seed: seed, configuration: configuration)
        #expect(full.items.map(\.pageID) == [1, 2, 3, 4], "A prefix list that fills the threshold is not topped up")

        let short = WMFSemanticSearchInterleavedList.build(prefix: [1, 2, 3], fullText: [4, 5, 6], semantic: .failed, seed: seed, configuration: configuration)
        #expect(short.items.map(\.pageID) == [1, 2, 3, 4])
        #expect(short.items.last?.source == .lexicalFullText)
    }

    @Test
    func mergedListHasTheListLengthAndEachPageOnce() {
        let result = WMFSemanticSearchInterleavedList.build(prefix: Array(1...10), fullText: nil, semantic: .results(Array(101...110)), seed: seed)

        #expect(result.items.count == WMFSemanticSearchInterleavedConfiguration.default.listLength)
        #expect(Set(result.items.map(\.pageID)).count == result.items.count)
        #expect(result.items.filter { $0.source == .semantic }.count == 5)
        #expect(result.items.filter { $0.source == .lexicalPrefix }.count == 5)
        #expect(result.merge != nil)
        #expect(result.state == .full)
        #expect(result.semanticFailure == nil)
    }

    @Test
    func aPageInBothListsAppearsOnce() {
        let result = WMFSemanticSearchInterleavedList.build(prefix: Array(1...10), fullText: nil, semantic: .results(Array(1...10)), seed: seed)

        #expect(result.items.count == 10)
        #expect(Set(result.items.map(\.pageID)) == Set(1...10))
    }

    @Test
    func theSameSeedGivesTheSameList() {
        let first = WMFSemanticSearchInterleavedList.build(prefix: Array(1...10), fullText: nil, semantic: .results(Array(101...110)), seed: seed)
        let second = WMFSemanticSearchInterleavedList.build(prefix: Array(1...10), fullText: nil, semantic: .results(Array(101...110)), seed: seed)

        #expect(first.items == second.items)
    }

    @Test
    func semanticReturningNothingLeavesTheLexicalListAndItsOwnState() {
        let result = WMFSemanticSearchInterleavedList.build(prefix: Array(1...10), fullText: nil, semantic: .results([]), seed: seed)

        #expect(result.items.map(\.pageID) == Array(1...10))
        #expect(result.items.allSatisfy { $0.source == .lexicalPrefix })
        #expect(result.state == .lexicalOnly)
        #expect(result.semanticFailure == nil, "An answer with no results is not a failure")
        #expect(result.merge != nil, "The merge ran, with an empty semantic list")
    }

    @Test
    func lexicalReturningNothingLeavesTheSemanticList() {
        let result = WMFSemanticSearchInterleavedList.build(prefix: [], fullText: nil, semantic: .results([5, 6, 7]), seed: seed)

        #expect(result.items.map(\.pageID) == [5, 6, 7])
        #expect(result.items.allSatisfy { $0.source == .semantic })
        #expect(result.state == .semanticOnly)
    }

    @Test
    func bothReturningNothingIsAnEmptyListWithTheNoneState() {
        let result = WMFSemanticSearchInterleavedList.build(prefix: [], fullText: nil, semantic: .results([]), seed: seed)

        #expect(result.items.isEmpty)
        #expect(result.state == WMFSemanticSearchInterleaveState.none)
    }

    @Test
    func aSemanticFailureWithNoLexicalResultsIsAnEmptyListThatKeepsTheFailure() {
        let timedOut = WMFSemanticSearchInterleavedList.build(prefix: [], fullText: nil, semantic: .timedOut, seed: seed)
        let failed = WMFSemanticSearchInterleavedList.build(prefix: [], fullText: nil, semantic: .failed, seed: seed)
        let rateLimited = WMFSemanticSearchInterleavedList.build(prefix: [], fullText: nil, semantic: .rateLimited, seed: seed)

        #expect([timedOut, failed, rateLimited].allSatisfy { $0.items.isEmpty && $0.state == .lexicalOnlyEmpty })
        #expect(timedOut.semanticFailure == .timeout)
        #expect(failed.semanticFailure == .error)
        #expect(rateLimited.semanticFailure == .rateLimited)
    }

    @Test
    func aLexicalFailureWithSemanticResultsIsTheSemanticListWithTheErrorState() {
        let result = WMFSemanticSearchInterleavedList.build(prefix: [], fullText: nil, lexicalFailed: true, semantic: .results([5, 6, 7]), seed: seed)

        #expect(result.items.map(\.pageID) == [5, 6, 7])
        #expect(result.items.allSatisfy { $0.source == .semantic })
        #expect(result.state == .semanticOnlyError)
        #expect(result.semanticFailure == nil)
    }

    @Test
    func aLexicalFailureWithAnEmptySemanticAnswerIsAnEmptyListWithTheErrorState() {
        let result = WMFSemanticSearchInterleavedList.build(prefix: [], fullText: nil, lexicalFailed: true, semantic: .results([]), seed: seed)

        #expect(result.items.isEmpty)
        #expect(result.state == .semanticOnlyError)
    }

    @Test
    func aFailureOfTheLexicalAndTheSemanticRequestsIsTheErrorState() {
        let timedOut = WMFSemanticSearchInterleavedList.build(prefix: [], fullText: nil, lexicalFailed: true, semantic: .timedOut, seed: seed)
        let failed = WMFSemanticSearchInterleavedList.build(prefix: [], fullText: nil, lexicalFailed: true, semantic: .failed, seed: seed)
        let rateLimited = WMFSemanticSearchInterleavedList.build(prefix: [], fullText: nil, lexicalFailed: true, semantic: .rateLimited, seed: seed)

        #expect([timedOut, failed, rateLimited].allSatisfy { $0.items.isEmpty && $0.state == .error })
    }

    @Test
    func theRawValuesAreTheOnesThatAndroidSends() {
        #expect(WMFSemanticSearchInterleaveState.allCases.map(\.rawValue) == [
            "full", "lexical_only", "lexical_only_timeout", "lexical_only_error", "lexical_only_rate_limited",
            "lexical_only_empty", "semantic_only", "semantic_only_error", "none", "error"
        ])
        #expect(WMFSemanticSearchFailure.allCases.map(\.rawValue) == ["timeout", "error", "rate_limited"])
    }
}
