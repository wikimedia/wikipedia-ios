import XCTest
import WMF
import WMFComponents
import WMFData
import WMFTestKitchen
@testable import Wikipedia

/// The search screen makes the rows that the events of the interleaved list report, and decides
/// when the exposure of the experiment goes out.
@MainActor
final class SearchResultsInterleavedLoggingTests: XCTestCase {

    private var recorder: SearchEventRecorder!
    private var experimentState: InterleavedExperimentTestState?
    private var dataStore: MWKDataStore!
    private var viewController: SearchResultsViewController!

    private let frenchSiteURL = URL(string: "https://fr.wikipedia.org")!
    private let englishSiteURL = URL(string: "https://en.wikipedia.org")!
    private let thumbnailURL = URL(string: "https://upload.wikimedia.org/thumbnail.jpg")!
    private let frenchProject = WMFProject.wikipedia(WMFLanguage(languageCode: "fr", languageVariantCode: nil))

    override func setUp() async throws {
        try await super.setUp()
        experimentState = try await InterleavedExperimentTestState.enter(assignment: .treatment)
        recorder = SearchEventRecorder()
        dataStore = await withCheckedContinuation { continuation in
            MWKDataStore.createTemporaryDataStore { dataStore in
                continuation.resume(returning: dataStore)
            }
        }
        viewController = makeViewController(source: .searchTab)
        viewController.instrumentation.logSearchScreenImpression(source: .searchTab, project: frenchProject)
        recorder.removeAllEvents()
    }

    override func tearDown() async throws {
        viewController = nil
        // The data store is nil when `setUp` fails before it makes one.
        dataStore?.removeFolderAtBasePath()
        dataStore = nil
        try await experimentState?.leave()
        experimentState = nil
        recorder = nil
        try await super.tearDown()
    }

    // MARK: - Rows of the list

    func testListOnScreenKeepsWhatEachCardShows() throws {
        let outcome = makeOutcome()

        viewController.displayInterleavedSearchResults(outcome, searchTerm: "lune", siteURL: frenchSiteURL, searchStart: .now)

        let list = try XCTUnwrap(viewController.displayedInterleavedList?.log)
        XCTAssertEqual(list.searchTerm, "lune")
        XCTAssertEqual(list.project, frenchProject)
        XCTAssertEqual(list.state, .full)
        XCTAssertEqual(list.searchIDs, outcome.searchIDs)
        XCTAssertEqual(list.rows.map(\.pageID), outcome.items.map(\.pageID))

        let rows = rowsByPageID(of: list)
        XCTAssertEqual(rows[1]?.resultState, .lexicalLoading, "The page summary of the card did not answer yet")
        XCTAssertEqual(rows[1]?.resultStateWithNoExtract, .lexicalDescriptionOnly)
        XCTAssertEqual(rows[1]?.hasImage, true)
        XCTAssertEqual(rows[1]?.team, .lexical)
        XCTAssertNil(rows[1]?.sectionTitle)
        XCTAssertNil(rows[1]?.snippet)
        XCTAssertNil(rows[1]?.extract)
        XCTAssertEqual(rows[2]?.resultState, .lexicalLoading)
        XCTAssertEqual(rows[2]?.resultStateWithNoExtract, .lexicalDescriptionOnly)
        XCTAssertEqual(rows[2]?.hasImage, false)
        XCTAssertEqual(rows[11]?.resultState, .semanticSnippetAndSection)
        XCTAssertEqual(rows[11]?.hasImage, true)
        XCTAssertEqual(rows[11]?.team, .semantic)
        XCTAssertEqual(rows[11]?.sectionTitle, "Histoire")
        XCTAssertEqual(rows[11]?.snippet, "Un passage sur la lune.")
        XCTAssertNil(rows[11]?.extract)
        XCTAssertEqual(rows[12]?.resultState, .semanticSnippetOnly)
        XCTAssertEqual(rows[12]?.hasImage, false)
        XCTAssertNil(rows[12]?.sectionTitle)
        XCTAssertNil(rows[11]?.resultStateWithNoExtract)
    }

    func testLexicalResultWithNoTextIsLexNone() throws {
        let outcome = makeOutcome(lexicalResults: [
            1: makeLexicalResult(pageID: 1, title: "Lune"),
            2: makeLexicalResult(pageID: 2, title: "Lunette", description: "")
        ])

        viewController.displayInterleavedSearchResults(outcome, searchTerm: "lune", siteURL: frenchSiteURL, searchStart: .now)

        let rows = rowsByPageID(of: try XCTUnwrap(viewController.displayedInterleavedList?.log))
        XCTAssertEqual(rows[1]?.resultStateWithNoExtract, .lexicalNone)
        XCTAssertEqual(rows[2]?.resultStateWithNoExtract, .lexicalNone)
    }

    func testRedirectWithNoStartOfTheArticleIsLexNone() throws {
        let outcome = makeOutcome(
            lexicalResults: [
                1: makeLexicalResult(pageID: 1, title: "Chat", description: "mammifère"),
                2: makeLexicalResult(pageID: 2, title: "Chien", description: "mammifère")
            ],
            redirectMappings: [MWKSearchRedirectMapping(fromTitle: "Félin", toTitle: "Chat")])

        viewController.displayInterleavedSearchResults(outcome, searchTerm: "félin", siteURL: frenchSiteURL, searchStart: .now)

        let rows = rowsByPageID(of: try XCTUnwrap(viewController.displayedInterleavedList?.log))
        XCTAssertEqual(rows[1]?.resultStateWithNoExtract, .lexicalNone)
        XCTAssertEqual(rows[2]?.resultStateWithNoExtract, .lexicalDescriptionOnly)
    }

    func testItemWithNoResultHasNoRowAndTheNextRowsKeepTheirTeam() throws {
        let outcome = makeOutcome(
            prefix: [1, 2, 3],
            lexicalResults: [
                1: makeLexicalResult(pageID: 1, title: "Lune", extract: "La Lune est un astre."),
                3: makeLexicalResult(pageID: 3, title: "Lunaison", extract: "La lunaison est une durée.")
            ])

        viewController.displayInterleavedSearchResults(outcome, searchTerm: "lune", siteURL: frenchSiteURL, searchStart: .now)

        let list = try XCTUnwrap(viewController.displayedInterleavedList?.log)
        XCTAssertEqual(outcome.items.count, 5)
        XCTAssertEqual(list.rows.map(\.pageID), outcome.items.map(\.pageID).filter { $0 != 2 })
        let rows = rowsByPageID(of: list)
        XCTAssertEqual(rows[1]?.team, .lexical)
        XCTAssertEqual(rows[3]?.team, .lexical, "The row keeps the index of its item in the merge")
        XCTAssertEqual(rows[11]?.team, .semantic)
        XCTAssertEqual(rows[12]?.team, .semantic)
    }

    func testListWithNoAnswerOfTheSemanticRequestKeepsTheFailureInItsState() throws {
        let outcome = makeOutcome(semantic: .timedOut)

        viewController.displayInterleavedSearchResults(outcome, searchTerm: "lune", siteURL: frenchSiteURL, searchStart: .now)

        let list = try XCTUnwrap(viewController.displayedInterleavedList?.log)
        XCTAssertEqual(list.state, .lexicalOnlyTimeout)
        XCTAssertEqual(list.rows.map(\.pageID), [1, 2])
        XCTAssertEqual(list.rows.map(\.team), [.lexical, .lexical])
    }

    // MARK: - Events of the list

    func testListOnScreenSendsTheImpressionAndTheResearchEvent() throws {
        viewController.displayInterleavedSearchResults(makeOutcome(), searchTerm: "lune", siteURL: frenchSiteURL, searchStart: .now)

        let list = try XCTUnwrap(viewController.displayedInterleavedList?.log)
        XCTAssertEqual(recorder.events.map(\.action), ["impression"])
        let context = try SearchEventRecorder.context(of: try XCTUnwrap(recorder.events.first))
        XCTAssertEqual(context["list_id"], list.listID)
        XCTAssertNil(context["interleave_state"])

        XCTAssertEqual(recorder.researchEvents.map(\.action), ["results"])
        let researchEvent = try XCTUnwrap(recorder.researchEvents.first)
        XCTAssertEqual(researchEvent.numberOfResults, 4)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(researchEvent.timeToDisplayResults), 0)
        let actionData = try SearchEventRecorder.actionData(of: researchEvent)
        XCTAssertEqual(actionData["list_id"] as? String, list.listID)
        XCTAssertEqual(actionData["query"] as? String, "lune")
    }

    func testEachListOnScreenHasItsOwnListID() throws {
        viewController.displayInterleavedSearchResults(makeOutcome(), searchTerm: "lune", siteURL: frenchSiteURL, searchStart: .now)
        let firstListID = try XCTUnwrap(viewController.displayedInterleavedList?.log.listID)

        viewController.displayInterleavedSearchResults(makeOutcome(), searchTerm: "lune", siteURL: frenchSiteURL, searchStart: .now)
        let secondListID = try XCTUnwrap(viewController.displayedInterleavedList?.log.listID)

        XCTAssertNotEqual(firstListID, secondListID)
        XCTAssertEqual(recorder.events.map(\.action), ["impression", "impression"])
    }

    func testOpeningARowSendsTheClickOfTheInterleavedList() throws {
        viewController.displayInterleavedSearchResults(makeOutcome(), searchTerm: "lune", siteURL: frenchSiteURL, searchStart: .now)
        let list = try XCTUnwrap(viewController.displayedInterleavedList?.log)
        recorder.removeAllEvents()
        let row = try makeRow(title: "Lune")

        viewController.logResultOpen(row, at: 1)
        viewController.logResultOpen(row, at: 2, menuAction: .open)
        viewController.logResultOpen(row, at: 3, menuAction: .openInNewTab)

        XCTAssertEqual(recorder.events.map(\.action), ["click", "click", "click"])
        XCTAssertEqual(recorder.events.map(\.elementId), ["search_result", "search_result", "search_result"])
        XCTAssertEqual(recorder.events.map(\.actionSubtype), [nil, "feature_menu_open", "feature_menu_new_tab"])
        let contexts = try recorder.events.map { try SearchEventRecorder.context(of: $0) }
        XCTAssertEqual(contexts.map { $0["position"] }, ["2", "3", "4"])
        XCTAssertEqual(contexts.map { $0["list_id"] }, [list.listID, list.listID, list.listID])
        XCTAssertEqual(contexts.compactMap { $0["team"] }, [])

        XCTAssertEqual(recorder.researchEvents.map(\.action), ["click", "click", "click"])
        XCTAssertEqual(recorder.researchEvents.map(\.position), [2, 3, 4])
        let actionData = try SearchEventRecorder.actionData(of: try XCTUnwrap(recorder.researchEvents.first))
        XCTAssertEqual(actionData["list_id"] as? String, list.listID)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(actionData["ms_since_render"] as? Int), 0)
    }

    func testClickBeforeThePageSummaryAnswersIsLexLoading() throws {
        viewController.displayInterleavedSearchResults(makeOutcome(semantic: .timedOut), searchTerm: "lune", siteURL: frenchSiteURL, searchStart: .now)
        let resultsData = try SearchEventRecorder.actionData(of: try XCTUnwrap(recorder.researchEvents.first))
        let results = try XCTUnwrap(resultsData["results"] as? [[String: Any]])
        XCTAssertEqual(results.map { $0["result_state"] as? String }, ["lex_loading", "lex_loading"])
        recorder.removeAllEvents()

        viewController.logResultOpen(try makeRow(title: "Lune"), at: 0)

        let clickData = try SearchEventRecorder.actionData(of: try XCTUnwrap(recorder.researchEvents.first))
        XCTAssertEqual(clickData["result_state"] as? String, "lex_loading")
        XCTAssertNil(clickData["snippet"])
        XCTAssertNil(clickData["extract"])
        XCTAssertEqual(clickData["search_id_pre"] as? String, "pre")
    }

    func testSummaryExtractOfACardSendsTheExtractLoadedEvent() throws {
        viewController.displayInterleavedSearchResults(makeOutcome(semantic: .timedOut), searchTerm: "lune", siteURL: frenchSiteURL, searchStart: .now)
        let list = try XCTUnwrap(viewController.displayedInterleavedList?.log)
        recorder.removeAllEvents()

        viewController.logSummaryExtractLoaded("La Lune est un astre.", at: 0)

        XCTAssertTrue(recorder.events.isEmpty, "Only the research stream has the event")
        XCTAssertEqual(recorder.researchEvents.map(\.action), ["lexical_extract_loaded"])
        let actionData = try SearchEventRecorder.actionData(of: try XCTUnwrap(recorder.researchEvents.first))
        XCTAssertEqual(actionData["list_id"] as? String, list.listID)
        XCTAssertEqual(actionData["page_id"] as? Int, 1)
        XCTAssertEqual(actionData["extract"] as? String, "La Lune est un astre.")
    }

    func testSummaryExtractWithNoListOnScreenSendsNothing() {
        viewController.logSummaryExtractLoaded("La Lune est un astre.", at: 0)

        XCTAssertTrue(recorder.researchEvents.isEmpty)
    }

    func testListLogOfAClickTakesTheStateOfThePageSummary() throws {
        viewController.displayInterleavedSearchResults(makeOutcome(semantic: .timedOut), searchTerm: "lune", siteURL: frenchSiteURL, searchStart: .now)
        let list = try XCTUnwrap(viewController.displayedInterleavedList?.log)

        let loading = SearchResultsViewController.listLog(list, atRow: 0, summaryExtractState: .loading)
        XCTAssertEqual(loading.rows.map(\.resultState), [.lexicalLoading, .lexicalLoading])

        let withExtract = SearchResultsViewController.listLog(list, atRow: 0, summaryExtractState: .loaded("La Lune est un astre."))
        XCTAssertEqual(withExtract.rows.map(\.resultState), [.lexicalExtract, .lexicalLoading], "Only the row of the click changes")
        XCTAssertEqual(withExtract.rows[0].extract, "La Lune est un astre.")
        XCTAssertNil(withExtract.rows[0].snippet)

        let withNoExtract = SearchResultsViewController.listLog(list, atRow: 0, summaryExtractState: .loaded(nil))
        XCTAssertEqual(withNoExtract.rows[0].resultState, .lexicalDescriptionOnly)
        XCTAssertNil(withNoExtract.rows[0].extract)
    }

    func testOpeningARowWithNoListOnScreenSendsNothing() throws {
        viewController.logResultOpen(try makeRow(title: "Lune"), at: 0)

        XCTAssertTrue(recorder.events.isEmpty)
        XCTAssertTrue(recorder.researchEvents.isEmpty)
    }

    func testRatingARowSendsTheFeedbackOfTheRow() throws {
        viewController.displayInterleavedSearchResults(makeOutcome(), searchTerm: "lune", siteURL: frenchSiteURL, searchStart: .now)
        let list = try XCTUnwrap(viewController.displayedInterleavedList?.log)
        recorder.removeAllEvents()

        XCTAssertTrue(viewController.logResultRating(.positive, at: 0))
        XCTAssertTrue(viewController.logResultRating(.negative, at: 3))
        XCTAssertFalse(viewController.logResultRating(.positive, at: 4))

        XCTAssertEqual(recorder.events.map(\.action), ["click", "click"])
        XCTAssertEqual(recorder.events.map(\.actionSubtype), ["search_feedback", "search_feedback"])
        XCTAssertEqual(recorder.events.map(\.elementId), ["feedback_submit", "feedback_submit"])
        let contexts = try recorder.events.map { try SearchEventRecorder.context(of: $0) }
        XCTAssertEqual(contexts.map { $0["score"] }, ["1", "0"])
        XCTAssertEqual(contexts.map { $0["position"] }, ["1", "4"])
        XCTAssertEqual(contexts.map { $0["list_id"] }, [list.listID, list.listID])
        XCTAssertTrue(recorder.researchEvents.isEmpty)
    }

    func testRatingWithNoListOnScreenSendsNothing() {
        XCTAssertFalse(viewController.logResultRating(.positive, at: 0))

        XCTAssertTrue(recorder.events.isEmpty)
    }

    // MARK: - Exposure

    func testFirstTextInTheSearchBarSendsTheExposureBeforeTheSearch() {
        viewController.siteURL = frenchSiteURL

        enterText("l", in: viewController)

        XCTAssertEqual(recorder.events.map(\.action), ["experiment_exposure"])
        XCTAssertEqual(recorder.events.first?.mediawikiData?.database, "frwiki")
        XCTAssertEqual(recorder.events.first?.experimentData?.assigned, "treatment")
        XCTAssertTrue(recorder.researchEvents.isEmpty)
    }

    func testControlArmSendsTheExposureForTheFirstText() async throws {
        try await experimentState?.leave()
        experimentState = try await InterleavedExperimentTestState.enter(assignment: .control)
        viewController.siteURL = frenchSiteURL

        enterText("l", in: viewController)

        XCTAssertEqual(recorder.events.map(\.action), ["experiment_exposure"])
        XCTAssertEqual(recorder.events.first?.experimentData?.assigned, "control")
    }

    func testMoreTextInTheSameOpeningSendsNoSecondExposure() {
        viewController.siteURL = frenchSiteURL

        enterText("l", in: viewController)
        enterText("lu", in: viewController)
        enterText("lun", in: viewController)

        XCTAssertEqual(recorder.events.map(\.action), ["experiment_exposure"])
    }

    func testSearchWithNoTypingSendsTheExposure() {
        viewController.siteURL = frenchSiteURL

        viewController.searchAndMakeResultsVisible(for: "lune")
        // The search starts in a task. This stops the task before it runs, so no request goes out.
        viewController.resetSearchResults()

        XCTAssertEqual(recorder.events.map(\.action), ["experiment_exposure"])
    }

    func testWikiOutsideTheExperimentSendsNoExposure() {
        viewController.siteURL = englishSiteURL

        enterText("m", in: viewController)

        XCTAssertTrue(recorder.events.isEmpty)
    }

    func testToggleOffInSettingsSendsNoExposure() throws {
        try WMFSemanticSearchInterleavedDataController.shared.setTurnedOffInSettings(true)
        viewController.siteURL = frenchSiteURL

        enterText("l", in: viewController)

        XCTAssertTrue(recorder.events.isEmpty)
    }

    func testInstallWithNoArmSendsNoExposure() async throws {
        try await experimentState?.leave()
        experimentState = try await InterleavedExperimentTestState.enter(assignment: nil)
        viewController.siteURL = frenchSiteURL

        enterText("l", in: viewController)

        XCTAssertTrue(recorder.events.isEmpty)
    }

    func testPlaceholderOfADictationSendsNoExposure() {
        viewController.siteURL = frenchSiteURL

        enterText("\u{FFFC}", in: viewController)

        XCTAssertTrue(recorder.events.isEmpty)
    }

    func testSearchFromTheEditorSendsNoExposure() {
        let editorViewController = makeViewController(source: .editor)
        editorViewController.siteURL = frenchSiteURL

        enterText("l", in: editorViewController)

        XCTAssertTrue(recorder.events.isEmpty)
    }

    // MARK: - Helpers

    private func makeViewController(source: SearchResultsViewController.EventLoggingSource) -> SearchResultsViewController {
        SearchResultsViewController(source: source, dataStore: dataStore, instrumentation: recorder.makeInstrumentation())
    }

    /// The text gets in the search bar as when the reader types it. The search waits for the
    /// debounce, and the reset stops it before it starts, so no request goes out.
    private func enterText(_ text: String, in viewController: SearchResultsViewController) {
        let searchController = UISearchController(searchResultsController: nil)
        searchController.searchBar.text = text
        viewController.updateSearchResults(for: searchController)
        viewController.resetSearchResults()
    }

    private func rowsByPageID(of list: WMFSemanticSearchInterleavedListLog) -> [Int: WMFSemanticSearchInterleavedListLog.Row] {
        Dictionary(list.rows.map { ($0.pageID, $0) }) { first, _ in first }
    }

    private func makeRow(title: String) throws -> WMFSearchResultsViewModel.SearchResult {
        let articleURL = try XCTUnwrap(frenchSiteURL.wmf_URL(withTitle: title))
        return WMFSearchResultsViewModel.SearchResult(articleURL: articleURL, pageTitle: title, title: title, titleHTML: title, description: nil, thumbnailURL: nil)
    }

    private func makeLexicalResult(pageID: Int, title: String, description: String? = nil, extract: String? = nil, thumbnailURL: URL? = nil) -> MWKSearchResult {
        MWKSearchResult(articleID: pageID, revID: 1, title: title, displayTitle: title, displayTitleHTML: title, wikidataDescription: description, extract: extract, thumbnailURL: thumbnailURL, index: nil, titleNamespace: nil, location: nil)
    }

    private func makeSemanticResult(pageID: Int, title: String, sectionTitle: String?, thumbnailURL: URL? = nil) -> WMFSemanticSearchResult {
        WMFSemanticSearchResult(pageID: pageID, title: title, snippetHTML: "Un <span class=\"searchmatch\">passage</span> sur la lune.", sectionTitle: sectionTitle, redirectTitle: nil, thumbnailURL: thumbnailURL)
    }

    /// The default list has two lexical results and two semantic results. The results with no
    /// entry in `lexicalResults` get no row.
    private func makeOutcome(
        prefix: [Int] = [1, 2],
        semantic: WMFSemanticSearchInterleavedList.SemanticResponse = .results([11, 12]),
        lexicalResults: [Int: MWKSearchResult]? = nil,
        redirectMappings: [MWKSearchRedirectMapping] = []
    ) -> SemanticSearchInterleavedLoader.Outcome {
        let list = WMFSemanticSearchInterleavedList.build(prefix: prefix, fullText: nil, semantic: semantic, seed: 7)
        let defaultLexicalResults = [
            1: makeLexicalResult(pageID: 1, title: "Lune", description: "satellite naturel de la Terre", extract: "La Lune est un astre.", thumbnailURL: thumbnailURL),
            2: makeLexicalResult(pageID: 2, title: "Lunette", description: "instrument d'optique")
        ]
        return SemanticSearchInterleavedLoader.Outcome(
            items: list.items,
            state: list.state,
            semanticFailure: list.semanticFailure,
            merge: list.merge,
            searchIDs: WMFSemanticSearchInterleavedIDs(prefix: "pre", fullText: nil, semantic: "sem"),
            lexicalResultsByPageID: lexicalResults ?? defaultLexicalResults,
            semanticResultsByPageID: [
                11: makeSemanticResult(pageID: 11, title: "Marée", sectionTitle: "Histoire", thumbnailURL: thumbnailURL),
                12: makeSemanticResult(pageID: 12, title: "Éclipse", sectionTitle: nil)
            ],
            redirectMappings: redirectMappings,
            configuration: .default)
    }
}
