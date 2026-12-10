import Foundation

/// The `action_data` of the research events of the interleaved list: a JSON object in a string. The keys and
/// the types of the values must match Android. `page_id`, `ms_since_render`, `generation` and `merge_version` are numbers.
extension WMFSemanticSearchInterleavedListLog {

    /// The whole list, with its state, the version of the remote settings, and the seed, the coin flips and
    /// the version of its merge. The state is also in each result. An empty list has no result, so the state
    /// must be here too. The click does not have the two versions. The `list_id` gets them from this event.
    public func resultsActionData() -> String? {
        var actionData = listData
        actionData["interleave_state"] = state.rawValue
        actionData["generation"] = generation
        if let mergeVersion {
            actionData["merge_version"] = mergeVersion
        }
        if let seed {
            actionData["seed"] = seed
        }
        if let coinFlips {
            actionData["coin_flips"] = coinFlips
        }
        actionData["results"] = rows.map { resultData(of: $0) }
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

    /// The extract that the card of a lexical result shows after its page summary answers. The `results`
    /// event goes out before that, so it has no extract for the result.
    /// - Parameter index: The index of the row.
    /// - Returns: Nil when the row is not a `lex_extract` row.
    public func lexicalExtractLoadedActionData(atRow index: Int) -> String? {
        guard rows.indices.contains(index), rows[index].resultState == .lexicalExtract, let extract = rows[index].extract else {
            return nil
        }
        return Self.jsonString([
            "list_id": listID,
            "page_id": rows[index].pageID,
            "extract": String(extract.prefix(Self.textLimit))
        ])
    }

    /// The research events have the start of the text that the card shows, not all of it.
    static let textLimit = 500
    /// The same limit as the query of the `apps-search` events.
    static let queryLimit = 256

    /// The data of the list that the `results` event and the click have.
    private var listData: [String: Any] {
        let isTruncated = searchTerm.count > Self.queryLimit
        return [
            "list_id": listID,
            "query": isTruncated ? String(searchTerm.prefix(Self.queryLimit)) : searchTerm,
            "query_trunc": isTruncated
        ]
    }

    /// Each result has the state of the list and the search ID of the request that gave it, as the spec
    /// and Android have them. A request with no search ID sends an empty string. A semantic result has
    /// its `snippet`, and a `lex_extract` result has its `extract`. No result has the two, and the
    /// article description is not sent.
    private func resultData(of row: Row) -> [String: Any] {
        var result: [String: Any] = [
            "page_id": row.pageID,
            "team": row.team.rawValue,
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
            result["snippet"] = String(snippet.prefix(Self.textLimit))
        }
        if let extract = row.extract {
            result["extract"] = String(extract.prefix(Self.textLimit))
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
