import UIKit
import WMF
import WMFComponents
import WMFData
import WMFNativeLocalizations
import CocoaLumberjackSwift

extension SearchResultsViewController {

    typealias SearchResult = WMFSearchResultsViewModel.SearchResult

    struct DisplayedInterleavedList {
        let log: WMFSemanticSearchInterleavedListLog
        let renderedAt: ContinuousClock.Instant

        var millisecondsSinceRender: Int {
            Int(renderedAt.duration(to: .now) / .milliseconds(1))
        }
    }

    private static let noSearchResultsMessage = WMFLocalizedString("empty-no-search-results-message", value: "No results found", comment: "Shown when there are no search results")

    private static func semanticSearchHiddenToastTitle(languageCode: String) -> String {
        WMFLocalizedString("search-semantic-entry-point-hidden-toast-title", languageCode: languageCode, value: "Module hidden", comment: "Title of the toast shown after the reader hides the semantic search entry point on the search screen.")
    }

    private static func semanticSearchHiddenToastSubtitle(languageCode: String) -> String {
        WMFLocalizedString("search-semantic-entry-point-hidden-toast-subtitle", languageCode: languageCode, value: "You can make it visible again via Settings", comment: "Subtitle of the toast shown after the reader hides the semantic search entry point on the search screen.")
    }

    private static func semanticSearchHiddenToastButtonTitle(languageCode: String) -> String {
        WMFLocalizedString("search-semantic-entry-point-hidden-toast-modify", languageCode: languageCode, value: "Modify", comment: "Title of the button that opens the Search settings, in the toast shown after the reader hides the semantic search entry point on the search screen.")
    }

    func makeResultsViewModel() -> WMFSearchResultsViewModel {
        let localizedStrings = WMFSearchResultsViewModel.LocalizedStrings(
            openActionTitle: CommonStrings.articleTabsOpen,
            openInNewTabActionTitle: CommonStrings.articleTabsOpenInNewTab,
            openInBackgroundTabActionTitle: CommonStrings.articleTabsOpenInBackgroundTab,
            saveActionTitle: CommonStrings.saveTitle,
            unsaveActionTitle: CommonStrings.unsaveTitle,
            shareActionTitle: CommonStrings.shareMenuTitle,
            viewOnMapActionTitle: CommonStrings.viewOnMapTitle,
            noResultsMessage: Self.noSearchResultsMessage,
            noInternetConnectionTitle: CommonStrings.noInternetConnection)

        return WMFSearchResultsViewModel(
            localizedStrings: localizedStrings,
            noInternetConnectionImage: UIImage(named: "no-internet-blank"),
            isSavedAction: { [weak self] result in
                self?.dataStore.savedPageList.isAnyVariantSaved(result.articleURL) ?? false
            },
            tapAction: { [weak self] result, index in
                guard let self else { return }
                self.logResultOpen(result, at: index)
                self.saveLastSearch()
                self.openArticle(for: result, needsNewTab: false)
            },
            openAction: { [weak self] result, index in
                ArticleTabsFunnel.shared.logLongPressOpen()
                self?.logResultOpen(result, at: index, menuAction: .open)
                self?.openArticle(for: result, needsNewTab: false)
            },
            openInNewTabAction: { [weak self] result, index in
                WMFArticleTabsDataController.shared.didTapOpenNewTab()
                ArticleTabsFunnel.shared.logLongPressOpenInNewTab()
                self?.logResultOpen(result, at: index, menuAction: .openInNewTab)
                self?.openArticle(for: result, needsNewTab: true)
            },
            openInBackgroundTabAction: { [weak self] result, index in
                self?.logResultOpen(result, at: index, menuAction: .openInBackgroundTab)
                self?.openInBackgroundTab(result)
            },
            openOnMapAction: { result, _ in
                let placesURL = NSUserActivity.wmf_URLForActivity(of: .places, withArticleURL: result.articleURL)
                UIApplication.shared.open(placesURL)
            },
            saveOrUnsaveAction: { [weak self] result, index, source in
                guard let self else { return }
                if source == .contextMenu {
                    ArticleTabsFunnel.shared.logLongPressSave()
                    let isSaved = self.dataStore.savedPageList.isAnyVariantSaved(result.articleURL)
                    self.instrumentation.logResultMenuTap(isSaved ? .unsave : .save)
                }
                self.saveOrUnsave(result, at: index)
            },
            shareAction: { [weak self] result, _, frame, source in
                guard let self else { return }
                if source == .contextMenu {
                    ArticleTabsFunnel.shared.logLongPressShare()
                    self.instrumentation.logResultMenuTap(.share)
                }
                self.share(result, frame: frame)
            },
            ratingAction: { [weak self] _, index, rating in
                self?.logResultRating(rating, at: index) ?? false
            },
            summaryExtractLoadedAction: { [weak self] _, index, extract in
                self?.logSummaryExtractLoaded(extract, at: index)
            },
            interleavedInfoAction: { [weak self] in
                guard let self else { return }
                // The header belongs to the list on screen. While the first results load nothing is displayed yet, so it belongs to the search that loads.
                let headerSiteURL = self.resultsViewModel.isLoading ? self.siteURL : self.displayedSiteURL
                guard let languageCode = headerSiteURL?.wmf_languageCode else { return }
                self.instrumentation.logEntryPointInfoTap()
                self.interleavedResultsInfoTappedAction?(languageCode)
            })
    }

    /// Sends the click on a result. The lexical list and the interleaved list have different events.
    /// - Parameter menuAction: Nil for a tap on the row.
    func logResultOpen(_ result: SearchResult, at index: Int, menuAction: SearchInstrumentation.ResultMenuAction? = nil) {
        if let displayedSearchResults {
            // The position in the response is the index of the row in the response of its own request, as the
            // Android app reports it. It restarts at 1 for the rows the full text search appended.
            let responsePosition = searchResultsByArticleURL[result.id]?.index?.intValue ?? (index + 1)
            instrumentation.logLexicalResultTap(
                responsePosition: responsePosition,
                listPosition: index + 1,
                type: displayedSearchResults.type(ofRow: index),
                searchIDs: displayedSearchResults.results.lexicalSearchIDs,
                menuAction: menuAction)
        } else if let displayedInterleavedList {
            instrumentation.logInterleavedResultTap(
                list: Self.listLog(displayedInterleavedList.log, atRow: index, summaryExtractState: resultsViewModel.summaryExtractState(for: result)),
                position: index + 1,
                millisecondsSinceRender: displayedInterleavedList.millisecondsSinceRender,
                menuAction: menuAction)
        }
    }

    /// The list as the click on a row reports it. A lexical row is `lex_loading` until the page summary of its card answers.
    static func listLog(_ list: WMFSemanticSearchInterleavedListLog, atRow index: Int, summaryExtractState: WMFSearchResultsViewModel.SummaryExtractState) -> WMFSemanticSearchInterleavedListLog {
        switch summaryExtractState {
        case .loading:
            return list
        case .loaded(let extract):
            return list.withSummaryExtract(extract, atRow: index)
        }
    }

    /// Sends the extract that the card of a lexical row shows, when its page summary answers with one.
    func logSummaryExtractLoaded(_ extract: String, at index: Int) {
        guard let list = displayedInterleavedList?.log else { return }
        instrumentation.logInterleavedLexicalExtractLoaded(list: list.withSummaryExtract(extract, atRow: index), atRow: index)
    }

    /// Sends the answer of the reader on a result of the interleaved list.
    /// - Returns: False when the interleaved list has no row at the index. Then the card keeps the question.
    func logResultRating(_ rating: WMFSemanticSearchFeedbackViewModel.Rating, at index: Int) -> Bool {
        guard let list = displayedInterleavedList?.log, list.rows.indices.contains(index) else { return false }
        instrumentation.logInterleavedResultFeedback(list: list, position: index + 1, rating: rating)
        return true
    }

    /// A semantic row of the interleaved list opens the article at its snippet. Any other row opens
    /// the article at the top.
    func openArticle(for result: SearchResult, needsNewTab: NeedsNewTab) {
        if let semanticResultTappedAction,
           let semanticResult = semanticResultsByArticleURL[result.id],
           let project = SearchResultsMapper.project(for: result.articleURL) {
            semanticResultTappedAction(semanticResult, project, needsNewTab)
        } else {
            articleTappedAction?(result.articleURL, needsNewTab)
        }
    }

    // MARK: - Results

    func displaySearchResults(_ searchResults: WMFSearchResults, siteURL: URL) {
        displayedSearchTerm = searchResults.searchTerm
        displayedSiteURL = siteURL
        let mapper = SearchResultsMapper(siteURL: siteURL, redirectMappings: searchResults.redirectMappings)

        var searchResultsByArticleURL: [String: MWKSearchResult] = [:]
        let results = searchResults.results.compactMap { mwkResult -> SearchResult? in
            guard let result = mapper.searchResult(from: mwkResult) else {
                return nil
            }
            searchResultsByArticleURL[result.id] = mwkResult
            return result
        }
        self.searchResultsByArticleURL = searchResultsByArticleURL
        self.semanticResultsByArticleURL = [:]

        resultsViewModel.showResults(results, searchTerm: searchResults.searchTerm, project: mapper.project)
        updateSemanticSearchEntryPoint(query: searchResults.searchTerm, languageCode: siteURL.wmf_languageCode, project: mapper.project)
    }

    /// The list of the treatment arm of the semantic search interleaved experiment. Semantic rows show the snippet that matched and its section.
    /// - Parameter searchStart: The moment the requests of the list started.
    func displayInterleavedSearchResults(_ outcome: SemanticSearchInterleavedLoader.Outcome, searchTerm: String, siteURL: URL, searchStart: ContinuousClock.Instant) {
        displayedSearchTerm = searchTerm
        displayedSiteURL = siteURL
        // The interleaved list has no "Redirected from" line. A lexical row shows the article description, as a semantic row does.
        let mapper = SearchResultsMapper(siteURL: siteURL)

        var searchResultsByArticleURL: [String: MWKSearchResult] = [:]
        var semanticResultsByArticleURL: [String: WMFSemanticSearchResult] = [:]
        let showsSourceBadge = WMFDeveloperSettingsDataController.shared.showSemanticSearchInterleavedSourceBadge
        // The rows that the events report. A row keeps the index of its item in the merge, also when an item before it has no row.
        var logRows: [WMFSemanticSearchInterleavedListLog.Row] = []
        let results = outcome.items.enumerated().compactMap { index, item -> SearchResult? in
            var searchResult: SearchResult?
            switch item.source {
            case .lexicalPrefix, .lexicalFullText:
                guard let mwkResult = outcome.lexicalResultsByPageID[item.pageID], let result = mapper.searchResult(from: mwkResult, needsSummaryExtract: true) else {
                    return nil
                }
                searchResultsByArticleURL[result.id] = mwkResult
                searchResult = result
                logRows.append(WMFSemanticSearchInterleavedListLog.Row(
                    item: item,
                    index: index,
                    merge: outcome.merge,
                    resultState: .lexicalLoading,
                    resultStateWithNoExtract: .lexical(extract: nil, description: mwkResult.wikidataDescription),
                    hasImage: result.thumbnailURL != nil))
            case .semantic:
                guard let semanticResult = outcome.semanticResultsByPageID[item.pageID], let articleURL = siteURL.wmf_URL(withTitle: semanticResult.title) else {
                    return nil
                }
                semanticResultsByArticleURL[articleURL.absoluteString] = semanticResult
                searchResult = SearchResult(
                    articleURL: articleURL,
                    pageTitle: semanticResult.title,
                    title: semanticResult.title,
                    titleHTML: semanticResult.title,
                    description: mapper.capitalizedDescription(semanticResult.description),
                    snippet: WMFSemanticSearchSnippet.plainText(html: semanticResult.snippetHTML),
                    sectionTitle: semanticResult.sectionTitle,
                    thumbnailURL: semanticResult.thumbnailURL,
                    isArticle: SearchResultsMapper.isArticle(articleURL),
                    isSavable: articleURL.namespace == .main)
                logRows.append(WMFSemanticSearchInterleavedListLog.Row(
                    item: item,
                    index: index,
                    merge: outcome.merge,
                    resultState: .semantic(sectionTitle: semanticResult.sectionTitle),
                    hasImage: semanticResult.thumbnailURL != nil,
                    sectionTitle: semanticResult.sectionTitle,
                    snippet: searchResult?.snippet))
            }
            if showsSourceBadge {
                searchResult?.sourceBadge = Self.sourceBadge(for: item.source, state: outcome.state)
            }
            return searchResult
        }
        self.searchResultsByArticleURL = searchResultsByArticleURL
        self.semanticResultsByArticleURL = semanticResultsByArticleURL

        resultsViewModel.showResults(results, searchTerm: searchTerm, project: mapper.project, rowStyle: .interleaved)
        resultsViewModel.hideSemanticSearchEntryPoint()

        guard let project = mapper.project else {
            displayedInterleavedList = nil
            return
        }
        let list = WMFSemanticSearchInterleavedListLog(
            searchTerm: searchTerm,
            project: project,
            state: outcome.state,
            searchIDs: outcome.searchIDs,
            rows: logRows,
            merge: outcome.merge,
            generation: outcome.configuration.generation)
        let renderedAt = ContinuousClock.now
        displayedInterleavedList = DisplayedInterleavedList(log: list, renderedAt: renderedAt)
        instrumentation.logInterleavedListImpression(list: list, timeToDisplayMilliseconds: Int(searchStart.duration(to: renderedAt) / .milliseconds(1)))
    }

    /// With the developer setting on, each row shows the request that gave it and the state the list ended in.
    private static func sourceBadge(for source: WMFSemanticSearchInterleavedList.Source, state: WMFSemanticSearchInterleaveState) -> String {
        let name: String
        switch source {
        case .lexicalPrefix: name = "Lexical prefix"
        case .lexicalFullText: name = "Lexical full text"
        case .semantic: name = "Semantic"
        }
        return "\(name) · \(state.rawValue)"
    }

    // MARK: - Semantic search entry point

    private func updateSemanticSearchEntryPoint(query: String?, languageCode: String?, project: WMFProject?) {
        guard takesPartInSemanticSearchExperiment, let query, !query.isEmpty, let languageCode, let project else {
            resultsViewModel.hideSemanticSearchEntryPoint()
            return
        }
        let dataController = WMFSemanticSearchDataController.shared

        guard dataController.isEntryPointAvailable(languageCode: languageCode) else {
            resultsViewModel.hideSemanticSearchEntryPoint()
            return
        }
        if let semanticSearchEntryPointViewModel = resultsViewModel.semanticSearchEntryPointViewModel, semanticSearchEntryPointViewModel.languageCode == languageCode {
            semanticSearchEntryPointViewModel.update(query: query)
        } else {
            resultsViewModel.showSemanticSearchEntryPoint(
                makeSemanticSearchEntryPointViewModel(query: query, languageCode: languageCode, project: project)
            )
        }
    }

    /// Applies the Settings control after the reader comes back from it: the entry point shows
    /// again when the toggle turned it on, and goes away when the toggle turned it off.
    func refreshSemanticSearchEntryPointIfResultsAreShown() {
        guard isShowingSearchResults, let displayedSiteURL else { return }

        updateSemanticSearchEntryPoint(query: displayedSearchTerm, languageCode: displayedSiteURL.wmf_languageCode, project: SearchResultsMapper.project(for: displayedSiteURL))
    }

    func hideSemanticSearchEntryPointIfLanguageChanged(for siteURL: URL) {
        guard let semanticSearchEntryPointViewModel = resultsViewModel.semanticSearchEntryPointViewModel,
              semanticSearchEntryPointViewModel.languageCode != siteURL.wmf_languageCode else {
            return
        }
        resultsViewModel.hideSemanticSearchEntryPoint()
    }

    private func makeSemanticSearchEntryPointViewModel(
        query: String,
        languageCode: String,
        project: WMFProject
    ) -> WMFSemanticSearchEntryPointViewModel {
        let dataController = WMFSemanticSearchDataController.shared
        let showsTryItNow = !dataController.hasUsedEntryPoint
        if showsTryItNow {
            do {
                try dataController.markEntryPointUsed()
            } catch {
                DDLogError("Marking the semantic search entry point as used failed: \(error)")
            }
        }
        return WMFSemanticSearchEntryPointViewModel(
            query: query,
            languageCode: languageCode,
            showsTryItNow: showsTryItNow,
            tapAction: { [weak self] query in
                guard let self else { return }
                self.instrumentation.logEntryPointTap(isTryItNow: showsTryItNow)
                self.saveLastSearch()
                self.semanticSearchTappedAction?(query, project)
            },
            infoAction: { [weak self] _ in
                guard let self else { return }
                self.instrumentation.logEntryPointInfoTap()
                self.semanticSearchInfoTappedAction?(languageCode)
            },
            hideAction: { [weak self] _ in
                guard let self else { return }
                self.instrumentation.logEntryPointClose()
                self.hideSemanticSearchEntryPoint(languageCode: languageCode)
            }
        )
    }

    private func hideSemanticSearchEntryPoint(languageCode: String) {
        do {
            try WMFSemanticSearchDataController.shared.setEntryPointHidden(true)
        } catch {
            DDLogError("Hiding the semantic search entry point failed: \(error)")
        }
        resultsViewModel.hideSemanticSearchEntryPoint()

        WMFToastManager.sharedInstance.showRichToast(
            Self.semanticSearchHiddenToastTitle(languageCode: languageCode),
            subtitle: Self.semanticSearchHiddenToastSubtitle(languageCode: languageCode),
            buttonTitle: Self.semanticSearchHiddenToastButtonTitle(languageCode: languageCode),
            dismissPreviousToasts: true,
            buttonCallBack: { [weak self] in
                self?.semanticSearchSettingsTappedAction?()
            }
        )
    }

    private func openInBackgroundTab(_ result: SearchResult) {
        guard let project = SearchResultsMapper.project(for: result.articleURL), let title = result.articleURL.wmf_title else { return }
        let tabsDataController = WMFArticleTabsDataController.shared
        let article = WMFArticleTabsDataController.WMFArticle(identifier: nil, title: title, project: project, articleURL: result.articleURL)
        Task {
            do {
                tabsDataController.didTapOpenNewTab()
                let tabsMax = tabsDataController.tabsMax
                guard try await tabsDataController.tabsCount() < tabsMax else {
                    if let currentTabIdentifier = try await tabsDataController.currentTabIdentifier() {
                        _ = try await tabsDataController.appendArticle(article, toTabIdentifier: currentTabIdentifier)
                    } else {
                        _ = try await tabsDataController.createArticleTab(initialArticle: article)
                    }
                    WMFToastManager.sharedInstance.showRichToast(String.localizedStringWithFormat(CommonStrings.articleTabsLimitToastFormat, tabsMax), subtitle: nil, image: WMFSFSymbolIcon.for(symbol: .exclamationMarkTriangleFill), duration: 10, dismissPreviousToasts: true)
                    return
                }
                _ = try await tabsDataController.createArticleTab(initialArticle: article, setAsCurrent: false)
                ArticleTabsFunnel.shared.logLongPressOpenInBackgroundTab()
            } catch {
                DDLogError("Failed to create background tab: \(error)")
            }
        }
    }

    func displaySearchError(_ error: Error) {
        searchResultsByArticleURL = [:]
        semanticResultsByArticleURL = [:]
        let error = error as NSError

        if error.wmf_isCancelledError() {
            resultsViewModel.reset()
            return
        }

        // A failed lexical search is not a search with no results, so it does not offer semantic search.
        resultsViewModel.hideSemanticSearchEntryPoint()
        resultsViewModel.showEmptyState(error.wmf_isNetworkConnectionError() ? .noInternetConnection : .noResults)
    }

    // MARK: - Saved state

    // VoiceOver lands on the result closest to the search field when the keyboard goes away after the
    // search key. The flag limits the focus change to that case.
    @objc func keyboardDidHide(_ notification: Notification) {
        guard focusesFirstResultWhenKeyboardHides else { return }
        focusesFirstResultWhenKeyboardHides = false
        resultsViewModel.requestAccessibilityFocusOnFirstElement()
    }

    @objc func articleWasUpdated(_ notification: Notification) {
        guard let updatedArticle = notification.object as? WMFArticle,
              updatedArticle.hasChangedValuesForCurrentEventThatAffectSavedState else {
            return
        }
        resultsViewModel.refreshSavedStates()
    }

    private func article(for result: SearchResult) -> WMFArticle? {
        let article = dataStore.fetchOrCreateArticle(with: result.articleURL)
        article?.update(with: searchResultsByArticleURL[result.id])
        return article
    }

    private func saveOrUnsave(_ result: SearchResult, at index: Int) {
        if dataStore.savedPageList.isAnyVariantSaved(result.articleURL) {
            guard let article = article(for: result) else { return }
            let cancel = ReadingListsAlertActionType.cancel.action()
            let unsave = ReadingListsAlertActionType.unsave.action { [weak self] in
                self?.unsave(result, at: index)
            }
            ReadingListsAlertController().showAlertIfNeeded(presenter: self, for: [article], with: [cancel, unsave]) { [weak self] showed in
                if !showed {
                    self?.unsave(result, at: index)
                }
            }
        } else {
            dataStore.savedPageList.addSavedPage(with: result.articleURL)
            UIAccessibility.post(notification: .announcement, argument: CommonStrings.accessibilitySavedNotification)
            ReadingListsFunnel.shared.logSave(category: .search, label: nil, articleURL: result.articleURL, date: nil, measurePosition: index)
        }
    }

    private func unsave(_ result: SearchResult, at index: Int) {
        dataStore.savedPageList.removeEntry(with: result.articleURL)
        UIAccessibility.post(notification: .announcement, argument: CommonStrings.accessibilityUnsavedNotification)
        ReadingListsFunnel.shared.logUnsave(category: .search, label: nil, articleURL: result.articleURL, date: nil, measurePosition: index)
    }

    // MARK: - Share

    private func share(_ result: SearchResult, frame: CGRect?) {
        let sourceRect = frame.map { view.convert($0, from: nil) }
        _ = share(article: article(for: result), articleURL: result.articleURL, dataStore: dataStore, theme: theme, eventLoggingCategory: .search, eventLoggingLabel: nil, sourceView: view, sourceRect: sourceRect)
    }
}

// MARK: - UISearchBarDelegate

extension SearchResultsViewController: UISearchBarDelegate {
    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        focusesFirstResultWhenKeyboardHides = UIAccessibility.isVoiceOverRunning
    }

    func searchBarCancelButtonClicked(_ searchBar: UISearchBar) {
        instrumentation.logSearchBack()
    }

    func searchBar(_ searchBar: UISearchBar, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        let currentText = (searchBar.text ?? "") as NSString
        if range.location != NSNotFound, NSMaxRange(range) <= currentText.length {
            expectedSearchBarText = currentText.replacingCharacters(in: range, with: text)
        }
        return true
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        defer { expectedSearchBarText = nil }
        if searchText.isEmpty, expectedSearchBarText != searchText {
            instrumentation.logSearchClose()
        }
    }
}
