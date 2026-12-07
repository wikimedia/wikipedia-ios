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
        actionData["search_id_pre"] = searchIDs.prefix ?? ""
        actionData["search_id_ful"] = searchIDs.fullText ?? ""
        actionData["search_id_sem"] = searchIDs.semantic ?? ""
        actionData["results"] = rows.enumerated().map { index, row in
            var result = Self.resultData(of: row)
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
        actionData.merge(Self.resultData(of: rows[position - 1])) { _, result in result }
        actionData["ms_since_render"] = millisecondsSinceRender
        return Self.jsonString(actionData)
    }

    private var listData: [String: Any] {
        [
            "list_id": listID,
            "query": searchTerm,
            "interleave_state": state.rawValue
        ]
    }

    private static func resultData(of row: Row) -> [String: Any] {
        var result: [String: Any] = [
            "page_id": row.pageID,
            "team": row.team.rawValue,
            "team_rank": row.teamRank,
            "result_state": row.resultState.rawValue,
            "img": row.hasImage
        ]
        if let sectionTitle = row.sectionTitle, !sectionTitle.isEmpty {
            result["section"] = sectionTitle
        }
        if let snippet = row.snippet {
            result["snippet"] = snippet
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
