import XCTest
import WMFData
import WMFTestKitchen
import WMFComponents
@testable import Wikipedia

@MainActor
final class SearchInstrumentationInterleavedTests: XCTestCase {

    private var recorder: SearchEventRecorder!
    private var instrumentation: SearchInstrumentation!
    private var experimentState: InterleavedExperimentTestState?
    private let project = WMFProject.wikipedia(WMFLanguage(languageCode: "fr", languageVariantCode: nil))

    private static let experimentName = WMFSemanticSearchInterleavedDataController.experimentName
    private static let listID = "0f8fad5b-d9cb-469f-a165-70867728950e"
    private static let generation = 3
    /// A search ID from the response headers has 25 characters.
    private static let longSearchIDs = WMFSemanticSearchInterleavedIDs(
        prefix: String(repeating: "p", count: 25),
        fullText: String(repeating: "f", count: 25),
        semantic: String(repeating: "s", count: 25))

    override func setUp() async throws {
        try await super.setUp()
        experimentState = try await InterleavedExperimentTestState.enter(assignment: .treatment)
        recorder = SearchEventRecorder()
        instrumentation = recorder.makeInstrumentation()
        instrumentation.logSearchScreenImpression(source: .searchTab, project: project)
        recorder.removeAllEvents()
    }

    override func tearDown() async throws {
        try await experimentState?.leave()
        experimentState = nil
        instrumentation = nil
        recorder = nil
        try await super.tearDown()
    }

    // MARK: - Impression of the list

    func testListImpressionHasTheListAndNotTheValuesOfEachResult() throws {
        let list = makeList(prefix: [1, 2], fullText: nil, semantic: .results([11, 12]))

        instrumentation.logInterleavedListImpression(list: list, timeToDisplayMilliseconds: 432)

        XCTAssertEqual(list.rows.count, 4)
        XCTAssertEqual(recorder.events.count, 1)
        let event = try XCTUnwrap(recorder.events.first)
        XCTAssertEqual(event.action, "impression")
        XCTAssertNil(event.actionSubtype)
        XCTAssertEqual(event.elementId, "search_result")
        XCTAssertEqual(event.mediawikiData?.database, "frwiki")
        XCTAssertEqual(event.experimentData?.enrolled, Self.experimentName)
        XCTAssertEqual(event.experimentData?.assigned, "treatment")
        let context = try SearchEventRecorder.context(of: event)
        XCTAssertEqual(context["list_id"], Self.listID)
        XCTAssertNil(context["interleave_state"])
        XCTAssertNil(context["result_state"])
        XCTAssertNil(context["img"])
        XCTAssertEqual(context["search_id_pre"], "pre")
        XCTAssertNil(context["search_id_ful"])
        XCTAssertEqual(context["search_id_sem"], "sem")
    }

    func testImpressionOfALongListIsInTheLimit() throws {
        let list = makeList(prefix: Array(1...6), fullText: Array(7...10), semantic: .results(Array(11...20)), searchIDs: Self.longSearchIDs)
        XCTAssertEqual(list.rows.count, 10)

        instrumentation.logInterleavedListImpression(list: list, timeToDisplayMilliseconds: 432)

        let event = try XCTUnwrap(recorder.events.first)
        let context = try SearchEventRecorder.context(of: event)
        XCTAssertNil(context["result_state"])
        XCTAssertNil(context["img"])
        XCTAssertEqual(context["list_id"], Self.listID)
        XCTAssertNil(context["interleave_state"])
        XCTAssertEqual(context["search_id_pre"], Self.longSearchIDs.prefix)
        XCTAssertEqual(context["search_id_ful"], Self.longSearchIDs.fullText)
        XCTAssertEqual(context["search_id_sem"], Self.longSearchIDs.semantic)
        XCTAssertLessThanOrEqual(try XCTUnwrap(event.actionContext).count, SearchInstrumentation.actionContextLimit)
    }

    func testListImpressionSendsTheResearchEventWithTheWholeList() throws {
        let list = makeList(prefix: Array(1...6), fullText: Array(7...10), semantic: .results(Array(11...20)), searchIDs: Self.longSearchIDs)

        instrumentation.logInterleavedListImpression(list: list, timeToDisplayMilliseconds: 432)

        XCTAssertEqual(recorder.researchEvents.count, 1)
        let event = try XCTUnwrap(recorder.researchEvents.first)
        XCTAssertEqual(event.action, "results")
        XCTAssertEqual(event.source, "search_tab")
        XCTAssertEqual(event.sessionToken, try XCTUnwrap(instrumentation.instrument.funnel?.token))
        XCTAssertEqual(event.wikiID, "fr")
        XCTAssertEqual(event.searchType, "interleaved")
        XCTAssertEqual(event.numberOfResults, 10)
        XCTAssertEqual(event.timeToDisplayResults, 432)
        XCTAssertNil(event.position)
        let actionData = try SearchEventRecorder.actionData(of: event)
        XCTAssertEqual(actionData["list_id"] as? String, Self.listID)
        XCTAssertEqual(actionData.keys.sorted(), ["coin_flips", "generation", "interleave_state", "list_id", "merge_version", "query", "query_trunc", "results", "seed"])
        XCTAssertEqual(actionData["generation"] as? Int, Self.generation)
        XCTAssertEqual(actionData["merge_version"] as? Int, WMFSearchResultsInterleaver.mergeVersion)
        XCTAssertEqual(actionData["interleave_state"] as? String, "full")
        let results = try XCTUnwrap(actionData["results"] as? [[String: Any]])
        XCTAssertEqual(results.compactMap { $0["page_id"] as? Int }, list.rows.map(\.pageID))
        XCTAssertEqual(results.compactMap { $0["result_state"] as? String }, list.rows.map(\.resultState.rawValue))
        XCTAssertEqual(results.compactMap { $0["img"] as? Bool }, list.rows.map(\.hasImage))
    }

    func testImpressionOfAnEmptyListSendsTheTwoEvents() throws {
        let list = makeList(prefix: [], fullText: [], semantic: .results([]))

        instrumentation.logInterleavedListImpression(list: list, timeToDisplayMilliseconds: 432)

        let context = try SearchEventRecorder.context(of: try XCTUnwrap(recorder.events.first))
        XCTAssertNil(context["interleave_state"])
        XCTAssertNil(context["result_state"])
        XCTAssertEqual(recorder.researchEvents.map(\.action), ["results"])
        let actionData = try SearchEventRecorder.actionData(of: try XCTUnwrap(recorder.researchEvents.first))
        XCTAssertEqual(actionData["results"] as? [[String: String]], [])
        XCTAssertEqual(actionData["interleave_state"] as? String, "none")
        XCTAssertEqual(recorder.researchEvents.first?.numberOfResults, 0)
    }

    func testFailureOfTheTwoSearchesSendsOnlyTheResearchEventWithTheErrorState() throws {
        instrumentation.logInterleavedSearchFailure(searchTerm: "lune", project: .wikipedia(WMFLanguage(languageCode: "fr", languageVariantCode: nil)), generation: Self.generation)

        XCTAssertEqual(recorder.events.count, 0)
        XCTAssertEqual(recorder.researchEvents.map(\.action), ["results"])
        let event = try XCTUnwrap(recorder.researchEvents.first)
        XCTAssertEqual(event.wikiID, "fr")
        XCTAssertEqual(event.searchType, "interleaved")
        XCTAssertEqual(event.numberOfResults, 0)
        XCTAssertNil(event.timeToDisplayResults)
        let actionData = try SearchEventRecorder.actionData(of: event)
        XCTAssertEqual(actionData.keys.sorted(), ["generation", "interleave_state", "list_id", "query", "query_trunc", "results"])
        XCTAssertEqual(actionData["generation"] as? Int, Self.generation)
        XCTAssertEqual(actionData["interleave_state"] as? String, "error")
        XCTAssertEqual(actionData["query"] as? String, "lune")
        XCTAssertEqual(actionData["results"] as? [[String: String]], [])
        XCTAssertEqual((actionData["list_id"] as? String)?.isEmpty, false)
    }

    func testResearchEventHasWhereTheSearchOpenedFrom() {
        let sources: [(SearchResultsViewController.EventLoggingSource, String)] = [
            (.topOfFeed, "top_of_feed"),
            (.searchTab, "search_tab"),
            (.article, "article"),
            (.unknown, "unknown")
        ]

        for (source, _) in sources {
            instrumentation.logSearchScreenImpression(source: source, project: project)
            instrumentation.logInterleavedListImpression(list: makeList(), timeToDisplayMilliseconds: 432)
        }

        XCTAssertEqual(recorder.researchEvents.map(\.source), sources.map(\.1))
    }

    // MARK: - Tap on a result

    func testResultTapHasTheRowOfTheResult() throws {
        let list = makeList()
        let semanticPosition = try XCTUnwrap(list.rows.firstIndex { $0.source == .semantic }) + 1
        let fullTextPosition = try XCTUnwrap(list.rows.firstIndex { $0.source == .lexicalFullText }) + 1
        let prefixPosition = try XCTUnwrap(list.rows.firstIndex { $0.source == .lexicalPrefix }) + 1

        instrumentation.logInterleavedResultTap(list: list, position: semanticPosition, millisecondsSinceRender: 1500)
        instrumentation.logInterleavedResultTap(list: list, position: fullTextPosition, millisecondsSinceRender: 1500)
        instrumentation.logInterleavedResultTap(list: list, position: prefixPosition, millisecondsSinceRender: 1500)

        XCTAssertEqual(recorder.events.map(\.action), ["click", "click", "click"])
        XCTAssertEqual(recorder.events.map(\.elementId), ["search_result", "search_result", "search_result"])
        XCTAssertEqual(recorder.events.compactMap(\.actionSubtype), [])
        let contexts = try recorder.events.map { try SearchEventRecorder.context(of: $0) }
        XCTAssertEqual(contexts.map { $0["position"] }, [String(semanticPosition), String(fullTextPosition), String(prefixPosition)])
        XCTAssertEqual(contexts.map { $0["type"] }, ["SEMANTIC", "FULL_TEXT", "PREFIX"])
        XCTAssertEqual(contexts.compactMap { $0["team"] }, [])
        XCTAssertEqual(contexts.compactMap { $0["result_state"] }, [])
        XCTAssertEqual(contexts.compactMap { $0["img"] }, [])
        XCTAssertEqual(contexts.map { $0["list_id"] }, [Self.listID, Self.listID, Self.listID])
        XCTAssertEqual(contexts.compactMap { $0["interleave_state"] }, [])
        XCTAssertEqual(contexts.map { $0["search_id_pre"] }, ["pre", "pre", "pre"])
        XCTAssertEqual(contexts.map { $0["search_id_sem"] }, ["sem", "sem", "sem"])
    }

    func testResultTapSendsTheResearchEventWithTheTimeOnScreen() throws {
        let list = makeList()
        let position = try XCTUnwrap(list.rows.firstIndex { $0.source == .semantic }) + 1

        instrumentation.logInterleavedResultTap(list: list, position: position, millisecondsSinceRender: 1500)

        XCTAssertEqual(recorder.researchEvents.count, 1)
        let event = try XCTUnwrap(recorder.researchEvents.first)
        XCTAssertEqual(event.action, "click")
        XCTAssertEqual(event.position, position)
        XCTAssertEqual(event.searchType, "interleaved")
        XCTAssertEqual(event.sessionToken, try XCTUnwrap(instrumentation.instrument.funnel?.token))
        XCTAssertNil(event.numberOfResults)
        XCTAssertNil(event.timeToDisplayResults)
        let actionData = try SearchEventRecorder.actionData(of: event)
        XCTAssertEqual(actionData["list_id"] as? String, Self.listID)
        XCTAssertEqual(actionData["ms_since_render"] as? Int, 1500)
        XCTAssertEqual(actionData["page_id"] as? Int, list.rows[position - 1].pageID)
        XCTAssertEqual(actionData["team"] as? String, "semantic")
        XCTAssertEqual(actionData["interleave_state"] as? String, "full")
        XCTAssertEqual(actionData["search_id_sem"] as? String, "sem")
        XCTAssertNil(actionData["search_id_pre"], "The click has only the search ID of the request that gave the result")
        XCTAssertNil(actionData["generation"], "The results event of the list has the two versions")
        XCTAssertNil(actionData["merge_version"])
    }

    func testLexicalExtractLoadedSendsOnlyTheResearchEvent() throws {
        let loadingList = makeList(lexicalResultState: .lexicalLoading)
        let index = try XCTUnwrap(loadingList.rows.firstIndex { $0.source == .lexicalPrefix })
        let list = loadingList.withSummaryExtract("La Lune est un astre.", atRow: index)

        instrumentation.logInterleavedLexicalExtractLoaded(list: list, atRow: index)

        XCTAssertTrue(recorder.events.isEmpty)
        XCTAssertEqual(recorder.researchEvents.count, 1)
        let event = try XCTUnwrap(recorder.researchEvents.first)
        XCTAssertEqual(event.action, "lexical_extract_loaded")
        XCTAssertEqual(event.source, "search_tab")
        XCTAssertEqual(event.wikiID, "fr")
        XCTAssertEqual(event.searchType, "interleaved")
        XCTAssertNil(event.position)
        XCTAssertNil(event.numberOfResults)
        let actionData = try SearchEventRecorder.actionData(of: event)
        XCTAssertEqual(actionData.keys.sorted(), ["extract", "list_id", "page_id"])
        XCTAssertEqual(actionData["list_id"] as? String, Self.listID)
        XCTAssertEqual(actionData["page_id"] as? Int, list.rows[index].pageID)
        XCTAssertEqual(actionData["extract"] as? String, "La Lune est un astre.")
    }

    func testRowWithNoExtractSendsNoLexicalExtractLoadedEvent() throws {
        let loadingList = makeList(lexicalResultState: .lexicalLoading)
        let lexicalIndex = try XCTUnwrap(loadingList.rows.firstIndex { $0.source == .lexicalPrefix })
        let semanticIndex = try XCTUnwrap(loadingList.rows.firstIndex { $0.source == .semantic })

        instrumentation.logInterleavedLexicalExtractLoaded(list: loadingList, atRow: lexicalIndex)
        instrumentation.logInterleavedLexicalExtractLoaded(list: loadingList.withSummaryExtract(nil, atRow: lexicalIndex), atRow: lexicalIndex)
        instrumentation.logInterleavedLexicalExtractLoaded(list: loadingList, atRow: semanticIndex)

        XCTAssertTrue(recorder.researchEvents.isEmpty)
    }

    func testResultTapFromTheMenuHasTheActionOfTheMenu() throws {
        let list = makeList()

        instrumentation.logInterleavedResultTap(list: list, position: 1, millisecondsSinceRender: 1500, menuAction: .open)
        instrumentation.logInterleavedResultTap(list: list, position: 2, millisecondsSinceRender: 1500, menuAction: .openInNewTab)
        instrumentation.logInterleavedResultTap(list: list, position: 3, millisecondsSinceRender: 1500, menuAction: .openInBackgroundTab)

        XCTAssertEqual(recorder.events.map(\.action), ["click", "click", "click"])
        XCTAssertEqual(recorder.events.map(\.actionSubtype), ["feature_menu_open", "feature_menu_new_tab", "feature_menu_background_tab"])
        XCTAssertEqual(recorder.events.map(\.elementId), ["search_result", "search_result", "search_result"])
        XCTAssertEqual(recorder.researchEvents.map(\.action), ["click", "click", "click"])
        XCTAssertEqual(recorder.researchEvents.map(\.position), [1, 2, 3])
    }

    func testResultTapKeepsTwoSearchIDs() throws {
        let searchIDs = WMFSemanticSearchInterleavedIDs(prefix: Self.longSearchIDs.prefix, fullText: nil, semantic: Self.longSearchIDs.semantic)
        let list = makeList(prefix: Array(1...10), fullText: nil, semantic: .results(Array(11...20)), searchIDs: searchIDs)

        for position in 1...list.rows.count {
            instrumentation.logInterleavedResultTap(list: list, position: position, millisecondsSinceRender: 1500)
        }

        XCTAssertEqual(recorder.events.count, 10)
        for event in recorder.events {
            let context = try SearchEventRecorder.context(of: event)
            XCTAssertEqual(context["search_id_pre"], searchIDs.prefix)
            XCTAssertEqual(context["search_id_sem"], searchIDs.semantic)
            XCTAssertLessThanOrEqual(try XCTUnwrap(event.actionContext).count, SearchInstrumentation.actionContextLimit)
        }
    }

    func testResultTapKeepsThreeSearchIDs() throws {
        let list = makeList(prefix: Array(1...6), fullText: Array(7...10), semantic: .results(Array(11...20)), searchIDs: Self.longSearchIDs)

        for position in 1...list.rows.count {
            instrumentation.logInterleavedResultTap(list: list, position: position, millisecondsSinceRender: 1500)
        }

        XCTAssertEqual(recorder.events.count, list.rows.count)
        for event in recorder.events {
            let context = try SearchEventRecorder.context(of: event)
            XCTAssertEqual(context["search_id_pre"], Self.longSearchIDs.prefix)
            XCTAssertEqual(context["search_id_ful"], Self.longSearchIDs.fullText)
            XCTAssertEqual(context["search_id_sem"], Self.longSearchIDs.semantic)
            XCTAssertEqual(context["list_id"], Self.listID)
            XCTAssertNil(context["team"])
            XCTAssertNil(context["interleave_state"])
            XCTAssertNotNil(context["type"])
            XCTAssertNil(context["result_state"])
            XCTAssertNil(context["img"])
            XCTAssertLessThanOrEqual(try XCTUnwrap(event.actionContext).count, SearchInstrumentation.actionContextLimit)
        }
    }

    func testResultTapOutsideTheListSendsNothing() {
        let list = makeList()

        instrumentation.logInterleavedResultTap(list: list, position: list.rows.count + 1, millisecondsSinceRender: 1500)
        instrumentation.logInterleavedResultTap(list: list, position: 0, millisecondsSinceRender: 1500)

        XCTAssertTrue(recorder.events.isEmpty)
        XCTAssertTrue(recorder.researchEvents.isEmpty)
    }

    // MARK: - Feedback and menu

    func testResultFeedbackHasTheScoreAndTheRow() throws {
        let list = makeList()
        let position = try XCTUnwrap(list.rows.firstIndex { $0.source == .semantic }) + 1

        instrumentation.logInterleavedResultFeedback(list: list, position: position, rating: .positive)
        instrumentation.logInterleavedResultFeedback(list: list, position: position, rating: .negative)
        instrumentation.logInterleavedResultFeedback(list: list, position: list.rows.count + 1, rating: .positive)

        XCTAssertEqual(recorder.events.map(\.action), ["click", "click"])
        XCTAssertEqual(recorder.events.map(\.actionSubtype), ["search_feedback", "search_feedback"])
        XCTAssertEqual(recorder.events.map(\.elementId), ["feedback_submit", "feedback_submit"])
        let contexts = try recorder.events.map { try SearchEventRecorder.context(of: $0) }
        XCTAssertEqual(contexts.map { $0["score"] }, ["1", "0"])
        XCTAssertEqual(contexts.map { $0["position"] }, [String(position), String(position)])
        XCTAssertEqual(contexts.map { $0["type"] }, ["SEMANTIC", "SEMANTIC"])
        XCTAssertEqual(contexts.map { $0["list_id"] }, [Self.listID, Self.listID])
        XCTAssertEqual(contexts.compactMap { $0["team"] }, [])
        XCTAssertEqual(contexts.compactMap { $0["interleave_state"] }, [])
        XCTAssertEqual(contexts.compactMap { $0["result_state"] }, [])
        XCTAssertEqual(contexts.compactMap { $0["img"] }, [])
        XCTAssertTrue(recorder.researchEvents.isEmpty)
    }

    func testResultFeedbackWithThreeSearchIDsIsNotLongerThanTheLimit() throws {
        let list = makeList(prefix: Array(1...6), fullText: Array(7...10), semantic: .results(Array(11...20)), searchIDs: Self.longSearchIDs)

        for position in 1...list.rows.count {
            instrumentation.logInterleavedResultFeedback(list: list, position: position, rating: .negative)
        }

        XCTAssertEqual(recorder.events.count, list.rows.count)
        for event in recorder.events {
            let context = try SearchEventRecorder.context(of: event)
            XCTAssertEqual(context["list_id"], Self.listID)
            XCTAssertEqual(context["score"], "0")
            XCTAssertLessThanOrEqual(try XCTUnwrap(event.actionContext).count, SearchInstrumentation.actionContextLimit)
        }
    }

    func testMenuItemsSendAnEventOnlyInTheExperiment() {
        instrumentation.logResultMenuTap(.save)
        instrumentation.logResultMenuTap(.unsave)
        instrumentation.logResultMenuTap(.share)

        XCTAssertEqual(recorder.events.map(\.action), ["click", "click", "click"])
        XCTAssertEqual(recorder.events.map(\.actionSubtype), ["feature_menu", "feature_menu", "feature_menu"])
        XCTAssertEqual(recorder.events.map(\.elementId), ["article_save", "article_unsave", "article_share"])

        recorder.removeAllEvents()
        WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = nil
        instrumentation.logResultMenuTap(.save)

        XCTAssertTrue(recorder.events.isEmpty)
    }

    // MARK: - Exposure

    func testExposureHasNoInstrumentAndTheWikiOfTheSearch() throws {
        instrumentation.logInterleavedExperimentExposure(project: project)

        XCTAssertEqual(recorder.events.count, 1)
        let event = try XCTUnwrap(recorder.events.first)
        XCTAssertEqual(event.action, "experiment_exposure")
        XCTAssertNil(event.instrumentName)
        XCTAssertNil(event.funnelName)
        XCTAssertNil(event.actionSource)
        XCTAssertEqual(event.experimentData?.enrolled, Self.experimentName)
        XCTAssertEqual(event.experimentData?.assigned, "treatment")
        XCTAssertEqual(event.mediawikiData?.database, "frwiki")
    }

    func testControlArmSendsTheExposureToo() throws {
        WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .control

        instrumentation.logInterleavedExperimentExposure(project: project)

        XCTAssertEqual(recorder.events.map(\.experimentData?.assigned), ["control"])
    }

    func testExposureGoesOutOneTimeForEachOpeningOfTheSearch() {
        instrumentation.logInterleavedExperimentExposure(project: project)
        instrumentation.logInterleavedExperimentExposure(project: project)
        XCTAssertEqual(recorder.events.map(\.action), ["experiment_exposure"])

        instrumentation.logSearchScreenImpression(source: .searchTab, project: project)
        instrumentation.logInterleavedExperimentExposure(project: project)

        XCTAssertEqual(recorder.events.map(\.action), ["experiment_exposure", "impression", "experiment_exposure"])
    }

    func testExposureCountsTowardTheMaximumOfTheInstall() {
        let dataController = WMFSemanticSearchInterleavedDataController.shared
        XCTAssertEqual(WMFSemanticSearchInterleavedDataController.maximumExposureCount, 3)

        for _ in 1...3 {
            XCTAssertTrue(dataController.shouldSendExposure(languageCode: "fr"))
            instrumentation.logSearchScreenImpression(source: .searchTab, project: project)
            instrumentation.logInterleavedExperimentExposure(project: project)
        }

        XCTAssertFalse(dataController.shouldSendExposure(languageCode: "fr"))
    }

    func testExposureNeedsAnArm() {
        WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = nil

        instrumentation.logInterleavedExperimentExposure(project: project)

        XCTAssertTrue(recorder.events.isEmpty)
        XCTAssertTrue(WMFSemanticSearchInterleavedDataController.shared.isEligible(languageCode: "fr"))
    }

    // MARK: - Events that change in the experiment

    func testSearchFromARecentSearchNamesTheElementOnlyInTheExperiment() {
        instrumentation.logSearchInit(searchTerm: "lune", project: project, origin: .recentSearch)
        instrumentation.logSearchInit(searchTerm: "lune", project: project, origin: .typed)
        instrumentation.logSearchInit(searchTerm: "lune", project: project, origin: .voice)
        WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = nil
        instrumentation.logSearchInit(searchTerm: "lune", project: project, origin: .recentSearch)

        XCTAssertEqual(recorder.events.map(\.action), ["init", "init", "init", "init"])
        XCTAssertEqual(recorder.events.map(\.actionSubtype), ["recent_search", nil, "voice", "recent_search"])
        XCTAssertEqual(recorder.events.map(\.elementId), ["search_result", nil, nil, nil])
    }

    func testControlArmSendsTheLexicalEventsWithNoSubtypeAndTheRowOnScreen() throws {
        WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .control
        let searchIDs = SearchInstrumentation.LexicalSearchIDs(prefix: "pre", fullText: "ful")

        instrumentation.logLexicalResultsImpression(searchIDs: searchIDs)
        instrumentation.logLexicalResultTap(responsePosition: 3, listPosition: 13, type: .full, searchIDs: searchIDs)
        instrumentation.logLexicalResultTap(responsePosition: 1, listPosition: 1, type: .prefix, searchIDs: searchIDs, menuAction: .open)
        instrumentation.logLexicalResultTap(responsePosition: 2, listPosition: 2, type: .prefix, searchIDs: searchIDs, menuAction: .openInNewTab)

        XCTAssertEqual(recorder.events.map(\.action), ["impression", "click", "click", "click"])
        XCTAssertEqual(recorder.events.map(\.actionSubtype), [nil, nil, "feature_menu_open", "feature_menu_new_tab"])
        XCTAssertEqual(recorder.events.map(\.elementId), ["search_result", "search_result", "search_result", "search_result"])
        XCTAssertEqual(recorder.events.map(\.experimentData?.assigned), ["control", "control", "control", "control"])
        let contexts = try recorder.events.dropFirst().map { try SearchEventRecorder.context(of: $0) }
        XCTAssertEqual(contexts.map { $0["position"] }, ["13", "1", "2"])
        XCTAssertEqual(contexts.map { $0["type"] }, ["FULL_TEXT", "PREFIX", "PREFIX"])
        XCTAssertTrue(recorder.researchEvents.isEmpty)
    }

    func testInstallOutsideTheExperimentSendsNothingForTheMenuOfALexicalResult() throws {
        WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = nil
        let searchIDs = SearchInstrumentation.LexicalSearchIDs(prefix: "pre", fullText: "ful")

        instrumentation.logLexicalResultTap(responsePosition: 3, listPosition: 13, type: .full, searchIDs: searchIDs, menuAction: .open)
        XCTAssertTrue(recorder.events.isEmpty)

        instrumentation.logLexicalResultTap(responsePosition: 3, listPosition: 13, type: .full, searchIDs: searchIDs)
        let event = try XCTUnwrap(recorder.events.first)
        XCTAssertEqual(event.actionSubtype, "lexical_result")
        XCTAssertEqual(try SearchEventRecorder.context(of: event)["position"], "3")
    }

    func testEventsCarryTheExperimentOnlyWithAnAppLanguageOfTheExperiment() throws {
        instrumentation.logSearchInit(searchTerm: "lune", project: project)
        XCTAssertTrue(instrumentation.isInInterleavedExperiment)

        experimentState?.setAppLanguages(["en"])
        instrumentation.logSearchInit(searchTerm: "lune", project: project)

        XCTAssertFalse(instrumentation.isInInterleavedExperiment)
        XCTAssertEqual(recorder.events.first?.experimentData?.enrolled, Self.experimentName)
        XCTAssertNotEqual(recorder.events.last?.experimentData?.enrolled, Self.experimentName)
    }

    func testDisabledInstrumentationSendsNothing() {
        let editorSearch = recorder.makeInstrumentation(isEnabled: false)
        let list = makeList()

        editorSearch.logSearchScreenImpression(source: .editor, project: project)
        editorSearch.logInterleavedExperimentExposure(project: project)
        editorSearch.logInterleavedListImpression(list: list, timeToDisplayMilliseconds: 432)
        editorSearch.logInterleavedResultTap(list: list, position: 1, millisecondsSinceRender: 1500)
        editorSearch.logInterleavedResultFeedback(list: list, position: 1, rating: .positive)
        editorSearch.logInterleavedLexicalExtractLoaded(list: list, atRow: 0)
        editorSearch.logResultMenuTap(.share)

        XCTAssertTrue(recorder.events.isEmpty)
        XCTAssertTrue(recorder.researchEvents.isEmpty)
        XCTAssertTrue(WMFSemanticSearchInterleavedDataController.shared.shouldSendExposure(languageCode: "fr"))
    }

    // MARK: - Limit of the action context

    func testFittedDropsTheKeysOnlyWhenTheContextIsTooLong() {
        let short: [String: Any] = ["list_id": Self.listID, "img": "true,false"]
        let long: [String: Any] = ["list_id": Self.listID, "img": String(repeating: "false,", count: 60)]

        XCTAssertEqual(SearchInstrumentation.serializedLength(of: ["a": 1]), #"{"a":"1","time_spent_ms":"9999999999"}"#.count)
        XCTAssertEqual(SearchInstrumentation.fitted(short, droppingWhenTooLong: ["img"]).keys.sorted(), ["img", "list_id"])
        XCTAssertEqual(SearchInstrumentation.fitted(long, droppingWhenTooLong: ["img"]).keys.sorted(), ["list_id"])
    }

    // MARK: - Helpers

    /// A list like the one the search screen builds: lexical rows with no image, semantic rows with a
    /// passage, a section and an image.
    /// - Parameter lexicalResultState: The default is a lexical row that shows no extract and no description.
    private func makeList(
        prefix: [Int] = [1, 2, 3],
        fullText: [Int]? = [4, 5],
        semantic: WMFSemanticSearchInterleavedList.SemanticResponse = .results([11, 12, 13]),
        searchIDs: WMFSemanticSearchInterleavedIDs = WMFSemanticSearchInterleavedIDs(prefix: "pre", fullText: nil, semantic: "sem"),
        lexicalResultState: WMFSemanticSearchInterleavedResultState = .lexicalNone
    ) -> WMFSemanticSearchInterleavedListLog {
        let list = WMFSemanticSearchInterleavedList.build(prefix: prefix, fullText: fullText, semantic: semantic, seed: 7)
        let rows = list.items.enumerated().map { index, item in
            switch item.source {
            case .lexicalPrefix, .lexicalFullText:
                return WMFSemanticSearchInterleavedListLog.Row(item: item, index: index, merge: list.merge, resultState: lexicalResultState, hasImage: false)
            case .semantic:
                return WMFSemanticSearchInterleavedListLog.Row(item: item, index: index, merge: list.merge, resultState: .semanticSnippetAndSection, hasImage: true, sectionTitle: "Histoire", snippet: "Un passage sur la lune.")
            }
        }
        return WMFSemanticSearchInterleavedListLog(
            listID: Self.listID,
            searchTerm: "lune",
            project: project,
            state: list.state,
            searchIDs: searchIDs,
            rows: rows,
            merge: list.merge,
            generation: Self.generation)
    }
}
