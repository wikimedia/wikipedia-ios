import UIKit
import WMF
import WMFNativeLocalizations
import WMFComponents
import WMFData
import CocoaLumberjackSwift
import SwiftUI

/// This class is designed to be used exclusively as a `UISearchController.searchResultsController`.
class SearchResultsViewController: ThemeableViewController, WMFNavigationBarConfiguring, MEPEventsProviding, ShareableArticlesProvider {

    // MARK: - Event Logging Source

    @objc enum EventLoggingSource: Int {
        case searchTab
        case topOfFeed
        case article
        case unknown
        /// Picking a link target in the editor. It stays out of the search instrumentation and
        /// the semantic search experiment.
        case editor
    }

    var eventLoggingCategory: EventCategoryMEP { .history }
    var eventLoggingLabel: EventLabelMEP? { nil }

    // MARK: - Public configuration

    typealias NeedsNewTab = Bool
    
    /// Called whenever a search result row or long-press result is tapped. Caller is responsible
    /// for navigating to the given URL.
    var articleTappedAction: ((URL, NeedsNewTab) -> Void)?

    /// Called when the reader opens a semantic row of the interleaved list, with a tap or from the
    /// long-press menu. The caller opens the article at the passage. If it is nil, the row opens
    /// through `articleTappedAction`, at the top of the article.
    var semanticResultTappedAction: (@MainActor @Sendable (WMFSemanticSearchResult, WMFProject, NeedsNewTab) -> Void)?

    /// Called with the query and the project of the search when the reader taps the semantic
    /// search entry point.
    /// Follows the search into the sheet of passages and the article. The search screen owns it.
    let instrumentation: SearchInstrumentation

    var semanticSearchTappedAction: (@MainActor @Sendable (String, WMFProject) -> Void)?

    /// Called when the reader taps the button of the toast shown after hiding the semantic
    /// search entry point. Caller is responsible for opening the Search settings.
    var semanticSearchSettingsTappedAction: (@MainActor @Sendable () -> Void)?

    /// Called with the search language code when the reader taps the info button of the
    /// semantic search entry point.
    var semanticSearchInfoTappedAction: (@MainActor @Sendable (String) -> Void)?
    /// Opens the sheet that explains the interleaved list, in the language of the search.
    var interleavedResultsInfoTappedAction: (@MainActor @Sendable (String) -> Void)?

    /// Called when the user selects a recently-searched term so the parent can write the text into
    /// its own search bar and activate it.
    var populateSearchBarAction: ((String) -> Void)?

    /// Controls whether the language picker bar is shown at the top of this VC.
    var showLanguageBar: Bool = true {
        didSet {
            guard isViewLoaded else { return }
            updateLanguageBarVisibility()
        }
    }

    // MARK: - Private properties

    let source: EventLoggingSource
    let dataStore: MWKDataStore

    /// Parent view controllers that need their own `UISearchControllerDelegate` callbacks should set
    /// this property. `SearchResultsViewController` will handle all iPad 26 search-UI workarounds
    /// and then forward every delegate call to the parent.
    weak var parentSearchControllerDelegate: UISearchControllerDelegate?

    private lazy var searchBarIPadCustomizer: SearchBarIPadCustomizer = {
        let customizer = SearchBarIPadCustomizer(theme: theme)
        customizer.onClearTapped = { [weak self] _ in
            self?.instrumentation.logSearchClose()
            self?.resetSearchResults()
        }
        customizer.onBackTapWillDismiss = { [weak self] in self?.instrumentation.logSearchBack() }
        customizer.onWillDismiss = { [weak self] in
            guard let self else { return }
            resetSearchResults()
        }
        return customizer
    }()

    private let contentContainerView = UIView()
    private weak var currentEmbeddedViewController: UIViewController?

    var isShowingSearchResults: Bool {
        currentEmbeddedViewController === resultsViewController
    }

    private var searchLanguageBarViewController: SearchLanguagesBarViewController?
    private var needsAnimateLanguageBarMovement = false

    private var searchTerm: String?
    private var lastSearchSiteURL: URL?
    /// True when the last search ran as the interleaved list.
    private var lastSearchIsInterleaved = false
    private var _siteURL: URL?
    private var searchTask: Task<Void, Never>?

    var focusesFirstResultWhenKeyboardHides = false
    var displayedSearchTerm: String?
    var displayedSiteURL: URL?
    /// The lexical results on screen and how they came, for the events of the taps on them.
    private(set) var displayedSearchResults: SearchResultsLoader.Outcome?
    /// The recent search the reader tapped. The search it starts says so in its init event.
    private var recentSearchTermPendingInit: String?
    /// The reader used the keyboard microphone for the text in the search bar.
    private var isDictating = false
    /// The text an edit by the reader would leave in the search bar. The clear button empties the
    /// bar without asking for that edit, so an empty bar that doesn't match it is a tap on clear.
    var expectedSearchBarText: String?
    var searchResultsByArticleURL: [String: MWKSearchResult] = [:]
    /// The semantic results of the interleaved list as the API returned them, by article URL. A row shows
    /// the passage as plain text. This keeps the passage with its markup and its section, so that opening
    /// the article from a semantic row can highlight it, as the semantic search sheet does.
    var semanticResultsByArticleURL: [String: WMFSemanticSearchResult] = [:]
    /// The interleaved list on screen, for the events of its rows.
    var displayedInterleavedList: DisplayedInterleavedList?

    var siteURL: URL? {
        get {
            _siteURL ?? searchLanguageBarViewController?.selectedSiteURL ?? MWKDataStore.shared().primarySiteURL ?? NSURL.wmf_URLWithDefaultSiteAndCurrentLocale()
        }
        set { _siteURL = newValue }
    }

    var searchLanguageBarTopConstraint: NSLayoutConstraint?

    // MARK: - Init

    /// - Parameter instrumentation: Nil makes the instrumentation of the app.
    init(source: EventLoggingSource, dataStore: MWKDataStore, instrumentation: SearchInstrumentation? = nil) {
        self.source = source
        self.dataStore = dataStore
        self.instrumentation = instrumentation ?? SearchInstrumentation(isEnabled: source != .editor)
        super.init(nibName: nil, bundle: nil)
    }

    @MainActor required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        searchTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()

        view.addSubview(contentContainerView)
        contentContainerView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            contentContainerView.topAnchor.constraint(equalTo: view.topAnchor),
            contentContainerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            contentContainerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            contentContainerView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        updateLanguageBarVisibility()
        reloadRecentSearches()
        showRecentSearches(animated: false)
        NotificationCenter.default.addObserver(self, selector: #selector(articleWasUpdated(_:)), name: .WMFArticleUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardDidHide(_:)), name: UIResponder.keyboardDidHideNotification, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateLanguageBarVisibility()
        reloadRecentSearches()
        refreshSemanticSearchEntryPointIfResultsAreShown()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let languagesBarHeight = searchLanguageBarViewController?.view.bounds.height ?? 0
        recentSearchesViewModel.topPadding = languagesBarHeight
        resultsViewModel.topPadding = languagesBarHeight
        resultsViewModel.horizontalPadding = max(view.layoutMargins.left, round((view.bounds.width - view.readableContentGuide.layoutFrame.width) / 2))
        applyScrollEdgeEffect(isLanguageBarVisible: searchLanguageBarViewController != nil, to: contentScrollViews)
    }

    // MARK: - Embedded content container

    private func embedInContainer(_ vc: UIViewController, animated: Bool) {
        if currentEmbeddedViewController === vc { return }

        let oldVC = currentEmbeddedViewController
        oldVC?.willMove(toParent: nil)

        addChild(vc)
        vc.view.translatesAutoresizingMaskIntoConstraints = false
        contentContainerView.addSubview(vc.view)
        NSLayoutConstraint.activate([
            vc.view.topAnchor.constraint(equalTo: contentContainerView.topAnchor),
            vc.view.leadingAnchor.constraint(equalTo: contentContainerView.leadingAnchor),
            vc.view.trailingAnchor.constraint(equalTo: contentContainerView.trailingAnchor),
            vc.view.bottomAnchor.constraint(equalTo: contentContainerView.bottomAnchor)
        ])

        let finish = {
            oldVC?.view.removeFromSuperview()
            oldVC?.removeFromParent()
            vc.didMove(toParent: self)
            self.currentEmbeddedViewController = vc
        }

        guard animated, let oldView = oldVC?.view else {
            finish()
            return
        }

        vc.view.alpha = 0
        UIView.animate(withDuration: 0.2, animations: {
            vc.view.alpha = 1
            oldView.alpha = 0
        }, completion: { _ in
            oldView.alpha = 1
            finish()
        })
    }

    private func showSearchResults(animated: Bool) {
        embedInContainer(resultsViewController, animated: animated)
    }

    private func showRecentSearches(animated: Bool) {
        embedInContainer(recentSearchesViewController, animated: animated)
    }

    // MARK: - Language bar scroll edge fade

    private var contentScrollViews: [UIScrollView] {
        // Both children are SwiftUI hosting controllers; fish out their inner scroll views.
        [resultsViewController, recentSearchesViewController].compactMap {
            $0.view.firstDescendant(ofType: UIScrollView.self)
        }
    }

    /// On iOS 26+ this uses the system `UIScrollEdgeEffect` which integrates natively
    /// with Liquid Glass. On older OS versions it is a no-op.
    private func applyScrollEdgeEffect(isLanguageBarVisible: Bool, to scrollViews: [UIScrollView]) {
        guard #available(iOS 26, *) else { return }
        let style: UIScrollEdgeEffect.Style = isLanguageBarVisible ? .hard : .automatic
        for scrollView in scrollViews {
            scrollView.topEdgeEffect.style = style
        }
    }

    // MARK: - Language bar

    // VoiceOver orders sibling views by frame origin. The content container starts at the top edge
    // and covers the language bar, so without an explicit order the bar comes after the last result.
    private func updateAccessibilityElements() {
        guard let languageBarView = searchLanguageBarViewController?.view else {
            view.accessibilityElements = nil
            return
        }
        view.accessibilityElements = [languageBarView, contentContainerView]
    }

    private func setupLanguageBarViewController() -> SearchLanguagesBarViewController {
        if let vc = self.searchLanguageBarViewController { return vc }
        let vc = SearchLanguagesBarViewController()
        vc.apply(theme: theme)
        vc.delegate = self
        self.searchLanguageBarViewController = vc
        return vc
    }

    private func updateLanguageBarVisibility() {
        let shouldShow = showLanguageBar && WMFSettingsDataController.shared.showSearchLanguageBar()

        if shouldShow && searchLanguageBarViewController == nil {
            let vc = setupLanguageBarViewController()
            addChild(vc)
            vc.view.translatesAutoresizingMaskIntoConstraints = false

            let topConstraint = vc.view.topAnchor.constraint(equalTo: view.topAnchor, constant: view.safeAreaInsets.top)
            self.searchLanguageBarTopConstraint = topConstraint

            view.addSubview(vc.view)
            NSLayoutConstraint.activate([
                topConstraint,
                view.safeAreaLayoutGuide.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor),
                view.safeAreaLayoutGuide.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor)
            ])
            vc.didMove(toParent: self)
            // The bar makes its buttons in `viewWillAppear`. That does not run when the bar comes back while
            // the search stays active under the Settings screen, so make the buttons here.
            vc.updateSearchLanguageButtons()
            vc.moveScrollViewToStart()
            vc.view.isHidden = false
            applyScrollEdgeEffect(isLanguageBarVisible: true, to: contentScrollViews)
            updateAccessibilityElements()

        } else if !shouldShow, let vc = searchLanguageBarViewController {
            vc.willMove(toParent: nil)
            vc.view.removeFromSuperview()
            vc.removeFromParent()
            self.searchLanguageBarViewController = nil
            self.searchLanguageBarTopConstraint = nil
            applyScrollEdgeEffect(isLanguageBarVisible: false, to: contentScrollViews)
            updateAccessibilityElements()
        }

        view.setNeedsLayout()
        
        MoreLanguagesTip.searchLanguagesBarIsVisible = shouldShow
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()

        guard needsAnimateLanguageBarMovement else {
            searchLanguageBarTopConstraint?.constant = view.safeAreaInsets.top
            view.layoutIfNeeded()
            return
        }

        searchLanguageBarTopConstraint?.constant = view.safeAreaInsets.top
        UIView.animate(withDuration: 0.2) {
            self.view.layoutIfNeeded()
        }
    }

    // MARK: - Search

    func search() {
        search(for: searchTerm)
    }

    private func search(for searchTerm: String?) {
        guard let siteURL else {
            assertionFailure("siteURL must not be nil")
            return
        }
        self.lastSearchSiteURL = siteURL

        guard let searchTerm, searchTerm.wmf_hasNonWhitespaceText else {
            didCancelSearch()
            return
        }

        guard (searchTerm as NSString).character(at: 0) != NSTextAttachment.character else { return }

        resetSearchResults()
        hideSemanticSearchEntryPointIfLanguageChanged(for: siteURL)
        logInterleavedExperimentExposureIfNeeded(searchTerm: searchTerm)
        searchTask = Task { [weak self] in
            await self?.performSearch(for: searchTerm, siteURL: siteURL)
        }
    }

    private func performSearch(for searchTerm: String, siteURL: URL) async {
        guard !Task.isCancelled else { return }
        
        if let project = SearchResultsMapper.project(for: siteURL) {
            let origin: SearchInstrumentation.SearchOrigin
            if recentSearchTermPendingInit == searchTerm {
                origin = .recentSearch
            } else if isDictating {
                origin = .voice
            } else {
                origin = .typed
            }
            instrumentation.logSearchInit(searchTerm: searchTerm, project: project, origin: origin)
        }
        recentSearchTermPendingInit = nil
        lastSearchIsInterleaved = false
        if let languageCode = siteURL.wmf_languageCode {
            enrollInSemanticSearchExperimentIfNeeded(languageCode: languageCode)
            enrollInSemanticSearchInterleavedExperimentIfNeeded(languageCode: languageCode)
            if takesPartInSemanticSearchExperiment,
               WMFSemanticSearchInterleavedDataController.shared.shouldInterleave(languageCode: languageCode),
               let project = SearchResultsMapper.project(for: siteURL) {
                lastSearchIsInterleaved = true
                await performInterleavedSearch(for: searchTerm, siteURL: siteURL, project: project)
                return
            }
        }
        do {
            let outcome = try await resultsLoader.fetchResults(for: searchTerm, siteURL: siteURL)
            guard !Task.isCancelled else { return }
            NSUserActivity.wmf_makeActive(NSUserActivity.wmf_searchResultsActivitySearchSiteURL(siteURL, searchTerm: searchTerm))
            displayedSearchResults = outcome
            displayedInterleavedList = nil
            instrumentation.logLexicalResultsImpression(searchIDs: outcome.results.lexicalSearchIDs)
            displaySearchResults(outcome.results, siteURL: siteURL)
        } catch is CancellationError {
            return
        } catch let SearchResultsLoader.Failure.fetch(error, _) {
            guard !Task.isCancelled, !(error as NSError).wmf_isCancelledError() else { return }
            displaySearchError(error)
        } catch {
            assertionFailure("Unexpected search error: \(error)")
        }
    }

    /// The treatment arm of the semantic search interleaved experiment: the lexical and the semantic
    /// requests, merged into one list.
    private func performInterleavedSearch(for searchTerm: String, siteURL: URL, project: WMFProject) async {
        let searchStart = ContinuousClock.now
        resultsViewModel.showLoading(project: project)
        // One read for the search, so the requests, the list and the events have the same numbers.
        let configuration = WMFSemanticSearchInterleavedDataController.shared.configuration
        do {
            let forcedScenario = siteURL.wmf_languageCode.flatMap { WMFSemanticSearchInterleavedDataController.shared.forcedRetrievalScenario(languageCode: $0) }
            let outcome = try await interleavedLoader.fetchResults(for: searchTerm, siteURL: siteURL, project: project, forcedScenario: forcedScenario, configuration: configuration)
            guard !Task.isCancelled else { return }
            NSUserActivity.wmf_makeActive(NSUserActivity.wmf_searchResultsActivitySearchSiteURL(siteURL, searchTerm: searchTerm))
            displayedSearchResults = nil
            displayInterleavedSearchResults(outcome, searchTerm: searchTerm, siteURL: siteURL, searchStart: searchStart)
        } catch is CancellationError {
            return
        } catch let SearchResultsLoader.Failure.fetch(error, _) {
            guard !Task.isCancelled, !(error as NSError).wmf_isCancelledError() else { return }
            instrumentation.logInterleavedSearchFailure(searchTerm: searchTerm, project: project, generation: configuration.generation)
            displaySearchError(error)
        } catch {
            assertionFailure("Unexpected search error: \(error)")
        }
    }

    /// Applies the Search settings after the reader comes back from them. The search stays active under the
    /// Settings screen, so `viewWillAppear` of this view controller does not run on return and the language bar
    /// must update here.
    /// The query runs again when the reader changed the toggle of the interleaved results, so the list changes
    /// to lexical or to interleaved immediately. The query also runs again when the reader removed the language
    /// bar, because the search then uses the primary language. This also replaces a search that was in progress
    /// when the reader changed the settings. The new search sends a search init event, so the funnel shows the
    /// change.
    func applySearchSettings() {
        updateLanguageBarVisibility()

        guard isShowingSearchResults, let searchTerm, let lastSearchSiteURL, let siteURL else { return }

        guard lastSearchSiteURL == siteURL else {
            search(for: searchTerm)
            return
        }

        guard let languageCode = siteURL.wmf_languageCode else { return }

        let interleaves = takesPartInSemanticSearchExperiment && WMFSemanticSearchInterleavedDataController.shared.shouldInterleave(languageCode: languageCode)
        guard interleaves != lastSearchIsInterleaved else { return }

        search(for: searchTerm)
    }

    private static let regularSearchDebounceMilliseconds = 200

    /// How long a search waits after the last keystroke. A search that shows the interleaved list uses the
    /// wait from the remote feature config. Every other search keeps the regular wait.
    private var searchDebounceMilliseconds: Int {
        guard takesPartInSemanticSearchExperiment,
              let languageCode = siteURL?.wmf_languageCode,
              let milliseconds = WMFSemanticSearchInterleavedDataController.shared.searchDebounceMilliseconds(languageCode: languageCode) else {
            return Self.regularSearchDebounceMilliseconds
        }
        return milliseconds
    }

    private lazy var fetcher = WMFSearchFetcher()
    private lazy var resultsLoader = SearchResultsLoader(fetcher: fetcher)
    private lazy var interleavedLoader = SemanticSearchInterleavedLoader(lexicalLoader: resultsLoader)

    func resetSearchResults() {
        searchTask?.cancel()
        searchTask = nil
        fetcher.cancelAllFetches()
        resultsViewModel.reset()
    }

    /// Searches from the editor neither enroll the reader nor show the entry point.
    var takesPartInSemanticSearchExperiment: Bool {
        source != .editor
    }

    /// A reader with a target wiki among their app languages gets a group when search opens.
    private func enrollInSemanticSearchExperimentIfNeeded() {
        guard takesPartInSemanticSearchExperiment else { return }
        do {
            try WMFSemanticSearchDataController.shared.enrollIfNeeded()
        } catch {
            DDLogError("Semantic search experiment assignment failed: \(error)")
        }
    }

    /// A search on a target wiki gets the reader a group if they have none yet. The exposure
    /// event goes out once per install, on the first such search.
    private func enrollInSemanticSearchExperimentIfNeeded(languageCode: String) {
        guard takesPartInSemanticSearchExperiment else { return }
        let dataController = WMFSemanticSearchDataController.shared
        do {
            try dataController.enrollIfNeeded(languageCode: languageCode)
            if dataController.shouldSendExposure(languageCode: languageCode) {
                instrumentation.logExperimentExposure()
            }
        } catch {
            DDLogError("Semantic search experiment assignment failed: \(error)")
        }
    }

    /// Semantic search interleaved assigns at the same moment as Dive: when search opens for a reader
    /// with a target app language.
    private func enrollInSemanticSearchInterleavedExperimentIfNeeded() {
        guard takesPartInSemanticSearchExperiment else { return }
        do {
            try WMFSemanticSearchInterleavedDataController.shared.enrollIfNeeded()
        } catch {
            DDLogError("Semantic search interleaved experiment assignment failed: \(error)")
        }
    }

    /// And when a search runs on a target wiki, like Dive.
    private func enrollInSemanticSearchInterleavedExperimentIfNeeded(languageCode: String) {
        guard takesPartInSemanticSearchExperiment else { return }
        do {
            try WMFSemanticSearchInterleavedDataController.shared.enrollIfNeeded(languageCode: languageCode)
        } catch {
            DDLogError("Semantic search interleaved experiment assignment failed: \(error)")
        }
    }

    /// The exposure of the interleaved experiment: the reader has text in the search bar for a
    /// target wiki. It does not wait for the debounce, so a reader who leaves before the list
    /// shows counts too. `SearchInstrumentation` sends it one time for each opening of the search.
    /// The placeholder of a dictation in progress is not text of the reader.
    private func logInterleavedExperimentExposureIfNeeded(searchTerm: String) {
        guard takesPartInSemanticSearchExperiment,
              (searchTerm as NSString).character(at: 0) != NSTextAttachment.character,
              let siteURL,
              let languageCode = siteURL.wmf_languageCode,
              let project = SearchResultsMapper.project(for: siteURL) else {
            return
        }
        enrollInSemanticSearchInterleavedExperimentIfNeeded(languageCode: languageCode)
        guard WMFSemanticSearchInterleavedDataController.shared.shouldSendExposure(languageCode: languageCode) else { return }
        instrumentation.logInterleavedExperimentExposure(project: project)
    }

    func didCancelSearch() {
        resetSearchResults()
        resultsViewModel.hideSemanticSearchEntryPoint()
    }

    /// Programmatically trigger a search for `term` and show results — used when the caller
    /// sets the search bar text internally without typing (e.g. NSUserActivity restoration).
    func searchAndMakeResultsVisible(for term: String?) {
        guard let term, term.wmf_hasNonWhitespaceText else { return }
        searchTerm = term
        showSearchResults(animated: false)
        search(for: term)
    }

    // MARK: - Recent Search Saving

    func saveLastSearch() {
        guard
            let term = displayedSearchTerm,
            let url = displayedSiteURL,
            let entry = MWKRecentSearchEntry(url: url, searchTerm: term)
        else { return }
        dataStore.recentSearchList.addEntry(entry)
        dataStore.recentSearchList.save()
        reloadRecentSearches()
    }

    // MARK: - Child VCs

    lazy var resultsViewModel: WMFSearchResultsViewModel = makeResultsViewModel()

    private lazy var resultsViewController: UIViewController = {
        let root = WMFSearchResultsView(viewModel: resultsViewModel)
        return UIHostingController(rootView: root)
    }()

    private lazy var recentSearchesViewController: UIViewController = {
        let root = WMFRecentlySearchedView(viewModel: recentSearchesViewModel)
        return UIHostingController(rootView: root)
    }()

    // MARK: - Recently Searched

    private var recentSearches: MWKRecentSearchList? { dataStore.recentSearchList }

    private lazy var didPressClearRecentSearches: () -> Void = { [weak self] in
        let dialog = UIAlertController(
            title: CommonStrings.clearRecentSearchesDialogTitle,
            message: CommonStrings.clearRecentSearchesDialogSubtitle,
            preferredStyle: .alert)
        dialog.addAction(UIAlertAction(title: CommonStrings.cancelActionTitle, style: .cancel))
        let deleteAction = UIAlertAction(title: CommonStrings.deleteAllTitle, style: .destructive) { _ in
            self?.deleteAllRecentSearches()
        }
        deleteAction.accessibilityIdentifier = AccessibilityIdentifiers.Search.clearRecentSearchesConfirmButton
        dialog.addAction(deleteAction)
        self?.present(dialog, animated: true)
    }

    private func deleteAllRecentSearches() {
        dataStore.recentSearchList.removeAllEntries()
        dataStore.recentSearchList.save()
        reloadRecentSearches()
    }

    private lazy var deleteItemAction: (Int) -> Void = { [weak self] index in
        guard
            let self,
            self.recentSearches?.entries.indices.contains(index) ?? false,
            let entry = self.recentSearches?.entries[index]
        else { return }
        Task {
            self.dataStore.recentSearchList.removeEntry(entry)
            self.dataStore.recentSearchList.save()
            self.reloadRecentSearches()
        }
    }

    private lazy var selectAction: (WMFRecentlySearchedViewModel.RecentSearchTerm) -> Void = { [weak self] term in
        guard let self else { return }
        self.recentSearchTermPendingInit = term.text
        self.resetSearchResults()
        if let pop = self.populateSearchBarAction {
            pop(term.text)
        }
        self.searchTerm = term.text
    }

    private lazy var recentSearchesViewModel: WMFRecentlySearchedViewModel = {
        let strings = WMFRecentlySearchedViewModel.LocalizedStrings(
            title: CommonStrings.recentlySearchedTitle,
            noSearches: CommonStrings.recentlySearchedEmpty,
            clearAll: CommonStrings.clearTitle,
            deleteActionAccessibilityLabel: CommonStrings.deleteActionTitle,
            editButtonTitle: CommonStrings.editContextMenuTitle
        )
        return WMFRecentlySearchedViewModel(
            recentSearchTerms: currentRecentSearchTerms(),
            topPadding: 0,
            localizedStrings: strings,
            deleteAllAction: didPressClearRecentSearches,
            deleteItemAction: deleteItemAction,
            selectAction: selectAction
        )
    }()

    private func currentRecentSearchTerms() -> [WMFRecentlySearchedViewModel.RecentSearchTerm] {
        (recentSearches?.entries ?? []).map {
            WMFRecentlySearchedViewModel.RecentSearchTerm(text: $0.searchTerm)
        }
    }

    private func reloadRecentSearches() {
        recentSearchesViewModel.recentSearchTerms = currentRecentSearchTerms()
    }

    // MARK: - Theme

    override func apply(theme: Theme) {
        super.apply(theme: theme)
        searchBarIPadCustomizer.theme = theme
        overrideUserInterfaceStyle = theme.isDark ? .dark : .light
        guard viewIfLoaded != nil else { return }
        view.backgroundColor = theme.colors.paperBackground
        contentContainerView.backgroundColor = theme.colors.paperBackground
        recentSearchesViewController.view.backgroundColor = theme.colors.paperBackground
        searchLanguageBarViewController?.apply(theme: theme)
        resultsViewController.view.backgroundColor = theme.colors.paperBackground
    }
}

// MARK: - UISearchResultsUpdating

extension SearchResultsViewController: UISearchResultsUpdating {

    func updateSearchResults(for searchController: UISearchController) {
        let text = searchController.searchBar.text ?? ""
        needsAnimateLanguageBarMovement = false
        isDictating = searchController.searchBar.searchTextField.textInputMode?.primaryLanguage == "dictation"

        if text.wmf_hasNonWhitespaceText {
            showSearchResults(animated: false)

            if let lastSearchSiteURL,
               searchTerm == text,
               lastSearchSiteURL == siteURL {
                return
            }
            searchTerm = text
            logInterleavedExperimentExposureIfNeeded(searchTerm: text)
            resultsViewModel.semanticSearchEntryPointViewModel?.update(query: text)

            let debounceMilliseconds = searchDebounceMilliseconds
            searchTask?.cancel()
            searchTask = Task { @MainActor [weak self] in
                guard let self else { return }
                try? await Task.sleep(for: .milliseconds(debounceMilliseconds))
                guard !Task.isCancelled else { return }
                search(for: text)
            }
        } else {
            searchTerm = nil
            resetSearchResults()
            resultsViewModel.hideSemanticSearchEntryPoint()
            showRecentSearches(animated: true)
        }

        // iPad 26 (regular width): keep the custom clear button in sync with text presence.
        searchBarIPadCustomizer.updateClearButtonVisibility(text: text, for: searchController)
    }
}

// MARK: - UISearchControllerDelegate

/// `SearchResultsViewController` owns the `UISearchControllerDelegate` conformance so that every
/// caller automatically gets the iPad 26 workarounds (custom back / clear buttons, search-field
/// reset on dismiss) without duplicating the logic. Parent view controllers that need their own
/// delegate callbacks should assign themselves to `parentSearchControllerDelegate`.
extension SearchResultsViewController: UISearchControllerDelegate {

    /// The search is active: the funnel of this search starts, as on Android when the search
    /// activity opens. Coming back from an article does not present the search again, so it
    /// keeps the funnel. The reader gets a group first, so the impression carries it.
    func willPresentSearchController(_ searchController: UISearchController) {
        enrollInSemanticSearchExperimentIfNeeded()
        enrollInSemanticSearchInterleavedExperimentIfNeeded()
        instrumentation.logSearchScreenImpression(source: source, project: siteURL.flatMap { SearchResultsMapper.project(for: $0) })
        searchBarIPadCustomizer.willPresentSearchController(searchController)
        parentSearchControllerDelegate?.willPresentSearchController?(searchController)
    }

    /// The reader cancelled or left without opening an article: the funnel ends. A push to an
    /// article keeps the search active, so it does not come through here.
    func willDismissSearchController(_ searchController: UISearchController) {
        instrumentation.endSearch()
        searchBarIPadCustomizer.willDismissSearchController(searchController)
        parentSearchControllerDelegate?.willDismissSearchController?(searchController)
    }

    func didPresentSearchController(_ searchController: UISearchController) {
        searchBarIPadCustomizer.didPresentSearchController(searchController)
        parentSearchControllerDelegate?.didPresentSearchController?(searchController)
    }

    func didDismissSearchController(_ searchController: UISearchController) {
        searchBarIPadCustomizer.didDismissSearchController(searchController)
        parentSearchControllerDelegate?.didDismissSearchController?(searchController)
    }
}

// MARK: - SearchLanguagesBarViewControllerDelegate

extension SearchResultsViewController: SearchLanguagesBarViewControllerDelegate {
    func searchLanguagesBarViewController(_ controller: SearchLanguagesBarViewController, didChangeSelectedSearchContentLanguageCode contentLanguageCode: String) {
        search()
    }
}

extension WMFSearchResults {

    var lexicalSearchIDs: SearchInstrumentation.LexicalSearchIDs {
        SearchInstrumentation.LexicalSearchIDs(prefix: prefixSearchID, fullText: fullTextSearchID)
    }
}
