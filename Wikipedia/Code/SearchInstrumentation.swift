import Foundation
import WMF
import WMFComponents
import WMFData
import WMFTestKitchen
import CocoaLumberjackSwift

/// Sends the events of the search funnel to the `apps-search` instrument. One instance follows a
/// search from the search screen, through the sheet of passages, to the feedback card in the
/// article, so every event shares the funnel of the search that started it.
@MainActor
final class SearchInstrumentation {

    /// Why the feedback card in the article did not get on screen. The names go out as
    /// `error_type` and must match Android.
    enum FeedbackSuppression: String {
        /// The reader left the article before the card was due.
        case leftArticle = "left_article"
        /// The reader started something else in the article: find in page, share, and so on.
        case startedActivity = "started_activity"
        /// Another screen was on top when the card was due.
        case screenCovered = "screen_covered"
    }

    /// How the search term got into the search bar. It goes out as the subtype of the init event.
    enum SearchOrigin {
        case typed
        case recentSearch
        case voice

        fileprivate var actionSubtype: String? {
            switch self {
            case .typed: return nil
            case .recentSearch: return "recent_search"
            case .voice: return "voice"
            }
        }
    }

    enum FeedbackPlacement {
        case sheet
        case article

        fileprivate var actionSubtype: String {
            switch self {
            case .sheet: return "cardview_result"
            case .article: return "article_result"
            }
        }
    }

    /// The ids of the lexical requests that gave the results on screen.
    struct LexicalSearchIDs {
        let prefix: String?
        let fullText: String?

        fileprivate var actionContext: [String: Any] {
            var context: [String: Any] = [:]
            if let prefix {
                context["search_id_pre"] = prefix
            }
            if let fullText {
                context["search_id_ful"] = fullText
            }
            return context
        }
    }

    nonisolated static let instrumentName = "apps-search"
    /// The spec collects the search term up to this many characters.
    static let queryLimit = 256
    /// The text field already stops at this limit. The event cuts the text too, as a safety net.
    static let feedbackTextLimit = WMFSemanticSearchFeedbackViewModel.textLimit

    private static let funnelName = "search"
    private static let actionSource = "search"
    private static let semanticResultType = "SEMANTIC"

    private let client: TestKitchenClient
    private let instrument: InstrumentImpl
    private let dataController: WMFSemanticSearchDataController
    private let interleavedDataController: WMFSemanticSearchInterleavedDataController
    /// Off for searches that are not reading, like picking a link target in the editor. Then
    /// nothing goes out.
    private let isEnabled: Bool
    private(set) var project: WMFProject?

    /// What the feedback prompt did in the current funnel.
    private var feedbackPromptRecord = FeedbackPromptRecord(funnelToken: nil)

    init(client: TestKitchenClient = TestKitchenAdapter.shared.client, dataController: WMFSemanticSearchDataController = .shared, interleavedDataController: WMFSemanticSearchInterleavedDataController = .shared, isEnabled: Bool = true) {
        self.client = client
        self.instrument = client.getInstrument(name: Self.instrumentName)
        self.dataController = dataController
        self.interleavedDataController = interleavedDataController
        self.isEnabled = isEnabled
    }

    // MARK: - Experiment

    /// The reader could see the feature. Sent once per install, with no instrument and outside
    /// the search funnel, on the wiki of the search. Call it when `shouldSendExposure` says so.
    func logExperimentExposure() {
        guard isEnabled, let experimentData = dataController.experimentData else { return }
        client.submitExperimentExposure(experimentData: experimentData, mediawikiDatabase: project?.mediaWikiDatabase)
        do {
            try dataController.markExposureSent()
        } catch {
            DDLogError("Recording the semantic search exposure failed: \(error)")
        }
    }

    // MARK: - Search screen

    /// The search became active. A funnel starts here and holds everything the reader does
    /// from this search: every init, the result taps, the Dive sheet and the feedback in the
    /// article, also after a return from an article. It ends with `endSearch`. This is the
    /// life of a SearchActivity on Android. `project` is the wiki the search bar is set to.
    func logSearchScreenImpression(source: SearchResultsViewController.EventLoggingSource, project: WMFProject? = nil) {
        if let project {
            self.project = project
        }
        instrument.startFunnel(name: Self.funnelName)
        submit(action: "impression", actionSubtype: source.searchActionSubtype)
    }

    /// The reader tapped Cancel, or the back chevron on iPad. Send it before `endSearch`, so it
    /// stays in the funnel of the search.
    func logSearchBack() {
        submit(action: "click", elementId: "search_back")
    }

    /// The reader tapped the clear button in the search bar. The search stays active.
    func logSearchClose() {
        submit(action: "click", elementId: "search_close")
    }

    /// The reader cancelled the search or left the screen without opening an article. The next
    /// search starts a new funnel.
    func endSearch() {
        instrument.stopFunnel()
    }

    /// A search goes to the server. Every debounced search sends one, in the funnel of the
    /// screen. A search from a recent search or from dictation says so in the subtype.
    func logSearchInit(searchTerm: String, project: WMFProject, origin: SearchOrigin = .typed) {
        self.project = project
        if instrument.funnel == nil {
            instrument.startFunnel(name: Self.funnelName)
        }
        submit(action: "init", actionSubtype: origin.actionSubtype, actionContext: Self.queryContext(searchTerm))
    }

    // MARK: - Lexical results

    func logLexicalResultsImpression(searchIDs: LexicalSearchIDs) {
        submit(action: "impression", actionSubtype: "lexical_result", elementId: "search_result", actionContext: searchIDs.actionContext)
    }

    /// `position` starts at 1 for the first row.
    func logLexicalResultTap(position: Int, type: WMFSearchType, searchIDs: LexicalSearchIDs) {
        var actionContext = searchIDs.actionContext
        actionContext["position"] = position
        actionContext["type"] = type.searchResultType
        submit(action: "click", actionSubtype: "lexical_result", elementId: "search_result", actionContext: actionContext)
    }

    // MARK: - Entry point

    func logEntryPointTap(isTryItNow: Bool) {
        submit(action: "click", elementId: isTryItNow ? "try_now_button" : "enter_semantic_search")
    }

    func logEntryPointInfoTap() {
        submit(action: "click", elementId: "info_button")
    }

    func logEntryPointClose() {
        submit(action: "click", elementId: "close_semantic_button")
    }

    // MARK: - Info sheet

    func logInfoImpression() {
        submit(action: "impression", actionSubtype: "feature_info", elementId: "feature_info")
    }

    func logInfoClose() {
        submit(action: "click", actionSubtype: "feature_info", elementId: "close_info_button")
    }

    func logInfoLearnMore() {
        submit(action: "click", actionSubtype: "feature_info", elementId: "learn_more_button")
    }

    // MARK: - Sheet of passages

    func logResultsImpression(searchID: String?) {
        submit(action: "impression", actionSubtype: "semantic_result", elementId: "search_result", actionContext: searchIDContext(searchID))
    }

    func logEmptyResultsImpression() {
        submit(action: "impression", actionSubtype: "semantic_result_empty", elementId: "search_result")
    }

    /// The reader closed the sheet, also while it asks for feedback: that is a search with no
    /// click through, not a close of the feedback.
    func logResultsClose() {
        submit(action: "click", actionSubtype: "semantic_result", elementId: "close_result_button")
    }

    func logResultTap(position: Int, searchID: String?) {
        var actionContext = searchIDContext(searchID)
        actionContext["position"] = position
        actionContext["type"] = Self.semanticResultType
        submit(action: "click", actionSubtype: "semantic_result", elementId: "search_result", actionContext: actionContext)
    }

    // MARK: - Feedback

    func logFeedbackSubmit(placement: FeedbackPlacement, rating: WMFSemanticSearchFeedbackViewModel.Rating, text: String?, searchID: String?) {
        var actionContext = searchIDContext(searchID)
        actionContext["score"] = rating == .positive ? 1 : 0
        actionContext["type"] = Self.semanticResultType
        if let text, !text.isEmpty {
            actionContext["text"] = String(text.prefix(Self.feedbackTextLimit))
        }
        submit(action: "click", actionSubtype: placement.actionSubtype, elementId: "feedback_submit", actionContext: actionContext)
        updateFeedbackPromptRecord { $0.hasAnswer = true }
    }

    func logFeedbackClose(placement: FeedbackPlacement) {
        submit(action: "click", actionSubtype: placement.actionSubtype, elementId: "close_feedback_button")
    }

    /// The prompt did not get on screen: something else took the reader's attention first.
    func logFeedbackPromptSuppressed(placement: FeedbackPlacement, reason: FeedbackSuppression) {
        submit(action: "error", actionSubtype: placement.actionSubtype, elementId: "feedback_prompt", actionContext: ["error_type": reason.rawValue])
    }

    // MARK: - Feedback prompt

    /// What the feedback prompt did in one funnel. The record follows the funnel token, so it
    /// starts over whenever a new funnel starts, wherever that happens.
    private struct FeedbackPromptRecord {
        let funnelToken: String?
        var hasShownInSheet = false
        var hasShownInArticle = false
        var hasAnswer = false
    }

    private var currentFeedbackPromptRecord: FeedbackPromptRecord {
        let funnelToken = instrument.funnel?.token
        guard feedbackPromptRecord.funnelToken == funnelToken else {
            return FeedbackPromptRecord(funnelToken: funnelToken)
        }
        return feedbackPromptRecord
    }

    private func updateFeedbackPromptRecord(_ update: (inout FeedbackPromptRecord) -> Void) {
        var record = currentFeedbackPromptRecord
        update(&record)
        feedbackPromptRecord = record
    }

    /// The prompt shows at most once in the sheet and once in the article per funnel, and never
    /// after an answer, so a funnel has at most one answer. The sheet doesn't ask again after the
    /// article asked. Only a prompt that got on screen counts.
    func canShowFeedbackPrompt(placement: FeedbackPlacement) -> Bool {
        let record = currentFeedbackPromptRecord
        switch placement {
        case .sheet:
            return !record.hasShownInSheet && !record.hasShownInArticle && !record.hasAnswer
        case .article:
            return !record.hasShownInArticle && !record.hasAnswer
        }
    }

    func feedbackPromptDidAppear(placement: FeedbackPlacement) {
        updateFeedbackPromptRecord { record in
            switch placement {
            case .sheet:
                record.hasShownInSheet = true
            case .article:
                record.hasShownInArticle = true
            }
        }
    }

    // MARK: - Settings

    static func logSettingsToggle(isOn: Bool, instrument: InstrumentImpl = TestKitchenAdapter.shared.client.getInstrument(name: instrumentName), dataController: WMFSemanticSearchDataController = .shared) {
        instrument.submitInteraction(
            action: isOn ? "enable" : "disable",
            actionSource: "settings",
            actionSubtype: "semantic_search",
            experimentData: dataController.experimentData
        )
    }

    /// The same event as the semantic search toggle, with the interleaved experiment.
    static func logInterleavedSettingsToggle(isOn: Bool, instrument: InstrumentImpl = TestKitchenAdapter.shared.client.getInstrument(name: instrumentName), dataController: WMFSemanticSearchInterleavedDataController = .shared) {
        instrument.submitInteraction(
            action: isOn ? "enable" : "disable",
            actionSource: "settings",
            actionSubtype: "semantic_search",
            experimentData: dataController.experimentData
        )
    }

    // MARK: - Semantic search interleaved

    // TODO: Still to be settled. The event name and the `action_context` keys are provisional.

    /// The list that rendered for a reader in the semantic search interleaved experiment, in treatment arm.
    /// carries what the backend needs to rebuild the list from the search IDs: the seed, the coin flips, the
    /// versions, the state and the three search IDs. It has no query and no page IDs.
    func logInterleavedList(project: WMFProject, state: WMFSemanticSearchInterleaveState?, merge: WMFInterleaveResult<WMFSemanticSearchInterleavedList.Item>?, searchIDs: WMFSemanticSearchInterleavedIDs, listLength: Int) {
        guard isEnabled, let experimentData = interleavedDataController.experimentData else { return }
        var actionContext: [String: Any] = [
            "arm": experimentData.assigned,
            "merge_version": WMFSearchResultsInterleaver.mergeVersion,
            "lexical_version": WMFLexicalListBuilder.lexicalVersion,
            "list_length": listLength
        ]
        actionContext["seed"] = merge?.seedLog
        actionContext["coin_flips"] = merge?.coinFlipsLog
        actionContext["interleave_state"] = state?.rawValue
        actionContext["search_id_pre"] = searchIDs.prefix
        actionContext["search_id_ful"] = searchIDs.fullText
        actionContext["search_id_sem"] = searchIDs.semantic
        instrument.submitInteraction(
            action: "impression",
            actionSource: Self.actionSource,
            actionSubtype: "interleaved_list",
            actionContext: actionContext,
            mediawikiDatabase: project.mediaWikiDatabase,
            experimentData: experimentData
        )
    }

    // TODO(EF-3): The event name and keys are provisional. Ask Shay to confirm them against the EF-3 spec.
    // TODO(EF-3): The event does not send the search type (lexical or semantic) of the card yet.
    // TODO(EF-3): The event does not send the team of the card yet. The ticket asks for it.
    // TODO(EF-3): Confirm if the list ID is one ID or the three search IDs that the event sends now.
    /// The reader rated a card of the interleaved list.
    func logInterleavedResultFeedback(project: WMFProject, searchTerm: String, position: Int, rating: WMFSemanticSearchFeedbackViewModel.Rating, searchIDs: WMFSemanticSearchInterleavedIDs) {
        guard isEnabled, let experimentData = interleavedDataController.experimentData else { return }
        var actionContext = Self.queryContext(searchTerm)
        actionContext["position"] = position
        actionContext["score"] = rating == .positive ? 1 : 0
        actionContext["search_id_pre"] = searchIDs.prefix
        actionContext["search_id_ful"] = searchIDs.fullText
        actionContext["search_id_sem"] = searchIDs.semantic
        instrument.submitInteraction(
            action: "click",
            actionSource: Self.actionSource,
            actionSubtype: "interleaved_result",
            elementId: "feedback_submit",
            actionContext: actionContext,
            mediawikiDatabase: project.mediaWikiDatabase,
            experimentData: experimentData
        )
    }

    // MARK: - Private

    private static func queryContext(_ searchTerm: String) -> [String: Any] {
        let isTruncated = searchTerm.count > queryLimit
        return [
            "query": isTruncated ? String(searchTerm.prefix(queryLimit)) : searchTerm,
            "query_trunc": isTruncated
        ]
    }

    private func submit(action: String, actionSubtype: String? = nil, elementId: String? = nil, actionContext: [String: Any] = [:]) {
        guard isEnabled else { return }
        instrument.submitInteraction(
            action: action,
            actionSource: Self.actionSource,
            actionSubtype: actionSubtype,
            elementId: elementId,
            actionContext: actionContext.isEmpty ? nil : actionContext,
            mediawikiDatabase: project?.mediaWikiDatabase,
            experimentData: dataController.experimentData
        )
    }

    private func searchIDContext(_ searchID: String?) -> [String: Any] {
        guard let searchID else { return [:] }
        return ["search_id_sem": searchID]
    }
}

private extension SearchResultsViewController.EventLoggingSource {

    /// Where the reader came from, in the names of the spec.
    var searchActionSubtype: String? {
        switch self {
        case .article: return "toolbar"
        case .topOfFeed: return "feed_bar"
        case .searchTab: return "nav_menu"
        case .unknown, .editor: return nil
        }
    }
}

private extension WMFSearchType {

    var searchResultType: String {
        switch self {
        case .prefix: return "PREFIX"
        case .full: return "FULL_TEXT"
        }
    }
}

private extension WMFProject {

    /// The MediaWiki database of the project, as the events name it (`frwiki`).
    var mediaWikiDatabase: String? {
        guard case .wikipedia(let language) = self else { return nil }
        return language.languageCode.replacingOccurrences(of: "-", with: "_") + "wiki"
    }
}
