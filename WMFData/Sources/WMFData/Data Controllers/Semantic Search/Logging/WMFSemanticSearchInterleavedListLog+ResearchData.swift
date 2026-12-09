import Foundation

/// The `action_data` of the research events of the interleaved list: a JSON object in a string. The keys and
/// the types of the values must match Android. `generation` and `ms_since_render` are numbers.
extension WMFSemanticSearchInterleavedListLog {

    /// The whole list, with the data that the backend needs to build the same list again.
    /// - Parameter arm: The arm of the experiment that the install is in.
    public func resultsActionData(arm: String?) -> String? {
        var actionData = listData
        if let semanticFailure {
            actionData["semantic_failure"] = semanticFailure.rawValue
        }
        if let arm {
            actionData["arm"] = arm
        }
        actionData["merge_version"] = String(WMFSearchResultsInterleaver.mergeVersion)
        actionData["lexical_version"] = String(WMFLexicalListBuilder.lexicalVersion)
        actionData["list_length"] = String(listLength)
        actionData["generation"] = generation
        if let seed {
            actionData["seed"] = seed
        }
        if let coinFlips {
            actionData["coin_flips"] = coinFlips
        }
        actionData["results"] = rows.enumerated().map { index, row in
            var result = resultData(of: row)
            result["position"] = index + 1
            return result
        }
        return Self.jsonString(actionData)
    }

    /// One result of the list, and how long the list was on screen before the tap.
    /// - Parameter position: The place of the result in the list. The first row has position 1.
    public func clickActionData(position: Int, millisecondsSinceRender: Int) -> String? {
        guard rows.indices.contains(position - 1) else {
            return nil
        }
        var actionData = listData
        actionData.merge(resultData(of: rows[position - 1])) { _, result in result }
        actionData["ms_since_render"] = millisecondsSinceRender
        return Self.jsonString(actionData)
    }

    /// The research events have the start of the passage that the card shows, not all of it.
    static let snippetLimit = 100
    /// The same limit as the query of the `apps-search` events.
    static let queryLimit = 256

    /// The data of the list that each research event has. A request with no search ID sends an empty string.
    private var listData: [String: Any] {
        let isTruncated = searchTerm.count > Self.queryLimit
        return [
            "list_id": listID,
            "query": isTruncated ? String(searchTerm.prefix(Self.queryLimit)) : searchTerm,
            "query_trunc": isTruncated,
            "interleave_state": state.rawValue,
            "search_id_pre": searchIDs.prefix ?? "",
            "search_id_ful": searchIDs.fullText ?? "",
            "search_id_sem": searchIDs.semantic ?? ""
        ]
    }

    /// Each result has the state of the list and the search ID of the request that gave it, as the spec
    /// and Android have them.
    private func resultData(of row: Row) -> [String: Any] {
        var result: [String: Any] = [
            "page_id": row.pageID,
            "team": row.team.rawValue,
            "team_rank": row.teamRank,
            "result_state": row.resultState.rawValue,
            "img": row.hasImage,
            "interleave_state": state.rawValue
        ]
        switch row.source {
        case .lexicalPrefix:
            result["search_id_pre"] = searchIDs.prefix ?? ""
        case .lexicalFullText:
            result["search_id_ful"] = searchIDs.fullText ?? ""
        case .semantic:
            result["search_id_sem"] = searchIDs.semantic ?? ""
        }
        if let sectionTitle = row.sectionTitle, !sectionTitle.isEmpty {
            result["section"] = sectionTitle
        }
        if let snippet = row.snippet {
            result["snippet"] = String(snippet.prefix(Self.snippetLimit))
        }
        return result
    }

    private static func jsonString(_ actionData: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: actionData, options: [.sortedKeys, .withoutEscapingSlashes]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}
