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
        #expect(WMFSemanticSearchInterleavedResultState.lexical(extract: "The start of the article.", isRedirect: true, description: nil) == .lexicalExtract)
        #expect(WMFSemanticSearchInterleavedResultState.lexical(extract: nil, isRedirect: false, description: "A description") == .lexicalDescriptionOnly)
        #expect(WMFSemanticSearchInterleavedResultState.lexical(extract: "", isRedirect: false, description: "A description") == .lexicalDescriptionOnly)
        #expect(WMFSemanticSearchInterleavedResultState.lexical(extract: nil, isRedirect: true, description: "A description") == .lexicalNone, "A redirect does not count its article description, as on Android")
        #expect(WMFSemanticSearchInterleavedResultState.lexical(extract: nil, isRedirect: false, description: nil) == .lexicalNone)
        #expect(WMFSemanticSearchInterleavedResultState.lexical(extract: nil, isRedirect: false, description: "") == .lexicalNone)
    }

    @Test
    func theRawValuesAreTheNamesThatGoOut() {
        #expect(WMFSemanticSearchInterleavedResultState.allCases.map(\.rawValue) == ["sem_snippet_section", "sem_snippet_only", "lex_loading", "lex_extract", "lex_description_only", "lex_none"])
    }

    @Test
    func aLexicalResultIsLoadingUntilItsPageSummaryAnswers() throws {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1, 2, 3], fullText: nil, semantic: .results([101]), seed: 42, configuration: configuration)
        let rows = list.items.enumerated().map { index, item in
            switch item.source {
            case .lexicalPrefix, .lexicalFullText:
                return Row(item: item, index: index, merge: list.merge, resultState: .lexicalLoading, resultStateWithNoExtract: .lexicalDescriptionOnly, hasImage: false)
            case .semantic:
                return Row(item: item, index: index, merge: list.merge, resultState: .semanticSnippetOnly, hasImage: false, snippet: "A passage.")
            }
        }
        let log = WMFSemanticSearchInterleavedListLog(listID: "list-1", searchTerm: "bees", project: .wikipedia(WMFLanguage(languageCode: "fr", languageVariantCode: nil)), state: .full, searchIDs: WMFSemanticSearchInterleavedIDs(prefix: "prefix-id", fullText: nil, semantic: "semantic-id"), rows: rows, merge: list.merge, generation: configuration.generation)
        let lexicalIndexes = list.items.indices.filter { list.items[$0].source == .lexicalPrefix }
        let semanticIndex = try #require(list.items.firstIndex { $0.source == .semantic })

        let loading = try jsonObject(log.clickActionData(position: lexicalIndexes[0] + 1, millisecondsSinceRender: 0))
        #expect(loading["result_state"] as? String == "lex_loading")
        #expect(loading["snippet"] == nil)
        #expect(loading["extract"] == nil)
        #expect(log.lexicalExtractLoadedActionData(atRow: lexicalIndexes[0]) == nil, "A row with no extract has no data for the event")
        #expect(loading["search_id_pre"] as? String == "prefix-id", "The search ID tells which request gave the result")

        let longExtract = String(repeating: "é", count: 600)
        let withExtract = log.withSummaryExtract(longExtract, atRow: lexicalIndexes[0])
        let loaded = try jsonObject(withExtract.clickActionData(position: lexicalIndexes[0] + 1, millisecondsSinceRender: 0))
        #expect(loaded["result_state"] as? String == "lex_extract")
        #expect(loaded["extract"] as? String == String(repeating: "é", count: 500))
        #expect(loaded["snippet"] == nil, "The extract of a lexical result does not go in the snippet")
        #expect(withExtract.rows[lexicalIndexes[1]].resultState == .lexicalLoading, "The other rows do not change")

        for extract in [nil, ""] {
            let withNoExtract = log.withSummaryExtract(extract, atRow: lexicalIndexes[1])
            #expect(withNoExtract.rows[lexicalIndexes[1]].resultState == .lexicalDescriptionOnly)
            #expect(withNoExtract.rows[lexicalIndexes[1]].extract == nil, "The description does not go in the extract")
            #expect(withNoExtract.lexicalExtractLoadedActionData(atRow: lexicalIndexes[1]) == nil)
            let clickData = try jsonObject(withNoExtract.clickActionData(position: lexicalIndexes[1] + 1, millisecondsSinceRender: 0))
            #expect(clickData["result_state"] as? String == "lex_description_only")
            #expect(clickData["extract"] == nil)
            #expect(clickData["snippet"] == nil)
        }

        #expect(log.withSummaryExtract("An extract.", atRow: semanticIndex).rows[semanticIndex] == log.rows[semanticIndex], "A semantic row never waits for a page summary")
        #expect(withExtract.withSummaryExtract("Another extract.", atRow: lexicalIndexes[0]).rows[lexicalIndexes[0]].extract == longExtract, "A row that has its answer keeps it")
        #expect(log.withSummaryExtract("An extract.", atRow: 99).rows == log.rows)
    }

    @Test
    func theExtractLoadedDataHasTheListThePageAndTheStartOfTheExtract() throws {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1, 2], fullText: nil, semantic: .results([101]), seed: 42, configuration: configuration)
        let rows = list.items.enumerated().map { index, item in
            switch item.source {
            case .lexicalPrefix, .lexicalFullText:
                return Row(item: item, index: index, merge: list.merge, resultState: .lexicalLoading, resultStateWithNoExtract: .lexicalNone, hasImage: false)
            case .semantic:
                return Row(item: item, index: index, merge: list.merge, resultState: .semanticSnippetOnly, hasImage: false, snippet: "A passage.")
            }
        }
        let log = WMFSemanticSearchInterleavedListLog(listID: "list-1", searchTerm: "bees", project: project, state: .full, searchIDs: WMFSemanticSearchInterleavedIDs(prefix: "prefix-id", fullText: nil, semantic: "semantic-id"), rows: rows, merge: list.merge, generation: configuration.generation)
        let lexicalIndex = try #require(list.items.firstIndex { $0.source == .lexicalPrefix })
        let semanticIndex = try #require(list.items.firstIndex { $0.source == .semantic })

        let withExtract = log.withSummaryExtract(String(repeating: "é", count: 600), atRow: lexicalIndex)
        let actionData = try jsonObject(withExtract.lexicalExtractLoadedActionData(atRow: lexicalIndex))

        #expect(Set(actionData.keys) == ["list_id", "page_id", "extract"])
        #expect(actionData["list_id"] as? String == "list-1")
        #expect(actionData["page_id"] as? Int == list.items[lexicalIndex].pageID)
        #expect(actionData["extract"] as? String == String(repeating: "é", count: 500))

        #expect(withExtract.lexicalExtractLoadedActionData(atRow: semanticIndex) == nil, "A semantic row has no extract")
        #expect(withExtract.lexicalExtractLoadedActionData(atRow: 99) == nil)
    }

    // MARK: - Rows

    @Test
    func aRowOfAMergedListTakesItsTeamFromTheMerge() throws {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1, 2, 3], fullText: nil, semantic: .results([101, 102, 103]), seed: 42, configuration: configuration)
        let merge = try #require(list.merge)

        let rows = list.items.enumerated().map { index, item in
            Row(item: item, index: index, merge: merge, resultState: .lexicalNone, hasImage: false)
        }

        #expect(rows.map(\.pageID) == list.items.map(\.pageID))
        #expect(rows.map(\.source) == list.items.map(\.source))
        #expect(rows.map(\.team) == merge.slots.map(\.searchType))
        #expect(Set(rows.map(\.team)) == [.lexical, .semantic])
    }

    @Test
    func aRowOfAListWithNoMergeIsLexical() {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1, 2, 3], fullText: nil, semantic: .timedOut, seed: 42, configuration: configuration)

        let rows = list.items.enumerated().map { index, item in
            Row(item: item, index: index, merge: list.merge, resultState: .lexicalNone, hasImage: false)
        }

        #expect(rows.map(\.team) == [.lexical, .lexical, .lexical])
    }

    // MARK: - Results data

    @Test
    func theResultsDataHasTheListAndTheDataOfTheMerge() throws {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1, 2, 3], fullText: nil, semantic: .results([101, 102, 103]), seed: 42, configuration: configuration)
        let merge = try #require(list.merge)
        let log = makeLog(list: list, searchIDs: WMFSemanticSearchInterleavedIDs(prefix: "prefix-id", fullText: nil, semantic: "semantic-id"))

        let actionData = try jsonObject(log.resultsActionData())

        #expect(actionData["list_id"] as? String == "list-1")
        #expect(actionData["query"] as? String == "how do bees fly")
        #expect(actionData["query_trunc"] as? Bool == false)
        #expect(actionData["seed"] as? String == "42")
        #expect(actionData["coin_flips"] as? String == merge.coinFlipsLog)
        #expect(actionData["interleave_state"] as? String == "full")
        #expect(actionData["generation"] as? Int == 7)
        #expect(actionData["merge_version"] as? Int == WMFSearchResultsInterleaver.mergeVersion)
        #expect(Set(actionData.keys) == ["list_id", "query", "query_trunc", "interleave_state", "generation", "merge_version", "coin_flips", "seed", "results"], "The search IDs are in each result")

        let results = try #require(actionData["results"] as? [[String: Any]])
        #expect(results.count == 4)
        #expect(results.allSatisfy { $0["position"] == nil }, "The order of the results is the order of the list")
        #expect(results.map { $0["page_id"] as? Int } == list.items.map(\.pageID))
        #expect(results.map { $0["team"] as? String } == merge.slots.map(\.searchType.rawValue))
        #expect(results.allSatisfy { $0["team_rank"] == nil })
    }

    @Test
    func aSemanticResultHasASnippetAndALexicalResultHasAnExtract() throws {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1], fullText: nil, semantic: .results([101]), seed: 42, configuration: configuration)
        let log = makeLog(list: list)

        let actionData = try jsonObject(log.resultsActionData())
        let results = try #require(actionData["results"] as? [[String: Any]])
        let lexical = try #require(results.first { $0["team"] as? String == "lexical" })
        let semantic = try #require(results.first { $0["team"] as? String == "semantic" })

        #expect(lexical["result_state"] as? String == "lex_extract")
        #expect(lexical["img"] as? Bool == false)
        #expect(lexical["section"] == nil)
        #expect(lexical["snippet"] == nil)
        #expect(lexical["extract"] as? String == "Bees are flying insects.")

        #expect(semantic["result_state"] as? String == "sem_snippet_section")
        #expect(semantic["img"] as? Bool == true)
        #expect(semantic["section"] as? String == "Flight")
        #expect(semantic["snippet"] as? String == "Bees fly with a fast stroke.")
        #expect(semantic["extract"] == nil)
    }

    @Test
    func eachResultHasTheStateOfTheListAndTheSearchIDOfItsRequest() throws {
        let searchIDs = WMFSemanticSearchInterleavedIDs(prefix: "prefix-id", fullText: "full-text-id", semantic: "semantic-id")
        let mergedList = WMFSemanticSearchInterleavedList.build(prefix: [1, 2, 3], fullText: nil, semantic: .results([101, 102, 103]), seed: 42, configuration: configuration)
        let fullTextList = WMFSemanticSearchInterleavedList.build(prefix: [], fullText: [5, 6], semantic: .failed, seed: 42, configuration: configuration)

        let mergedResults = try #require(try jsonObject(makeLog(list: mergedList, searchIDs: searchIDs).resultsActionData())["results"] as? [[String: Any]])
        let fullTextResults = try #require(try jsonObject(makeLog(list: fullTextList, searchIDs: searchIDs).resultsActionData())["results"] as? [[String: Any]])
        let lexical = try #require(mergedResults.first { $0["team"] as? String == "lexical" })
        let semantic = try #require(mergedResults.first { $0["team"] as? String == "semantic" })
        let fullText = try #require(fullTextResults.first)
        let resultsWithNoSemanticID = try #require(try jsonObject(makeLog(list: mergedList).resultsActionData())["results"] as? [[String: Any]])
        let semanticWithNoID = try #require(resultsWithNoSemanticID.first { $0["team"] as? String == "semantic" })

        #expect(mergedResults.allSatisfy { $0["interleave_state"] as? String == "full" })
        #expect(fullTextResults.allSatisfy { $0["interleave_state"] as? String == fullTextList.state.rawValue })

        #expect(lexical["search_id_pre"] as? String == "prefix-id")
        #expect(semanticWithNoID["search_id_sem"] as? String == "", "A request with no search ID sends an empty string, as Android does")
        #expect(lexical["search_id_ful"] == nil)
        #expect(lexical["search_id_sem"] == nil)

        #expect(semantic["search_id_sem"] as? String == "semantic-id")
        #expect(semantic["search_id_pre"] == nil)
        #expect(semantic["search_id_ful"] == nil)

        #expect(fullText["search_id_ful"] as? String == "full-text-id")
        #expect(fullText["search_id_pre"] == nil)
        #expect(fullText["search_id_sem"] == nil)
    }

    @Test
    func aListWithNoMergeHasTheFailureInItsStateAndNoSeed() throws {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1, 2], fullText: nil, semantic: .rateLimited, seed: 42, configuration: configuration)
        let log = makeLog(list: list)

        let actionData = try jsonObject(log.resultsActionData())

        #expect(actionData["semantic_failure"] == nil)
        #expect(actionData["seed"] == nil)
        #expect(actionData["coin_flips"] == nil)
        #expect(actionData["merge_version"] == nil)
        #expect(actionData["generation"] as? Int == 7, "The version of the remote settings does not depend on the merge")
        let results = try #require(actionData["results"] as? [[String: Any]])
        #expect(results.map { $0["team"] as? String } == ["lexical", "lexical"])
        #expect(results.map { $0["interleave_state"] as? String } == ["lexical_only_rate_limited", "lexical_only_rate_limited"])
    }

    @Test(arguments: [WMFSemanticSearchInterleaveState.none, .lexicalOnlyEmpty, .semanticOnlyError, .error])
    func theResultsDataOfAnEmptyListHasTheStateOfTheList(state: WMFSemanticSearchInterleaveState) throws {
        let log = WMFSemanticSearchInterleavedListLog(
            listID: "list-1",
            searchTerm: "how do bees fly",
            project: project,
            state: state,
            searchIDs: WMFSemanticSearchInterleavedIDs(prefix: nil, fullText: nil, semantic: nil),
            rows: [],
            merge: nil,
            generation: configuration.generation)

        let actionData = try jsonObject(log.resultsActionData())

        #expect(actionData["interleave_state"] as? String == state.rawValue)
        #expect((actionData["results"] as? [[String: Any]])?.isEmpty == true)
        #expect(actionData["generation"] as? Int == 7)
        #expect(Set(actionData.keys) == ["list_id", "query", "query_trunc", "interleave_state", "generation", "results"])
    }

    @Test
    func theResultsDataWritesBooleansAndNumbersAsJSONValues() throws {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1], fullText: nil, semantic: .failed, seed: 42, configuration: configuration)
        let log = makeLog(list: list)

        let actionData = try #require(log.resultsActionData())

        #expect(actionData.contains("\"img\":false"))
        #expect(actionData.contains("\"page_id\":1"))
        #expect(actionData.contains("\"generation\":7"))
        #expect(actionData.contains("\"query_trunc\":false"))
    }

    // MARK: - Click data

    @Test
    func theClickDataHasOneResultAndTheTimeSinceTheListGotOnScreen() throws {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1, 2, 3], fullText: nil, semantic: .results([101, 102, 103]), seed: 42, configuration: configuration)
        let merge = try #require(list.merge)
        let log = makeLog(list: list, searchIDs: WMFSemanticSearchInterleavedIDs(prefix: "prefix-id", fullText: nil, semantic: "semantic-id"))

        let actionData = try jsonObject(log.clickActionData(position: 2, millisecondsSinceRender: 1500))

        #expect(actionData["list_id"] as? String == "list-1")
        #expect(actionData["query"] as? String == "how do bees fly")
        #expect(actionData["query_trunc"] as? Bool == false)
        #expect(actionData["interleave_state"] as? String == "full")
        let searchIDKeys = actionData.keys.filter { $0.hasPrefix("search_id_") }
        switch list.items[1].source {
        case .lexicalPrefix:
            #expect(searchIDKeys == ["search_id_pre"])
            #expect(actionData["search_id_pre"] as? String == "prefix-id")
        case .semantic:
            #expect(searchIDKeys == ["search_id_sem"])
            #expect(actionData["search_id_sem"] as? String == "semantic-id")
        case .lexicalFullText:
            Issue.record("The list has no full text result")
        }
        #expect(actionData["page_id"] as? Int == list.items[1].pageID)
        #expect(actionData["team"] as? String == merge.slots[1].searchType.rawValue)
        #expect(actionData["team_rank"] == nil)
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

    // MARK: - Limits

    @Test
    func theResearchDataHasOnlyTheStartOfALongQuery() throws {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1], fullText: nil, semantic: .failed, seed: 42, configuration: configuration)
        let log = makeLog(list: list, searchTerm: String(repeating: "é", count: 300))

        let resultsData = try jsonObject(log.resultsActionData())
        let clickData = try jsonObject(log.clickActionData(position: 1, millisecondsSinceRender: 0))

        let expectedQuery = String(repeating: "é", count: 256)
        #expect(resultsData["query"] as? String == expectedQuery)
        #expect(resultsData["query_trunc"] as? Bool == true)
        #expect(clickData["query"] as? String == expectedQuery)
        #expect(clickData["query_trunc"] as? Bool == true)
    }

    @Test
    func theResearchDataHasOnlyTheStartOfALongSnippet() throws {
        let list = WMFSemanticSearchInterleavedList.build(prefix: [1], fullText: nil, semantic: .results([2]), seed: 42, configuration: configuration)
        let longSnippet = String(repeating: "é", count: 600)
        let log = makeLog(list: list, semanticSnippet: longSnippet)
        let position = try #require(list.items.firstIndex { $0.source == .semantic }) + 1

        let resultsData = try jsonObject(log.resultsActionData())
        let results = try #require(resultsData["results"] as? [[String: Any]])
        let clickData = try jsonObject(log.clickActionData(position: position, millisecondsSinceRender: 0))

        let expectedSnippet = String(repeating: "é", count: 500)
        #expect(results[position - 1]["snippet"] as? String == expectedSnippet)
        #expect(clickData["snippet"] as? String == expectedSnippet)
    }

    // MARK: - Helpers

    /// Lexical rows show the extract of the page summary and no thumbnail. Semantic rows show a section and a thumbnail.
    private func makeLog(list: WMFSemanticSearchInterleavedList.Result, searchIDs: WMFSemanticSearchInterleavedIDs = WMFSemanticSearchInterleavedIDs(prefix: "prefix-id", fullText: nil, semantic: nil), searchTerm: String = "how do bees fly", semanticSnippet: String = "Bees fly with a fast stroke.") -> WMFSemanticSearchInterleavedListLog {
        let rows = list.items.enumerated().map { index, item in
            switch item.source {
            case .lexicalPrefix, .lexicalFullText:
                return Row(item: item, index: index, merge: list.merge, resultState: .lexicalLoading, hasImage: false).withSummaryExtract("Bees are flying insects.")
            case .semantic:
                return Row(item: item, index: index, merge: list.merge, resultState: .semanticSnippetAndSection, hasImage: true, sectionTitle: "Flight", snippet: semanticSnippet)
            }
        }
        return WMFSemanticSearchInterleavedListLog(
            listID: "list-1",
            searchTerm: searchTerm,
            project: project,
            state: list.state,
            searchIDs: searchIDs,
            rows: rows,
            merge: list.merge,
            generation: configuration.generation
        )
    }

    private func jsonObject(_ string: String?) throws -> [String: Any] {
        let string = try #require(string)
        let object = try JSONSerialization.jsonObject(with: Data(string.utf8))
        return try #require(object as? [String: Any])
    }
}
