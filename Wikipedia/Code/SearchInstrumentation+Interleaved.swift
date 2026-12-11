import Foundation
import WMF
import WMFComponents
import WMFData

/// The events of the interleaved list. Each one goes to the `apps-search` instrument. The
/// impression of the list and the opening of a result also send a research event to the
/// `ios.search` stream. The extract of a lexical card sends a research event only.
/// `list_id` joins the events of the two streams.
extension SearchInstrumentation {

    /// An action of the long press menu that opens the result. It goes out as the subtype of the
    /// click on the result.
    enum ResultMenuAction {
        case open
        case openInNewTab
        case openInBackgroundTab

        var actionSubtype: String {
            switch self {
            case .open: return "feature_menu_open"
            case .openInNewTab: return "feature_menu_new_tab"
            case .openInBackgroundTab: return "feature_menu_background_tab"
            }
        }
    }

    /// An action of the long press menu that does not open the result. The raw values go out as
    /// `element_id`.
    enum ResultMenuItem: String {
        case save = "article_save"
        case unsave = "article_unsave"
        case share = "article_share"
    }

    /// The schema of the instrument has this limit for `action_context`.
    static let actionContextLimit = 320

    private static let resultElementID = "search_result"
    private static let researchSearchType = "interleaved"
    private static let searchIDKeys = ["search_id_pre", "search_id_ful", "search_id_sem"]
    /// `InstrumentImpl` adds `time_spent_ms` to each event of a funnel. The measure of the
    /// `action_context` keeps room for a value of this length.
    private static let timeSpentPlaceholder = String(repeating: "9", count: 10)

    // MARK: - Events

    /// The interleaved list got on screen.
    /// - Parameter timeToDisplayMilliseconds: The time from the start of the requests to the list on screen.
    func logInterleavedListImpression(list: WMFSemanticSearchInterleavedListLog, timeToDisplayMilliseconds: Int) {
        // The values of each result make the `action_context` longer than the limit, and the server
        // drops an event that is too long. Only the research event has them and the state of the
        // list. The list ID joins the two events.
        var actionContext: [String: Any] = ["list_id": list.listID]
        actionContext.merge(Self.searchIDContext(of: list)) { _, searchID in searchID }
        submit(action: "impression", elementId: Self.resultElementID, actionContext: actionContext, project: list.project)

        sendResearchEvent(action: "results", actionData: list.resultsActionData(), list: list, numberOfResults: list.rows.count, timeToDisplayResults: timeToDisplayMilliseconds)
    }

    /// The lexical requests and the semantic request failed, and the error state got on screen. Only the
    /// research stream has an event for it, because there is no list for an impression. The event is a
    /// `results` event with no result and the `error` state.
    /// - Parameter generation: The version of the remote settings that the search used.
    func logInterleavedSearchFailure(searchTerm: String, project: WMFProject, generation: Int) {
        let list = WMFSemanticSearchInterleavedListLog(
            searchTerm: searchTerm,
            project: project,
            state: .error,
            searchIDs: WMFSemanticSearchInterleavedIDs(prefix: nil, fullText: nil, semantic: nil),
            rows: [],
            merge: nil,
            generation: generation)
        sendResearchEvent(action: "results", actionData: list.resultsActionData(), list: list, numberOfResults: 0)
    }

    /// The reader opened a result of the interleaved list.
    /// - Parameters:
    ///   - position: The place of the row in the list. The first row has position 1.
    ///   - millisecondsSinceRender: The time from the list on screen to the tap.
    ///   - menuAction: Nil for a tap on the row.
    func logInterleavedResultTap(list: WMFSemanticSearchInterleavedListLog, position: Int, millisecondsSinceRender: Int, menuAction: ResultMenuAction? = nil) {
        guard let actionContext = Self.resultContext(of: list, position: position) else { return }
        submit(action: "click", actionSubtype: menuAction?.actionSubtype, elementId: Self.resultElementID, actionContext: actionContext, project: list.project)
        sendResearchEvent(action: "click", actionData: list.clickActionData(position: position, millisecondsSinceRender: millisecondsSinceRender), list: list, position: position)
    }

    /// The page summary of the card of a lexical result answered with an extract. The `results` event of the
    /// list went out before that, with the result as `lex_loading`.
    /// - Parameters:
    ///   - list: The list with the extract in the row.
    ///   - index: The index of the row.
    func logInterleavedLexicalExtractLoaded(list: WMFSemanticSearchInterleavedListLog, atRow index: Int) {
        sendResearchEvent(action: "lexical_extract_loaded", actionData: list.lexicalExtractLoadedActionData(atRow: index), list: list)
    }

    /// The reader said if a result of the interleaved list is relevant.
    /// - Parameter position: The place of the row in the list. The first row has position 1.
    func logInterleavedResultFeedback(list: WMFSemanticSearchInterleavedListLog, position: Int, rating: WMFSemanticSearchFeedbackViewModel.Rating) {
        let score: Int
        switch rating {
        case .positive: score = 1
        case .negative: score = 0
        }
        guard let actionContext = Self.resultContext(of: list, position: position, extra: ["score": score]) else { return }
        submit(action: "click", actionSubtype: "search_feedback", elementId: "feedback_submit", actionContext: actionContext, project: list.project)
    }

    /// The reader used an action of the long press menu that does not open the result. Only an
    /// install in the interleaved experiment sends it, for the two arms.
    func logResultMenuTap(_ item: ResultMenuItem) {
        guard isInInterleavedExperiment else { return }
        submit(action: "click", actionSubtype: "feature_menu", elementId: item.rawValue)
    }

    // MARK: - Action context

    /// A request with no search ID has no key.
    private static func searchIDContext(of list: WMFSemanticSearchInterleavedListLog) -> [String: Any] {
        var actionContext: [String: Any] = [:]
        if let prefix = list.searchIDs.prefix {
            actionContext["search_id_pre"] = prefix
        }
        if let fullText = list.searchIDs.fullText {
            actionContext["search_id_ful"] = fullText
        }
        if let semantic = list.searchIDs.semantic {
            actionContext["search_id_sem"] = semantic
        }
        return actionContext
    }

    /// Nil when the list has no row at the position. The context has no state of the list, no team,
    /// no result state and no image value. The research events have these values, and the list ID
    /// joins the events.
    private static func resultContext(of list: WMFSemanticSearchInterleavedListLog, position: Int, extra: [String: Any] = [:]) -> [String: Any]? {
        guard list.rows.indices.contains(position - 1) else { return nil }
        let row = list.rows[position - 1]
        var actionContext: [String: Any] = ["list_id": list.listID, "position": position, "type": row.source.resultType]
        actionContext.merge(extra) { _, value in value }
        actionContext.merge(searchIDContext(of: list)) { _, searchID in searchID }
        // The feedback has one more key and can be too long. The impression of the same list has the search IDs.
        return fitted(actionContext, droppingWhenTooLong: searchIDKeys)
    }

    /// Removes the keys when the `action_context` is longer than the limit of the schema.
    static func fitted(_ actionContext: [String: Any], droppingWhenTooLong keys: [String]) -> [String: Any] {
        guard serializedLength(of: actionContext) > actionContextLimit else { return actionContext }
        return actionContext.filter { !keys.contains($0.key) }
    }

    /// The length of the `action_context` string that `InstrumentImpl` writes for these values.
    static func serializedLength(of actionContext: [String: Any]) -> Int {
        var strings = actionContext.mapValues { String(describing: $0) }
        strings["time_spent_ms"] = timeSpentPlaceholder
        guard let data = try? JSONSerialization.data(withJSONObject: strings), let string = String(data: data, encoding: .utf8) else {
            return 0
        }
        return string.unicodeScalars.count
    }

    // MARK: - Research event

    private func sendResearchEvent(action: String, actionData: String?, list: WMFSemanticSearchInterleavedListLog, numberOfResults: Int? = nil, timeToDisplayResults: Int? = nil, position: Int? = nil) {
        guard isEnabled, let actionData else { return }
        researchEventSender(SearchResearchEvent(
            action: action,
            actionData: actionData,
            source: source.researchSource,
            sessionToken: instrument.funnel?.token ?? "",
            wikiID: list.project.languageCode ?? "",
            searchType: Self.researchSearchType,
            numberOfResults: numberOfResults,
            timeToDisplayResults: timeToDisplayResults,
            position: position
        ))
    }
}

/// An event of the `ios.search` stream with the research data of the interleaved list.
struct SearchResearchEvent: EventInterface, Sendable, Equatable {
    static var schema: EventPlatformClient.Schema { .search }

    let action: String
    /// A JSON object in a string.
    let actionData: String
    let source: String
    /// The token of the search funnel in the `apps-search` instrument.
    let sessionToken: String
    /// The language code of the wiki of the search.
    let wikiID: String
    let searchType: String
    let numberOfResults: Int?
    let timeToDisplayResults: Int?
    /// The place of the result in the list. The first row has position 1.
    let position: Int?

    enum CodingKeys: String, CodingKey {
        case action
        case actionData = "action_data"
        case source
        case sessionToken = "session_token"
        case wikiID = "wiki_id"
        case searchType = "search_type"
        case numberOfResults = "number_of_results"
        case timeToDisplayResults = "time_to_display_results"
        case position
    }
}

private extension WMFSemanticSearchInterleavedList.Source {

    /// The request that gave the result, in the names of the spec.
    var resultType: String {
        switch self {
        case .lexicalPrefix: return "PREFIX"
        case .lexicalFullText: return "FULL_TEXT"
        case .semantic: return "SEMANTIC"
        }
    }
}

private extension SearchResultsViewController.EventLoggingSource {

    /// Where the reader opened the search from, in the names that the `ios_search` schema accepts.
    var researchSource: String {
        switch self {
        case .topOfFeed: return "top_of_feed"
        case .searchTab: return "search_tab"
        case .article: return "article"
        case .unknown, .editor: return "unknown"
        }
    }
}
