import Foundation
import Testing
@testable import WMFData

struct WMFSemanticSearchInterleavedListLogTests {

    private typealias Item = WMFSemanticSearchInterleavedList.Item
    private typealias Row = WMFSemanticSearchInterleavedListLog.Row

    private let project = WMFProject.wikipedia(WMFLanguage(languageCode: "fr", languageVariantCode: nil))
    private let configuration = WMFSemanticSearchInterleavedConfiguration(listLength: 4, debounceMilliseconds: 500, semanticTimeoutMilliseconds: 5000, generation: 7)

    // MARK: - Result state

    @Test
    func aSemanticResultSaysIfItsCardShowsASectionTitle() {
        #expect(WMFSemanticSearchInterleavedResultState.semantic(sectionTitle: "History") == .semanticSnippetAndSection)
        #expect(WMFSemanticSearchInterleavedResultState.semantic(sectionTitle: nil) == .semanticSnippetOnly)
        #expect(WMFSemanticSearchInterleavedResultState.semantic(sectionTitle: "") == .semanticSnippetOnly)
    }

    @Test
    func aLexicalResultSaysWhatItsCardShows() {
        #expect(WMFSemanticSearchInterleavedResultState.lexical(extract: "The start of the article.", isRedirect: true, description: nil) == .lexicalIntro)
        #expect(WMFSemanticSearchInterleavedResultState.lexical(extract: nil, isRedirect: false, description: "A description") == .lexicalDescriptionOnly)
        #expect(WMFSemanticSearchInterleavedResultState.lexical(extract: "", isRedirect: false, description: "A description") == .lexicalDescriptionOnly)
        #expect(WMFSemanticSearchInterleavedResultState.lexical(extract: nil, isRedirect: true, description: "A description") == .lexicalNone, "A redirect does not count its article description, as on Android")
        #expect(WMFSemanticSearchInterleavedResultState.lexical(extract: nil, isRedirect: false, description: nil) == .lexicalNone)
        #expect(WMFSemanticSearchInterleavedResultState.lexical(extract: nil, isRedirect: false, description: "") == .lexicalNone)
    }

    @Test
    func theRawValuesAreTheNamesThatGoOut() {
        #expect(WMFSemanticSearchInterleavedResultState.allCases.map(\.rawValue) == ["sem_snippet_section", "sem_snippet_only", "lex_intro", "lex_description_only", "lex_none"])
    }

    // MARK: - Rows

    @Test
    func aRowOfAMergedListTakesItsTeamAndItsRankFromTheMerge() throws {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1, 2, 3], fullText: nil, semantic: .results([101, 102, 103]), seed: 42, configuration: configuration)
        let merge = try #require(list.merge)

        let rows = list.items.enumerated().map { index, item in
            Row(item: item, index: index, merge: merge, resultState: .lexicalNone, hasImage: false)
        }

        #expect(rows.map(\.pageID) == list.items.map(\.pageID))
        #expect(rows.map(\.source) == list.items.map(\.source))
        #expect(rows.map(\.team) == merge.slots.map(\.searchType))
        #expect(rows.map(\.teamRank) == merge.slots.map(\.rank))
        #expect(Set(rows.map(\.team)) == [.lexical, .semantic])
    }

    @Test
    func aRowOfAListWithNoMergeIsLexicalAndItsRankIsItsPlaceInTheList() {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1, 2, 3], fullText: nil, semantic: .timedOut, seed: 42, configuration: configuration)

        let rows = list.items.enumerated().map { index, item in
            Row(item: item, index: index, merge: list.merge, resultState: .lexicalNone, hasImage: false)
        }

        #expect(rows.map(\.team) == [.lexical, .lexical, .lexical])
        #expect(rows.map(\.teamRank) == [1, 2, 3])
    }

    // MARK: - Results data

    @Test
    func theResultsDataHasTheListAndTheDataOfTheMerge() throws {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1, 2, 3], fullText: nil, semantic: .results([101, 102, 103]), seed: 42, configuration: configuration)
        let merge = try #require(list.merge)
        let log = makeLog(list: list, searchIDs: WMFSemanticSearchInterleavedIDs(prefix: "prefix-id", fullText: nil, semantic: "semantic-id"))

        let actionData = try jsonObject(log.resultsActionData(arm: "treatment"))

        #expect(actionData["list_id"] as? String == "list-1")
        #expect(actionData["query"] as? String == "how do bees fly")
        #expect(actionData["interleave_state"] as? String == "full")
        #expect(actionData["semantic_failure"] == nil)
        #expect(actionData["arm"] as? String == "treatment")
        #expect(actionData["merge_version"] as? String == "1")
        #expect(actionData["lexical_version"] as? String == "1")
        #expect(actionData["list_length"] as? String == "4")
        #expect(actionData["generation"] as? Int == 7)
        #expect(actionData["seed"] as? String == "42")
        #expect(actionData["coin_flips"] as? String == merge.coinFlipsLog)
        #expect(actionData["search_id_pre"] as? String == "prefix-id")
        #expect(actionData["search_id_ful"] as? String == "", "A request with no search ID sends an empty string, as Android does")
        #expect(actionData["search_id_sem"] as? String == "semantic-id")

        let results = try #require(actionData["results"] as? [[String: Any]])
        #expect(results.count == 4)
        #expect(results.map { $0["position"] as? Int } == [1, 2, 3, 4])
        #expect(results.map { $0["page_id"] as? Int } == list.items.map(\.pageID))
        #expect(results.map { $0["team"] as? String } == merge.slots.map(\.searchType.rawValue))
        #expect(results.map { $0["team_rank"] as? Int } == merge.slots.map(\.rank))
    }

    @Test
    func onlyASemanticResultHasASectionAndASnippet() throws {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1], fullText: nil, semantic: .results([101]), seed: 42, configuration: configuration)
        let log = makeLog(list: list)

        let actionData = try jsonObject(log.resultsActionData(arm: "treatment"))
        let results = try #require(actionData["results"] as? [[String: Any]])
        let lexical = try #require(results.first { $0["team"] as? String == "lexical" })
        let semantic = try #require(results.first { $0["team"] as? String == "semantic" })

        #expect(lexical["result_state"] as? String == "lex_intro")
        #expect(lexical["img"] as? Bool == false)
        #expect(lexical["section"] == nil)
        #expect(lexical["snippet"] == nil)

        #expect(semantic["result_state"] as? String == "sem_snippet_section")
        #expect(semantic["img"] as? Bool == true)
        #expect(semantic["section"] as? String == "Flight")
        #expect(semantic["snippet"] as? String == "Bees fly with a fast stroke.")
    }

    @Test
    func aListWithNoMergeHasTheFailureAndNoSeed() throws {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1, 2], fullText: nil, semantic: .rateLimited, seed: 42, configuration: configuration)
        let log = makeLog(list: list)

        let actionData = try jsonObject(log.resultsActionData(arm: "treatment"))

        #expect(actionData["interleave_state"] as? String == "lexical_only_rate_limited")
        #expect(actionData["semantic_failure"] as? String == "rate_limited")
        #expect(actionData["seed"] == nil)
        #expect(actionData["coin_flips"] == nil)
        let results = try #require(actionData["results"] as? [[String: Any]])
        #expect(results.map { $0["team"] as? String } == ["lexical", "lexical"])
        #expect(results.map { $0["team_rank"] as? Int } == [1, 2])
    }

    @Test
    func theResultsDataWritesBooleansAndNumbersAsJSONValues() throws {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1], fullText: nil, semantic: .failed, seed: 42, configuration: configuration)
        let log = makeLog(list: list)

        let actionData = try #require(log.resultsActionData(arm: nil))

        #expect(actionData.contains("\"img\":false"))
        #expect(actionData.contains("\"page_id\":1"))
        #expect(actionData.contains("\"generation\":7"))
        #expect(!actionData.contains("\"arm\""))
    }

    // MARK: - Click data

    @Test
    func theClickDataHasOneResultAndTheTimeSinceTheListGotOnScreen() throws {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1, 2, 3], fullText: nil, semantic: .results([101, 102, 103]), seed: 42, configuration: configuration)
        let merge = try #require(list.merge)
        let log = makeLog(list: list)

        let actionData = try jsonObject(log.clickActionData(position: 2, millisecondsSinceRender: 1500))

        #expect(actionData["list_id"] as? String == "list-1")
        #expect(actionData["query"] as? String == "how do bees fly")
        #expect(actionData["interleave_state"] as? String == "full")
        #expect(actionData["page_id"] as? Int == list.items[1].pageID)
        #expect(actionData["team"] as? String == merge.slots[1].searchType.rawValue)
        #expect(actionData["team_rank"] as? Int == merge.slots[1].rank)
        #expect(actionData["result_state"] != nil)
        #expect(actionData["img"] != nil)
        #expect(actionData["ms_since_render"] as? Int == 1500)
        #expect(actionData["position"] == nil, "The position is a field of the event")
        #expect(actionData["results"] == nil)
    }

    @Test
    func aPositionOutsideTheListHasNoClickData() {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1, 2], fullText: nil, semantic: .failed, seed: 42, configuration: configuration)
        let log = makeLog(list: list)

        #expect(log.clickActionData(position: 0, millisecondsSinceRender: 0) == nil)
        #expect(log.clickActionData(position: 3, millisecondsSinceRender: 0) == nil)
        #expect(log.clickActionData(position: 2, millisecondsSinceRender: 0) != nil)
    }

    // MARK: - Helpers

    /// Lexical rows show the start of the article and no thumbnail. Semantic rows show a section and a thumbnail.
    private func makeLog(list: WMFSemanticSearchInterleavedList.Result, searchIDs: WMFSemanticSearchInterleavedIDs = WMFSemanticSearchInterleavedIDs(prefix: "prefix-id", fullText: nil, semantic: nil)) -> WMFSemanticSearchInterleavedListLog {
        let rows = list.items.enumerated().map { index, item in
            switch item.source {
            case .lexicalPrefix, .lexicalFullText:
                return Row(item: item, index: index, merge: list.merge, resultState: .lexicalIntro, hasImage: false)
            case .semantic:
                return Row(item: item, index: index, merge: list.merge, resultState: .semanticSnippetAndSection, hasImage: true, sectionTitle: "Flight", snippet: "Bees fly with a fast stroke.")
            }
        }
        return WMFSemanticSearchInterleavedListLog(
            listID: "list-1",
            searchTerm: "how do bees fly",
            project: project,
            state: list.state,
            semanticFailure: list.semanticFailure,
            searchIDs: searchIDs,
            rows: rows,
            merge: list.merge,
            configuration: configuration
        )
    }

    private func jsonObject(_ string: String?) throws -> [String: Any] {
        let string = try #require(string)
        let object = try JSONSerialization.jsonObject(with: Data(string.utf8))
        return try #require(object as? [String: Any])
    }
}
