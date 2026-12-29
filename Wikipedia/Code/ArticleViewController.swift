import WMF
import SwiftUI
import CocoaLumberjackSwift
import WMFComponents
import WMFData
import WMFNativeLocalizations
import TipKit
import WMFTestKitchen

@objc(WMFArticleViewController)
class ArticleViewController: ThemeableViewController, UIScrollViewDelegate, WMFNavigationBarConfiguring, WMFNavigationBarHiding {

    enum ViewState {
        case initial
        case loading
        case reloading
        case loaded
        case error
    }

    internal var toolbarController: ArticleToolbarController?
    private let widgetInstrument = WidgetFunnel().widgetInstrument

    private lazy var gameInstrument = TestKitchenAdapter.shared.client
        .getInstrument(name: "apps-games")
        .setDefaultActionSource("game_announce")
        .startFunnel(name: "wiki_game")

    // Watchlist properies
    internal lazy var watchlistController: WatchlistController = {
        return WatchlistController(delegate: self, context: .article)
    }()
    var needsWatchButton: Bool = false
    var needsUnwatchHalfButton: Bool = false
    var needsUnwatchFullButton: Bool = false

    /// Article holds article metadata (displayTitle, description, etc) and user state (isSaved, viewedDate, viewedFragment, etc)
    internal var article: WMFArticle
    internal var mediaList: MediaList?

    /// Use separate properties for URL and language code since they're optional on WMFArticle and to save having to re-calculate them
    @objc public var articleURL: URL
    let articleLanguageCode: String

    /// Set by the state restoration system
    /// Scroll to the last viewed scroll position in this case
    /// Also prioritize pulling data from cache (without revision/etag validation) so the user sees the article as quickly as possible
    var isRestoringState: Bool = false

    /// Passages of a semantic search result to highlight once the article is set up. Used once.
    var semanticSearchPassages: [String] = []
    var pendingSemanticSearchScroll: SemanticSearchScroll?
    /// The id of the semantic search request that gave the passage, for the instrumentation.
    var semanticSearchID: String?
    /// The instrumentation of the search that opened the article, for the feedback card.
    var semanticSearchInstrumentation: SearchInstrumentation?
    /// The reader opened the article from a passage found by the search and ignored the feedback prompt there.
    var needsSemanticSearchFeedback = false
    var semanticSearchFeedbackTask: Task<Void, Never>?

    /// When set before the initial load, article content is fetched at this specific revision
    /// (e.g. displaying a freshly published edit when returning from the web Visual Editor)
    var initialLoadRevisionID: UInt64?

    /// Called when initial load starts
    @objc public var loadCompletion: (() -> Void)?

    /// Called when initial JS setup is complete
    @objc public var initialSetupCompletion: (() -> Void)?

    internal let schemeHandler: SchemeHandler
    internal let dataStore: MWKDataStore

    private let cacheController: ArticleCacheController
    private var whichCameFirstCoordinator: WhichCameFirstCoordinator?

    internal var willDisplayCampaignModal: Bool? {
        didSet {
            WTip.willDisplayCampaignModal = willDisplayCampaignModal
        }
    }
    
    internal var willDisplayYearInReviewModal: Bool? {
        didSet {
            WTip.willDisplayYearInReviewModal = willDisplayYearInReviewModal
        }
    }

    /// True while the Year in Review announcement loads and shows, so a second appearance of the
    /// article does not start it twice.
    private var isPresentingYearInReview = false

    private lazy var tabsCoordinator: TabsOverviewCoordinator? = { [weak self] in
        guard let self, let nav = self.navigationController else { return nil }
        return TabsOverviewCoordinator(
            navigationController: nav,
            theme: self.theme,
            dataStore: self.dataStore
        )
    }()

    // Coordinator
    private var _profileCoordinator: ProfileCoordinator?
    private var profileCoordinator: ProfileCoordinator? {

        guard let navigationController,
        let yirCoordinator = self.yirCoordinator else {
            return nil
        }

        guard let existingProfileCoordinator = _profileCoordinator else {
            _profileCoordinator = ProfileCoordinator(navigationController: navigationController, theme: theme, dataStore: dataStore, donateSouce: .articleProfile(articleURL), logoutDelegate: self, sourcePage: ProfileCoordinatorSource.article, yirCoordinator: yirCoordinator)
            _profileCoordinator?.badgeDelegate = self
            return _profileCoordinator
        }

        return existingProfileCoordinator
    }

    private var yirDataController: WMFYearInReviewDataController? {
        return try? WMFYearInReviewDataController()
    }

    private var _yirCoordinator: YearInReviewCoordinator?
    var yirCoordinator: YearInReviewCoordinator? {

        guard let navigationController,
              let yirDataController else {
            return nil
        }

        guard let existingYirCoordinator = _yirCoordinator else {
            _yirCoordinator = YearInReviewCoordinator(navigationController: navigationController, theme: theme, dataStore: dataStore, dataController: yirDataController)
            _yirCoordinator?.badgeDelegate = self
            return _yirCoordinator
        }

        return existingYirCoordinator
    }

    var session: Session {
        return dataStore.session
    }

    var configuration: Configuration {
        return dataStore.configuration
    }

    var project: WikimediaProject? {
        guard let siteURL = articleURL.wmf_site,
              let project = WikimediaProject(siteURL: siteURL) else {
            return nil
        }
        return project
    }

    internal var authManager: WMFAuthenticationManager {
        return dataStore.authenticationManager
    }

    internal lazy var fetcher: ArticleFetcher = ArticleFetcher(session: session, configuration: configuration)

    private var leadImageHeight: CGFloat = 210

    private var contentSizeObservation: NSKeyValueObservation? = nil

    /// Current ETag of the web content response. Used to verify when content has changed on the server.
    var currentETag: String?

    /// Used to delay reloading the web view to prevent `UIScrollView` jitter
    fileprivate var shouldPerformWebRefreshAfterScrollViewDeceleration = false

    lazy var refreshControl: UIRefreshControl = {
        let rc = UIRefreshControl()
        rc.addTarget(self, action: #selector(refresh), for: .valueChanged)
        return rc
    }()

    lazy var referenceWebViewBackgroundTapGestureRecognizer: UITapGestureRecognizer = {
        let tapGR = UITapGestureRecognizer(target: self, action: #selector(tappedWebViewBackground))
        tapGR.delegate = self
        webView.scrollView.addGestureRecognizer(tapGR)
        tapGR.isEnabled = false
        return tapGR
    }()

    // Coordinator used to navigate a user to the donate form from campaign modal
    var donateCoordinator: DonateCoordinator?

    // Coordinator used to navigate a user to the donation reminder setup screen from campaign modal
    var donationReminderSetupCoordinator: DonationReminderSetupCoordinator?

    var isShowingDonateFlowFromDonationReminderCard = false

    var shownWrapUpCard: WMFDonationReminderDataController.WrapUpCard?

    var localDonationCountBeforeDonateFlow = 0

    var topSafeAreaOverlayHeightConstraint: NSLayoutConstraint?
    var topSafeAreaOverlayView: UIView?

    private var tocStackViewTopConstraint: NSLayoutConstraint?

    internal var articleViewSource: ArticleSource

    /// Held while the evergreen account creation prompt is on screen, since it owns its outcome reporting.
    var evergreenAccountCreationCoordinator: EvergreenAccountCreationCoordinator?

    // Properties related to tracking number of seconds this article is viewed.
    var pageViewObjectID: NSManagedObjectID?
    let previousPageViewObjectID: NSManagedObjectID?

    /// Owns the rules for when this article is accumulating reading time. See WMFReadingIntervalTracker — in particular, multiple ArticleViewControllers stay alive at once (navigation stack, other tab bar stacks, article tabs) and all observe the app-wide active notification, so only the on-screen one may resume.
    var readingIntervalTracker = WMFReadingIntervalTracker()

    // Article Tabs-related properties
    var coordinator: ArticleTabCoordinating?
    var previousArticleTab: WMFArticleTabsDataController.WMFArticle? = nil
    var nextArticleTab: WMFArticleTabsDataController.WMFArticle? = nil
    let tabDataController = WMFArticleTabsDataController.shared

    private var isMainPage: Bool {
        articleURL.wmf_title == "Main Page"
    }
    
    var wTip = WTip()
    var wTipObservationTask: Task<Void, Never>?
    weak var tooltipVC: TipUIPopoverViewController?

    @objc init?(articleURL: URL, dataStore: MWKDataStore, theme: Theme, source: ArticleSource, schemeHandler: SchemeHandler? = nil, previousPageViewObjectID: NSManagedObjectID? = nil) {

        guard let article = dataStore.fetchOrCreateArticle(with: articleURL) else {
                return nil
        }
        let cacheController = dataStore.cacheController.articleCache

        self.articleURL = articleURL
        self.articleLanguageCode = articleURL.wmf_languageCode ?? Locale.current.language.languageCode?.identifier ?? "en"
        self.article = article

        self.dataStore = dataStore
        self.schemeHandler = schemeHandler ?? SchemeHandler(scheme: "app", session: dataStore.session)
        self.cacheController = cacheController
        self.articleViewSource = source
        self.previousPageViewObjectID = previousPageViewObjectID

        super.init(nibName: nil, bundle: nil)
        self.theme = theme
        
        configureHidesBottomBarWhenPushed()
    }

    deinit {
        contentSizeObservation?.invalidate()
        messagingController.removeScriptMessageHandler()
        articleLoadWaitGroup = nil
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: WebView

    private(set) var messagingController = ArticleWebMessagingController()

    lazy var webViewConfiguration: WKWebViewConfiguration = {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(schemeHandler, forURLScheme: schemeHandler.scheme)

        if WMFDeveloperSettingsDataController.shared.allowGestureZoomArticleWebview {
            configuration.ignoresViewportScaleLimits = true
        }

        return configuration
    }()

    lazy var webView: WKWebView = {
        let webView = WMFWebView(frame: .zero, configuration: webViewConfiguration)
        webView.translatesAutoresizingMaskIntoConstraints = false
#if DEBUG
        webView.isInspectable = true
#endif
        return webView
    }()

    /// Shows while the web view is hidden, so the reader sees that the article is loading.
    lazy var loadingIndicator: UIActivityIndicatorView = {
        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.translatesAutoresizingMaskIntoConstraints = false
        indicator.hidesWhenStopped = true
        return indicator
    }()

    // MARK: Find In Page

    var findInPage = ArticleFindInPageState()

    /// The web view scroll view's `contentInset.bottom` before the find-in-page keyboard was shown, so it can be restored when the keyboard is dismissed.
    var findInPageBaseScrollViewBottomInset: CGFloat?

    // MARK: Responder chain

    override var canBecomeFirstResponder: Bool {
        return findInPage.view != nil
    }

    override var inputAccessoryView: UIView? {
        return findInPage.view
    }

    override func buildMenu(with builder: any UIMenuBuilder) {

        let shareMenuItemTitle = CommonStrings.shareMenuTitle
        let shareAction = UIAction(title: shareMenuItemTitle) { [weak self] _ in
            self?.shareMenuItemTapped()
        }
        let editMenuItemTitle = CommonStrings.editContextMenuTitle
        let editAction = UIAction(title: editMenuItemTitle) { [weak self]  _ in
            self?.editMenuItemTapped()
        }

        builder.remove(menu: .share)
        let menu = UIMenu(title: String(), image: nil, identifier: nil, options: .displayInline, children: [shareAction, editAction])
        builder.insertSibling(menu, afterMenu: .standardEdit)

        super.buildMenu(with: builder)
    }

    // MARK: Lead Image

    @objc func userDidTapLeadImage() {
        showLeadImage()
    }

    func loadLeadImage(with leadImageURL: URL) {
        leadImageHeightConstraint.constant = leadImageHeight
        leadImageView.wmf_setImage(with: leadImageURL, detectFaces: true, failure: { (error) in
            DDLogWarn("Error loading lead image: \(error)")
        }) {
            self.updateLeadImageMargins()
            self.updateArticleMargins()

            /// see implementation in `extension ArticleViewController: UIContextMenuInteractionDelegate`
            let interaction = UIContextMenuInteraction(delegate: self)
            self.leadImageView.addInteraction(interaction)
        }
    }

    lazy var leadImageLeadingMarginConstraint: NSLayoutConstraint = {
        return leadImageView.leadingAnchor.constraint(equalTo: leadImageContainerView.leadingAnchor)
    }()

    lazy var leadImageTrailingMarginConstraint: NSLayoutConstraint = {
        return leadImageContainerView.trailingAnchor.constraint(equalTo: leadImageView.trailingAnchor)
    }()

    lazy var leadImageHeightConstraint: NSLayoutConstraint = {
        return leadImageContainerView.heightAnchor.constraint(equalToConstant: 0)
    }()

    lazy var leadImageView: UIImageView = {
        let imageView = NoIntrinsicContentSizeImageView(frame: .zero)
        imageView.isUserInteractionEnabled = true
        imageView.clipsToBounds = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFill
        imageView.accessibilityIgnoresInvertColors = true
        imageView.isAccessibilityElement = true
        imageView.accessibilityIdentifier = AccessibilityIdentifiers.Article.leadImage
        let tapGR = UITapGestureRecognizer(target: self, action: #selector(userDidTapLeadImage))
        imageView.addGestureRecognizer(tapGR)
        return imageView
    }()

    lazy var leadImageBorderHeight: CGFloat = {
        let scale = UIScreen.main.scale
        return scale > 1 ? 0.5 : 1
    }()

    lazy var leadImageContainerView: UIView = {

        let height: CGFloat = 10
        let containerView = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: height))
        containerView.clipsToBounds = true
        containerView.translatesAutoresizingMaskIntoConstraints = false

        let borderView = UIView(frame: CGRect(x: 0, y: height - leadImageBorderHeight, width: 1, height: leadImageBorderHeight))
        borderView.backgroundColor = UIColor(white: 0, alpha: 0.2)
        borderView.autoresizingMask = [.flexibleTopMargin, .flexibleWidth]

        leadImageView.frame = CGRect(x: 0, y: 0, width: 1, height: height - leadImageBorderHeight)
        containerView.addSubview(leadImageView)
        containerView.addSubview(borderView)
        return containerView
    }()

    lazy var refreshOverlay: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.alpha = 0
        view.backgroundColor = .black
        view.isUserInteractionEnabled = true
        return view
    }()

    override func updateViewConstraints() {
        super.updateViewConstraints()
        updateLeadImageMargins()
    }

    func updateLeadImageMargins() {
        let doesArticleUseLargeMargin = (tableOfContentsController.viewController.displayMode == .inline && !tableOfContentsController.viewController.isVisible)
        var marginWidth: CGFloat = 0
        if doesArticleUseLargeMargin {
            marginWidth = articleHorizontalMargin
        }
        leadImageLeadingMarginConstraint.constant = marginWidth
        leadImageTrailingMarginConstraint.constant = marginWidth
    }

    // MARK: Layout

    override func viewLayoutMarginsDidChange() {
        super.viewLayoutMarginsDidChange()
        updateArticleMargins()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        tableOfContentsController.updateVerticalPaddings(top: 10, bottom: 0)
    }

    internal func updateArticleMargins() {

        let defaultUpdateBlock = {
            self.messagingController.updateMargins(with: self.articleMargins, leadImageHeight: self.leadImageHeightConstraint.constant)
        }

        defaultUpdateBlock()

        updateLeadImageMargins()
        updateLeadImageZoomTransform()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        stashOffsetPercentage()
        super.viewWillTransition(to: size, with: coordinator)
        let marginUpdater: ((UIViewControllerTransitionCoordinatorContext) -> Void) = { _ in self.updateArticleMargins() }

        coordinator.animate(alongsideTransition: marginUpdater) { [weak self] _ in

            // Upon rotation completion, recalculate more button popover position
            guard let self, let toolbarController else {
                return
            }
            
            self.watchlistController.calculatePopoverPosition(sender: toolbarController.moreButton, sourceView: toolbarController.moreButtonSourceView, sourceRect: toolbarController.moreButtonSourceRect)

            self.calculateTopSafeAreaOverlayHeight()
        }
    }

    // MARK: Loading

    var state: ViewState = .initial {
        didSet {
            switch state {
            case .initial:
                break
            case .reloading:
                fallthrough
            case .loading, .loaded:
                rethemeWebViewIfNecessary()
            case .error:
                break
            }
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        setup()

        setupForStateRestorationIfNecessary()

        WTip.isCompactWidth = traitCollection.horizontalSizeClass == .compact
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitHorizontalSizeClass.self, UITraitVerticalSizeClass.self]) { [weak self] (viewController: Self, previousTraitCollection: UITraitCollection) in
            guard let self else { return }
            WTip.isCompactWidth = traitCollection.horizontalSizeClass == .compact
            self.tableOfContentsController.update(with: self.traitCollection)
            self.toolbarController?.update()

            if #available(iOS 18, *) {
                if UIDevice.current.userInterfaceIdiom == .pad {
                    if previousTraitCollection.horizontalSizeClass != self.traitCollection.horizontalSizeClass {
                        self.configureNavigationBar()
                    }
                }
            }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableOfContentsController.setup(with: traitCollection)
        toolbarController?.update()
        loadIfNecessary()
        startSignificantlyViewedTimer()
        configureNavigationBar()
    }

    var isFirstAppearance = true
    var needsTabsIconImpressonOnCancel = false

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        
        if (toolbarController?.currentItems.count ?? 0) > 0 {
            navigationController?.setToolbarHidden(false, animated: false)
        }
        
        presentModalsIfNeeded()
        removeDonationReminderCardIfNeeded()
        trackArticleDidAppear()
        coordinator?.syncTabsOnArticleAppearance()
        loadNextAndPreviousArticleTabs()
        scheduleSemanticSearchFeedbackIfNeeded()

        if let project {
            if isMainPage {
                ArticleTabsFunnel.shared.logIconImpression(interface: .mainPage, project: project)
            } else {
                ArticleTabsFunnel.shared.logIconImpression(interface: .article, project: project)
            }
        }
    }

    @objc func userDidTapProfile() {
        guard let languageCode = dataStore.languageLinkController.appLanguage?.languageCode,
        let metricsID = DonateCoordinator.metricsID(for: .articleProfile(articleURL), languageCode: languageCode),
        let project else { return }

        DonateFunnel.shared.logArticleProfile(project: project, metricsID: metricsID)
        profileCoordinator?.start()
    }

    var showTabsOverview: (() -> Void)?

    @objc func userDidTapTabs() {
        tabsCoordinator?.start()
        if let wikimediaProject = WikimediaProject(siteURL: articleURL) {
            if isMainPage {
                ArticleTabsFunnel.shared.logIconClick(interface: .mainPage, project: wikimediaProject)
            } else {
                ArticleTabsFunnel.shared.logIconClick(interface: .article, project: wikimediaProject)
            }
        }
    }

    /// Modal presentation priority chain for the Article view:
    ///   1. Fundraising        →  if shown, stop. Also defers Year in Review to the next app open.
    ///   2. Year in Review     →  if shown, stop.
    ///   3. Games announcement →  shown only when both of the above decline.
    ///
    /// If any higher-priority modal is shown, the games announcement is deferred to the next launch.
    /// Only one modal is ever presented per appearance.
    private func presentModalsIfNeeded() {
        presentFundraisingOrYearInReviewOrGamesIfNeeded()
    }

    /// Called at the tail of the modal chain (after fundraising and YIR have both declined).
    /// If something unexpected appears before the async check resolves (e.g. background login/2FA),
    /// the safety-net guard on presentedViewController drops the attempt and defers to next launch.
    private func presentGamesAnnouncementIfNeeded() {
        // Not using `sceneDelegate.didOpenAppFromExternalLink` here since it's persistent across the whole session
        // If a user taps an internal link from the current deeplinked article, they won't get the games announcement since that flag will still be true
        guard articleViewSource != .external_link else {
            return
        }
        let gamesDataController = WMFGamesDataController()
        let todayDateString = todayDateString()

        Task { [weak self] in
            guard let self else { return }
            guard await gamesDataController.shouldShowGamesAnnouncement(date: todayDateString) else {
                // Nothing else wanted the screen, so the lowest priority prompt gets its turn.
                self.presentEvergreenAccountCreationPromptIfNeeded()
                return
            }
            // Safety net: bail if something unexpected appeared (e.g. background login/2FA).
            guard self.presentedViewController == nil else { return }
            self.presentGamesAnnouncementAlert(gamesDataController: gamesDataController)
        }
    }

    private func presentGamesAnnouncementAlert(gamesDataController: WMFGamesDataController) {
        guard let navigationController else { return }

        // Never present over an existing modal — doing so crashes with "already presenting". Defer to next launch.
        guard navigationController.presentedViewController == nil else { return }

        // Mark as seen as soon as it is displayed so it is never shown again if user taps background to dismiss
        gamesDataController.markGamesAnnouncementSeen()

        let alert = UIAlertController(
            title: CommonStrings.gamesAnnouncementTitle,
            message: CommonStrings.gamesAnnouncementMessage,
            preferredStyle: .actionSheet
        )

        let playAction = UIAlertAction(title: CommonStrings.gamesAnnouncementPlayButton, style: .default) { [weak self] _ in
            guard let self else { return }
            gameInstrument.submitInteraction(
                action: "click",
                actionSource: "game_announce",
                elementId: "game_enter"
            )
            let siteURL = dataStore.languageLinkController.appLanguage?.siteURL
            let coordinator = WhichCameFirstCoordinator(navigationController: navigationController, theme: self.theme, dataStore: dataStore, siteURL: siteURL)
            coordinator.didFinish = { [weak self] in self?.whichCameFirstCoordinator = nil }
            self.whichCameFirstCoordinator = coordinator
            coordinator.start()
        }
        alert.addAction(playAction)

        alert.addAction(UIAlertAction(title: CommonStrings.noThanksTitle, style: .default) { [weak self] _ in
            self?.gameInstrument.submitInteraction(
                action: "click",
                actionSource: "game_announce",
                elementId: "game_later"
            )
        })
        
        alert.preferredAction = playAction
        alert.view.tintColor = theme.colors.link

        if let popover = alert.popoverPresentationController {
            popover.sourceView = navigationController.view
            popover.sourceRect = CGRect(x: navigationController.view.bounds.midX, y: navigationController.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }

        gameInstrument.submitInteraction(
            action: "impression",
            actionSource: "game_announce"
        )
        navigationController.present(alert, animated: true)
    }
    
    private func todayDateString() -> String {
        let formatter = DateFormatter.onThisDayAPIDateFormatter
        return formatter.string(from: Date())
    }

    private func presentFundraisingOrYearInReviewOrGamesIfNeeded() {
        // Fundraising outranks Year in Review, and resolves asynchronously, so the rest of the
        // chain runs from its callback.
        showFundraisingCampaignAnnouncementIfNeeded(onNothingShown: { [weak self] in
            guard let self else { return }

            guard self.needsYearInReviewAnnouncement() else {
                self.willDisplayYearInReviewModal = false
                self.presentGamesAnnouncementIfNeeded()
                return
            }

            // A second appearance while the first one is still loading must not start it again.
            guard !self.isPresentingYearInReview else { return }
            self.isPresentingYearInReview = true

            // Held true while the announcement loads, so a tooltip does not appear under it.
            self.willDisplayYearInReviewModal = true

            Task { @MainActor [weak self] in
                guard let self else { return }
                defer { self.isPresentingYearInReview = false }

                if await self.presentYearInReviewAnnouncement() {
                    // YIR showed — games deferred to next launch.
                    self.updateProfileButton()
                } else {
                    // It did not show, so the next prompt gets its turn.
                    self.willDisplayYearInReviewModal = false
                    self.presentGamesAnnouncementIfNeeded()
                }
            }
        })
    }

    @objc private func wButtonTapped(_ sender: UIButton) {
        wTip.invalidate(reason: .actionPerformed)
        navigationController?.popToRootViewController(animated: true)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        
        if navigationController?.viewControllers.last is ArticleViewController {
            // We are moving to another ArticleViewController. Not hiding the system toolbar for a smoother transition.
        } else {
            navigationController?.setToolbarHidden(true, animated: true)
        }
        
        NotificationCenter.default.post(name: NSNotification.articleViewControllerDidDisappear, object: nil)
        wTipObservationTask?.cancel()
        wTipObservationTask = nil
        skipSemanticSearchFeedback(reason: .leftArticle)
        saveArticleScrollPosition()
        stopSignificantlyViewedTimer()
        trackArticleWillDisappear()

        guard #available(iOS 18.0, *),
              UIDevice.current.userInterfaceIdiom == .pad else {
            return
        }

        self.tabBarController?.setTabBarHidden(false, animated: true)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        removeDonationReminderCardAfterNavigationAway()
    }

    // MARK: Article load

    var articleLoadWaitGroup: DispatchGroup?

    func loadIfNecessary() {
        guard state == .initial else {
            return
        }
        load()
    }

    func load() {
        state = .loading

        setupPageContentServiceJavaScriptInterface {
            let cachePolicy: WMFCachePolicy? = self.isRestoringState ? .foundation(.returnCacheDataElseLoad) : nil
            self.loadPage(cachePolicy: cachePolicy, revisionID: self.initialLoadRevisionID)
        }
    }

    /// Waits for the article and article summary to finish loading (or re-loading) and performs post load actions
    private func setupArticleLoadWaitGroup() {
        assert(Thread.isMainThread)

        guard articleLoadWaitGroup == nil else {
            return
        }

        articleLoadWaitGroup = DispatchGroup()
        articleLoadWaitGroup?.enter() // will leave on setup complete
        articleLoadWaitGroup?.notify(queue: DispatchQueue.main) { [weak self] in

            guard let self = self else {
                return
            }

            self.setupFooter()
            self.shareIfNecessary()
            self.restoreScrollStateIfNecessary()
            self.logPageViewAfterArticleLoad()
            self.toolbarController?.setToolbarButtons(enabled: true)
            self.articleLoadWaitGroup = nil
        }
    }

    private func logPageViewAfterArticleLoad() {
        guard let pageID = article.pageID,
        let siteURL = self.articleURL.wmf_site,
              let project = WikimediaProject(siteURL: siteURL) else {
            return
        }

        ArticleLinkInteractionFunnel.shared.logArticleView(pageID: pageID.intValue, project: project, source: articleViewSource)
    }

    // Loads various additional data about the article from MediaWiki
    func loadMediaWikiInfoAndUpdateToolbar() {

        guard let title = articleURL.wmf_title,
            let siteURL = articleURL.wmf_site,
            let project = WikimediaProject(siteURL: siteURL)?.wmfProject else {
                return
        }

        let needsCategories = !isMainPage
        let authenticationManager = self.dataStore.authenticationManager
        let isPermanent = authenticationManager.authStateIsPermanent
        let needsUserInfo = isPermanent && authenticationManager.permanentUser(siteURL: siteURL) == nil
        guard let request = try? WMFArticleDataController.ArticleInfoRequest(needsWatchedStatus: isPermanent, needsRollbackRights: false, needsCategories: needsCategories, needsUserInfo: needsUserInfo) else {
            self.needsWatchButton = false
            self.needsUnwatchHalfButton = false
            self.needsUnwatchFullButton = false
            self.toolbarController?.updateMoreButton(needsWatchButton: self.needsWatchButton, needsUnwatchHalfButton: self.needsUnwatchHalfButton, needsUnwatchFullButton: self.needsUnwatchFullButton, previousArticleTab: self.previousArticleTab, nextArticleTab: self.nextArticleTab)
            return
        }

        WMFArticleDataController().fetchArticleInfo(title: title, project: project, request: request) { [weak self] result in

            guard let self else { return }

            switch result {
            case .success(let info):

                DispatchQueue.main.async {
                    // Seed the user cache with this wiki's user info, so EditAttemptStep events carry the correct per-wiki user_id and edit count without an extra fetch.
                    if let userInfo = info.userInfo {
                        let user = WMFCurrentUser(
                            userID: userInfo.userID,
                            globalUserID: userInfo.globalUserID ?? 0,
                            name: userInfo.name,
                            groups: userInfo.groups,
                            editCount: userInfo.editCount,
                            isBlocked: userInfo.isBlocked,
                            isIP: userInfo.isIP,
                            isTemp: userInfo.isTemp,
                            registrationDateString: userInfo.registrationDateString
                        )
                        self.dataStore.authenticationManager.seedUserCacheIfNeeded(user: user, siteURL: siteURL)
                    }

                    self.needsWatchButton = !info.watched
                    self.needsUnwatchHalfButton = info.watched && info.watchlistExpiry != nil
                    self.needsUnwatchFullButton = info.watched && info.watchlistExpiry == nil

                    self.toolbarController?.updateMoreButton(needsWatchButton: self.needsWatchButton, needsUnwatchHalfButton: self.needsUnwatchHalfButton, needsUnwatchFullButton: self.needsUnwatchFullButton, previousArticleTab: self.previousArticleTab, nextArticleTab: self.nextArticleTab)

                    if needsCategories {
                        self.saveCategories(categories: info.categories, articleTitle: title, project: project)
                    }
                }

            case .failure(let error):
                DDLogError("Error fetching article MediaWiki info: \(error)")
            }
        }
    }

    func loadNextAndPreviousArticleTabs() {
        Task { [weak self] in
            guard let self else { return }

            if let tabIdentifier = self.coordinator?.tabIdentifier {
                self.previousArticleTab = try? await tabDataController.getAdjacentArticleInTab(tabIdentifier: tabIdentifier, isPrev: true)
                self.nextArticleTab = try? await tabDataController.getAdjacentArticleInTab(tabIdentifier: tabIdentifier, isPrev: false)
            }

            Task { @MainActor in
                self.toolbarController?.updateMoreButton(needsWatchButton: self.needsWatchButton, needsUnwatchHalfButton: self.needsUnwatchHalfButton, needsUnwatchFullButton: self.needsUnwatchFullButton, previousArticleTab: self.previousArticleTab, nextArticleTab: self.nextArticleTab)
            }
        }
    }

    internal func loadSummary(oldState: ViewState) {
        guard let key = article.inMemoryKey else {
            return
        }

        var oldFeedPreview: WMFFeedArticlePreview?
        if isWidgetCachedFeaturedArticle {
            oldFeedPreview = article.feedArticlePreview()
        }

        articleLoadWaitGroup?.enter()
        let cachePolicy: URLRequest.CachePolicy? = oldState == .reloading ? .reloadRevalidatingCacheData : nil

        self.dataStore.articleSummaryController.updateOrCreateArticleSummaryForArticle(withKey: key, cachePolicy: cachePolicy) { (article, error) in
            defer {
                self.articleLoadWaitGroup?.leave()
            }
            guard let article = article else {
                return
            }
            self.article = article

            if let oldFeedPreview,
               let newFeedPreview = article.feedArticlePreview(),
            oldFeedPreview != newFeedPreview {
                SharedContainerCacheClearFeaturedArticleWrapper.clearOutFeaturedArticleWidgetCache()
                WidgetController.shared.reloadFeaturedArticleWidgetIfNecessary()
            }

            // Handle redirects
            guard let newKey = article.inMemoryKey, newKey != key, let newURL = article.url else {
                return
            }
            self.articleURL = newURL
            self.addToHistory()
        }
    }

    func loadPage(cachePolicy: WMFCachePolicy? = nil, revisionID: UInt64? = nil) {
        defer {
            callLoadCompletionIfNecessary()
        }

        guard var request = try? fetcher.mobileHTMLRequest(articleURL: articleURL, revisionID: revisionID, scheme: schemeHandler.scheme, cachePolicy: cachePolicy, isPageView: true) else {
            showGenericError()
            state = .error
            return
        }

        // Add the URL fragment to request, if the fragment exists
        if let articleFragment = URLComponents(url: articleURL, resolvingAgainstBaseURL: true)?.fragment,
           let url = request.url,
           var urlComponents = URLComponents(url: url, resolvingAgainstBaseURL: true) {
            urlComponents.fragment = articleFragment
            request.url = urlComponents.url
        }

        webView.load(request)
    }

    func syncCachedResourcesIfNeeded() {
        guard let groupKey = articleURL.wmf_databaseKey else {
            return
        }

        fetcher.isCached(articleURL: articleURL) { [weak self] (isCached) in

            guard let self = self,
                isCached else {
                    return
            }

            self.cacheController.syncCachedResources(url: self.articleURL, groupKey: groupKey) { (result) in
                switch result {
                case .success(let itemKeys):
                    DDLogDebug("successfully synced \(itemKeys.count) resources")
                case .failure(let error):
                    DDLogError("failed to synced resources for \(groupKey): \(error)")
                }
            }
        }
    }

    // MARK: Navigation Bar
    
    private var searchButtonItem: UIBarButtonItem {
        let image = WMFSFSymbolIcon.for(symbol: .magnifyingGlass)
        let searchButton = UIBarButtonItem(image: image, style: .plain, target: self, action: #selector(userDidTapSearch))
        searchButton.accessibilityLabel = CommonStrings.searchButtonAccessibilityHint
        searchButton.accessibilityIdentifier = AccessibilityIdentifiers.Article.searchButton
        return searchButton
    }

    private func configureNavigationBar() {

        let wButton = UIButton(type: .custom)
        if #available(iOS 26.0, *) {
            var config = UIButton.Configuration.glass()
            config.image = UIImage(named: "W")
            config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 6, bottom: 4, trailing: 6)
            wButton.configuration = config
        } else {
            wButton.setImage(UIImage(named: "W"), for: .normal)
        }
        wButton.addTarget(self, action: #selector(wButtonTapped(_:)), for: .touchUpInside)
        wButton.accessibilityIdentifier = AccessibilityIdentifiers.Article.homeButton

        var titleConfig: WMFNavigationBarTitleConfig = WMFNavigationBarTitleConfig(title: articleURL.wmf_title ?? "", customView: wButton, alignment: .centerCompact)

        let backButtonConfig = WMFNavigationBarBackButtonConfig(needsCustomTruncateBackButtonTitle: false, backButtonDisplayMode: .minimal)

        let profileButtonConfig = profileButtonConfig(target: self, action: #selector(userDidTapProfile), dataStore: dataStore, yirDataController: yirDataController)

        var tabsLeadingButton: UIBarButtonItem?
        
        if #available(iOS 18, *) {
            if UIDevice.current.userInterfaceIdiom == .pad && traitCollection.horizontalSizeClass == .regular {
                titleConfig = WMFNavigationBarTitleConfig(title: articleURL.wmf_title ?? "", customView: nil, alignment: .hidden)
            } else if UIDevice.current.userInterfaceIdiom == .phone {
                tabsLeadingButton = searchButtonItem
            }
        } else if UIDevice.current.userInterfaceIdiom == .phone {
            tabsLeadingButton = searchButtonItem
        }
        
        let tabsButtonConfig = tabsButtonConfig(target: self, action: #selector(userDidTapTabs), dataStore: dataStore, leadingBarButtonItem: tabsLeadingButton)

        configureNavigationBar(titleConfig: titleConfig, backButtonConfig: backButtonConfig, closeButtonConfig: nil, profileButtonConfig: profileButtonConfig, tabsButtonConfig: tabsButtonConfig, searchBarConfig: nil, hideNavigationBarOnScroll: true)

        let returnAccessibilityTitle = WMFLocalizedString("article-return-button-accessibility-title", value: "Return to: %1$@", comment: "Accessibility title read by assistive technologies for the button that takes the user back to the previous article. The %1$@ placeholder is replaced with the previous article title.")
        navigationItem.backBarButtonItem?.accessibilityLabel = String.localizedStringWithFormat(returnAccessibilityTitle, articleURL.wmf_title ?? String())
    }

    @objc func userDidTapSearch() {
        // todo: fix logging source, custom tab config? .appendArticleAndAssignCurrentTabAndCleanoutFutureArticles
        let searchVC = SearchViewController(source: .article)
        searchVC.dataStore = dataStore
        searchVC.theme = theme
        navigationController?.pushViewController(searchVC, animated: true)
    }

    private func updateProfileButton() {

        let config = self.profileButtonConfig(target: self, action: #selector(userDidTapProfile), dataStore: dataStore, yirDataController: yirDataController)

        updateNavigationBarProfileButton(needsBadge: config.needsBadge, needsBadgeLabel: CommonStrings.profileButtonBadgeTitle, noBadgeLabel: CommonStrings.profileButtonTitle)
    }

    // MARK: History

    func addToHistory() {
        try? article.addToReadHistory()
    }

    var significantlyViewedTimer: Timer?

    func startSignificantlyViewedTimer() {
        guard significantlyViewedTimer == nil, !article.wasSignificantlyViewed else {
            return
        }

        significantlyViewedTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: false, block: { [weak self] (timer) in

            guard let self else {
                return
            }

            self.article.wasSignificantlyViewed = true
            self.stopSignificantlyViewedTimer()
        })
    }

    func stopSignificantlyViewedTimer() {
        significantlyViewedTimer?.invalidate()
        significantlyViewedTimer = nil
    }

    // MARK: Scroll State Restoration

    /// Tracks desired scroll restoration.
    /// This occurs when a user is re-opening the app and expects the article to be scrolled to the last position they were reading at or when a user taps on a link that goes to a particular section in another article.
    /// The state needs to be preserved because the given offset or anchor will not be availble until after the page fully loads.
    /// `scrollToOffset` and `scrollToAnchor` will track attempts made after each `webView.contentSize` change, hoping the requested offset or anchor is available. After a certain number of attempts, it's assumed that the value is invalid and the restoration logic gives up.
    private enum ScrollRestorationState {
        case none
        /// Scroll to absolute Y offset
        case scrollToOffset(_ offsetY: CGFloat, animated: Bool, attempt: Int = 1, maxAttempts: Int = 5, completion: ((Bool, Bool) -> Void)? = nil)
        /// Scroll to percentage Y offset
        case scrollToPercentage(_ percentageOffsetY: CGFloat)
        /// Scroll to anchor, an id of an element on the page
        case scrollToAnchor(_ anchor: String, attempt: Int = 1, maxAttempts: Int = 5, completion: ((Bool, Bool) -> Void)? = nil)
    }

    private var scrollRestorationState: ScrollRestorationState = .none

    /// Checks scrollRestorationState and performs the necessary scroll restoration
    private func restoreScrollStateIfNecessary() {
        switch scrollRestorationState {
        case .none:
            break
        case .scrollToOffset(let offset, let animated, let attempt, let maxAttempts, let completion):
            scrollRestorationState = .none
            self.scroll(to: CGPoint(x: 0, y: offset), animated: animated) { [weak self] (success) in
                guard !success, attempt < maxAttempts else {
                    completion?(success, attempt >= maxAttempts)
                    return
                }
                self?.scrollRestorationState = .scrollToOffset(offset, animated: animated, attempt: attempt + 1, maxAttempts: maxAttempts, completion: completion)
            }
        case .scrollToPercentage(let verticalOffsetPercentage):
            scrollRestorationState = .none
            webView.scrollView.verticalOffsetPercentage = verticalOffsetPercentage
        case .scrollToAnchor(let anchor, let attempt, let maxAttempts, let completion):
            scrollRestorationState = .none
            // An early attempt can run before the page script exists. Only the last attempt reports the error.
            self.scroll(to: anchor, animated: false, reportsErrors: attempt >= maxAttempts) { [weak self] (result) in
                switch result {
                case .scrolled:
                    completion?(true, attempt >= maxAttempts)
                case .anchorNotFound:
                    // The page has no such element. A retry can not find it: give up now.
                    completion?(false, true)
                case .failed:
                    guard attempt < maxAttempts else {
                        completion?(false, true)
                        return
                    }
                    self?.scrollRestorationState = .scrollToAnchor(anchor, attempt: attempt + 1, maxAttempts: maxAttempts, completion: completion)
                }
            }

            // HACK: Sometimes the `scroll_to_anchor` message is not triggered from the web view over the JS bridge, even after prepareForScrollToAnchor successfully goes through. This means the completion block above is queued to scrollToAnchorCompletions but never run. We are trying to scroll again here once more after a slight delay in hopes of triggering `scroll_to_anchor` again.
            DispatchQueue.main.asyncAfter(deadline: DispatchTime.now() + 0.3) { [weak self] in

                guard let self = self else {
                    return
                }

                // This conditional check should target the bug a little closer, since scrollToAnchorCompletions are cleaned out after the last `scroll_to_anchor` message is received. Remaining scrollToAnchorCompletions at this point indicates that likely we're hitting the missing `scroll_to_anchor` message bug.
                if self.scrollToAnchorCompletions.count > 0 {
                    self.scroll(to: anchor, animated: false)
                }
            }
        }
    }

    internal func stashOffsetPercentage() {
        let offset = webView.scrollView.verticalOffsetPercentage
        // negative and 0 offsets make small errors in scrolling, allow it to automatically handle those cases
        if offset > 0 {
            scrollRestorationState = .scrollToPercentage(offset)
        }
    }

    private func checkForScrollToAnchor(in response: HTTPURLResponse) {
        guard let fragment = response.url?.fragment, semanticSearchPassages.isEmpty else {
            return
        }

        // The fragment is percent-encoded in the URL. Element ids are not.
        scrollRestorationState = .scrollToAnchor(fragment.removingPercentEncoding ?? fragment, attempt: 1, completion: { [weak self] success, maxedAttempts in
            if success || maxedAttempts {
                self?.setWebViewHidden(false, animated: true)
            }
        })
    }

    // MARK: Article State Restoration

    /// Save article scroll position for restoration later
    func saveArticleScrollPosition() {
        getVisibleSection { (sectionId, anchor) in
            assert(Thread.isMainThread)
            self.article.viewedScrollPosition = Double(self.webView.scrollView.contentOffset.y)
            self.article.viewedFragment = anchor
            try? self.article.managedObjectContext?.save()
        }
    }

    /// Perform any necessary initial configuration for state restoration, or for a URL with a
    /// section: the article shows up already at the section, not scrolling from the top.
    func setupForStateRestorationIfNecessary() {
        guard isRestoringState || opensAtSection else {
            return
        }
        setWebViewHidden(true, animated: false)
    }

    var opensAtSection: Bool {
        articleURL.fragment != nil
    }

    /// Translates an article's viewedScrollPosition or viewedFragment values to a scrollRestorationState. These values are saved to the article object when the ArticleVC disappears,the app is backgrounded, or an edit is made and the article is reloaded.
    func assignScrollStateFromArticleFlagsIfNecessary() {
        guard isRestoringState else {
            return
        }
        isRestoringState = false
        let scrollPosition = CGFloat(article.viewedScrollPosition)
        if scrollPosition > 0 {
            scrollRestorationState = .scrollToOffset(scrollPosition, animated: false, completion: { [weak self] success, maxedAttempts in
                if success || maxedAttempts {
                    self?.setWebViewHidden(false, animated: true)
                }
            })
        } else if let fragment = article.viewedFragment {
            scrollRestorationState = .scrollToAnchor(fragment, completion: { [weak self] success, maxedAttempts in
                if success || maxedAttempts {
                    self?.setWebViewHidden(false, animated: true)
                }
            })
        } else {
            setWebViewHidden(false, animated: true)
        }
    }

    /// The web view is hidden while the article scrolls to its section or saved position.
    var isWebViewHidden: Bool {
        webView.alpha == 0
    }

    func setWebViewHidden(_ hidden: Bool, animated: Bool, completion: ((Bool) -> Void)? = nil) {
        if hidden {
            loadingIndicator.startAnimating()
        } else {
            loadingIndicator.stopAnimating()
        }
        let block = {
            self.webView.alpha = hidden ? 0 : 1
        }
        // The feedback prompt of a semantic search waits for the content to show.
        defer {
            if !hidden {
                scheduleSemanticSearchFeedbackIfNeeded()
            }
        }
        guard animated else {
            block()
            completion?(true)
            return
        }
        UIView.animate(withDuration: 0.3, animations: block, completion: completion)
    }

    func callLoadCompletionIfNecessary() {
        loadCompletion?()
        loadCompletion = nil
    }

    // MARK: Theme

    lazy var themesPresenter: ReadingThemesControlsArticlePresenter? = {
        guard let toolbarController else { return nil }

        return ReadingThemesControlsArticlePresenter(readingThemesControlsViewController: themesViewController, wkWebView: webView, readingThemesControlsToolbarItem: toolbarController.themeButton)
    }()

    private lazy var themesViewController: ReadingThemesControlsViewController = {
        return ReadingThemesControlsViewController(nibName: ReadingThemesControlsViewController.nibName, bundle: nil)
    }()

    override func apply(theme: Theme) {
        super.apply(theme: theme)

        guard viewIfLoaded != nil else {
            return
        }

        view.backgroundColor = theme.colors.paperBackground
        webView.scrollView.indicatorStyle = theme.scrollIndicatorStyle
        loadingIndicator.color = theme.colors.secondaryText
        leadImageView.alpha = theme.imageOpacity
        toolbarController?.apply(theme: theme)
        tableOfContentsController.apply(theme: theme)
        findInPage.view?.apply(theme: theme)
        if state == .loaded {
            messagingController.updateTheme(theme)
        }
        yirCoordinator?.theme = theme
        profileCoordinator?.theme = theme

        updateProfileButton()

        themeNavigationBarCustomCenteredTitleView()
        themeTopSafeAreaOverlay()
        
        if let toolbar = navigationController?.toolbar {
            if #unavailable(iOS 26.0) {
                toolbar.setBackgroundImage(theme.navigationBarBackgroundImage, forToolbarPosition: .any, barMetrics: .default)
                toolbar.isTranslucent = true
                toolbar.barTintColor = theme.colors.paperBackground
                toolbar.backgroundColor = theme.colors.paperBackground
            }
        }

        messagingController.updateDarkModeMainPageIfNeeded(articleURL: articleURL, theme: theme)
    }

    private func rethemeWebViewIfNecessary() {
        // Sometimes the web view theme and article theme is out if sync
        // The last call to update the theme comes before the web view is fully loaded to accept a theme change
        // In this case we are checking and triggering a web view theme change once more after the JS bridge indicates it's loaded
        // https://phabricator.wikimedia.org/T275239
        if let webViewTheme = messagingController.parameters?.theme,
           webViewTheme != self.theme.webName {
            messagingController.updateTheme(theme)
        }
    }

    // MARK: Sharing

    private var isSharingWhenReady = false

    @objc public func shareArticleWhenReady() {
        isSharingWhenReady = true
    }

    func shareIfNecessary() {
        guard isSharingWhenReady else {
            return
        }
        isSharingWhenReady = false
        shareArticle()
    }

    // MARK: Navigation

    @objc(showAnchor:)
    func show(anchor: String) {
        dismiss(animated: false)
        scroll(to: anchor, animated: true)
    }

    // MARK: Refresh

    @objc public func refresh() {
        state = .reloading
        if !shouldPerformWebRefreshAfterScrollViewDeceleration {
            updateRefreshOverlay(visible: true)
        }
        shouldPerformWebRefreshAfterScrollViewDeceleration = true
    }

    /// Preserves the current scroll position, loads the provided revisionID or waits for a change in etag on the mobile-html response, then refreshes the page and restores the prior scroll position
    internal func waitForNewContentAndRefresh(_ revisionID: UInt64? = nil) {
        state = .reloading
        saveArticleScrollPosition()
        isRestoringState = true
        setupForStateRestorationIfNecessary()
        // If a revisionID was provided, just load that revision
        if let revisionID = revisionID {
            performWebViewRefresh(revisionID)
            return
        }
        // If no revisionID was provided, wait for the ETag to change
        guard let eTag = currentETag else {
            performWebViewRefresh()
            return
        }
        fetcher.waitForMobileHTMLChange(articleURL: articleURL, eTag: eTag, maxAttempts: 5) { (result) in
            DispatchQueue.main.async {
                switch result {
                case .failure(let error):
                    self.showError(error, sticky: true)
                    fallthrough
                default:
                    self.performWebViewRefresh()
                }
            }
        }
    }

    internal func performWebViewRefresh(_ revisionID: UInt64? = nil) {

        switch Configuration.current.environment {
        case .local(let options):
            if options.contains(.localPCS) {
                webView.reloadFromOrigin()
            } else {
                loadPage(cachePolicy: .noPersistentCacheOnError, revisionID: revisionID)
            }
        default:
            loadPage(cachePolicy: .noPersistentCacheOnError, revisionID: revisionID)
        }
    }

    internal func updateRefreshOverlay(visible: Bool, animated: Bool = true) {
        let duration = animated ? (visible ? 0.15 : 0.1) : 0.0
        let alpha: CGFloat = visible ? 0.3 : 0.0
        UIViewPropertyAnimator.runningPropertyAnimator(withDuration: duration, delay: 0, options: [.curveEaseIn], animations: {
            self.refreshOverlay.alpha = alpha
        })
        toolbarController?.setToolbarButtons(enabled: !visible)
    }

    internal func performWebRefreshAfterScrollViewDecelerationIfNeeded() {
        guard shouldPerformWebRefreshAfterScrollViewDeceleration else {
            return
        }
        webView.scrollView.showsVerticalScrollIndicator = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: {
            self.performWebViewRefresh()
        })
    }

    // MARK: Overrideable functionality

    internal func handleLink(with href: String) {
        guard !handleDonationReminderLinkIfNeeded(href: href) else { return }

        guard let resolvedURL = articleURL.resolvingRelativeWikiHref(href) else {
            showGenericError()
            return
        }
        // Check if this is the same article by comparing in-memory keys
        guard resolvedURL.wmf_inMemoryKey == articleURL.wmf_inMemoryKey else {

            let legacyNavigateAction = { [weak self] in
                let userInfo: [AnyHashable : Any] = [RoutingUserInfoKeys.source: RoutingUserInfoSourceValue.article.rawValue]
                self?.navigate(to: resolvedURL, userInfo: userInfo)
            }

            // first try to navigate using LinkCoordinator. If it fails, use the legacy approach.
            if let navigationController {

                let linkCoordinator = LinkCoordinator(navigationController: navigationController, url: resolvedURL, dataStore: dataStore, theme: theme, articleSource: .internal_link, previousPageViewObjectID: pageViewObjectID, tabConfig: .appendArticleAndAssignCurrentTabAndCleanoutFutureArticles)
                let success = linkCoordinator.start()
                guard success else {
                    legacyNavigateAction()
                    return
                }
            } else {
                legacyNavigateAction()
            }

            return
        }
        // Check for a fragment - if this is the same article and there's no fragment just do nothing?
        guard let anchor = resolvedURL.fragment?.removingPercentEncoding else {
            return
        }

        scroll(to: anchor, animated: true)
    }

    // MARK: Table of contents

    lazy var tableOfContentsController: ArticleTableOfContentsDisplayController = ArticleTableOfContentsDisplayController(articleView: webView, delegate: self, theme: theme)

    var tableOfContentsItems: [TableOfContentsItem] = [] {
        didSet {
            tableOfContentsController.viewController.reload()
        }
    }

    var previousContentOffsetYForTOCUpdate: CGFloat = 0

    func updateTableOfContentsHighlightIfNecessary() {
        guard tableOfContentsController.viewController.displayMode == .inline, tableOfContentsController.viewController.isVisible else {
            return
        }
        let scrollView = webView.scrollView
        guard abs(previousContentOffsetYForTOCUpdate - scrollView.contentOffset.y) > 15 else {
            return
        }
        guard scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating else {
            return
        }
        updateTableOfContentsHighlight()
    }

    func updateTableOfContentsHighlight() {
        previousContentOffsetYForTOCUpdate = webView.scrollView.contentOffset.y
        getVisibleSection { (sectionId, _) in
            self.tableOfContentsController.selectAndScroll(to: sectionId, animated: true)
        }
    }

    func updateTableOfContentsInsets() {
        let tocScrollView = tableOfContentsController.viewController.tableView
        let topOffsetY = 0 - tocScrollView.contentInset.top
        let wasAtTop = tocScrollView.contentOffset.y <= topOffsetY
        switch tableOfContentsController.viewController.displayMode {
        case .inline:
            tocScrollView.contentInset = webView.scrollView.contentInset
            tocScrollView.verticalScrollIndicatorInsets = webView.scrollView.verticalScrollIndicatorInsets
        case .modal:
            tocScrollView.contentInset = UIEdgeInsets(top: view.safeAreaInsets.top, left: 0, bottom: view.safeAreaInsets.bottom, right: 0)
            tocScrollView.scrollIndicatorInsets = tocScrollView.contentInset
        }
        guard wasAtTop else {
            return
        }
        tocScrollView.contentOffset = CGPoint(x: 0, y: topOffsetY)
    }

    // MARK: Scroll

    var scrollToAnchorCompletions: [ScrollToAnchorCompletion] = []
    var scrollViewAnimationCompletions: [() -> Void] = []

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateTableOfContentsHighlightIfNecessary()

        calculateNavigationBarHiddenState(scrollView: webView.scrollView)

        guard #available(iOS 18.0, *),
              UIDevice.current.userInterfaceIdiom == .pad else {
            return
        }

        let velocity = scrollView.panGestureRecognizer.velocity(in: scrollView).y

        if velocity < 0 { // Scrolling down
            tabBarController?.setTabBarHidden(true, animated: true)
        } else if velocity > 0 { // Scrolling up
            tabBarController?.setTabBarHidden(false, animated: true)
        }
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        updateLeadImageZoomTransform()
    }

    /// Scales the lead image, rendered outside the web view, to match the web view's zoom
    ///
    /// Scale about the content origin so the image stays edge-aligned with the
    /// zoomed contents of the web view
    func updateLeadImageZoomTransform() {
        guard WMFDeveloperSettingsDataController.shared.allowGestureZoomArticleWebview,
              WMFDeveloperSettingsDataController.shared.alsoZoomLeadImageWithArticleWebview else {
            return
        }

        let scale = webView.scrollView.zoomScale
        guard scale != 1 else {
            leadImageContainerView.transform = .identity
            return
        }
        let baseSize = leadImageContainerView.bounds.size
        guard baseSize.width > 0, baseSize.height > 0 else {
            return
        }
        // Scaling happens about the center; translate to keep the top-left at the content origin.
        let dx = baseSize.width * (scale - 1) / 2
        let dy = baseSize.height * (scale - 1) / 2
        leadImageContainerView.transform = CGAffineTransform(translationX: dx, y: dy)
            .scaledBy(x: scale, y: scale)
    }

    func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
        updateTableOfContentsHighlight()
        navigationController?.setNavigationBarHidden(false, animated: true)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        dismissReferencesPopover()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        performWebRefreshAfterScrollViewDecelerationIfNeeded()
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        if velocity == .zero {
            performWebRefreshAfterScrollViewDecelerationIfNeeded()
        }
    }

    // MARK: Analytics

    internal lazy var readingListsFunnel = ReadingListsFunnel.shared
}

private extension ArticleViewController {

    func setup() {
        addNotificationHandlers()
        setupToolbar()
        setupWebView()
        setupMessagingController()

        setupTopSafeAreaOverlay(scrollView: webView.scrollView)
        view.accessibilityIdentifier = AccessibilityIdentifiers.Article.view
    }

    // MARK: Notifications

    func addNotificationHandlers() {
        NotificationCenter.default.addObserver(self, selector: #selector(didReceiveArticleUpdatedNotification), name: NSNotification.Name.WMFArticleUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.textSizeChanged(notification:)), name: NSNotification.Name(rawValue: FontSizeSliderViewController.WMFArticleFontSizeUpdatedNotification), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applicationWillResignActive), name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applicationDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(coreDataStoreSetup), name: WMFNSNotification.coreDataStoreSetup, object: nil)
        contentSizeObservation = webView.scrollView.observe(\.contentSize) { [weak self] (scrollView, change) in
            self?.contentSizeDidChange()
        }
    }

    /// Track and debounce `contentSize` changes to wait for a desired scroll position to become available. See `ScrollRestorationState` for more information.
    func contentSizeDidChange() {
        // debounce
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(debouncedContentSizeDidChange), object: nil)
        perform(#selector(debouncedContentSizeDidChange), with: nil, afterDelay: 0.1)
    }

    @objc func debouncedContentSizeDidChange() {
        restoreScrollStateIfNecessary()
        scrollToSemanticSearchTargetIfReady()
    }

    @objc func didReceiveArticleUpdatedNotification(_ notification: Notification) {
        toolbarController?.setSavedState(isSaved: article.isAnyVariantSaved)
    }

    @objc func textSizeChanged(notification: Notification) {
        if let multiplier = notification.userInfo?[FontSizeSliderViewController.WMFArticleFontSizeMultiplierKey] as? Int {
            messagingController.updateTextSizeAdjustmentPercentage(multiplier)
        }
    }

    @objc func applicationWillResignActive(_ notification: Notification) {
        saveArticleScrollPosition()
        stopSignificantlyViewedTimer()
        trackAppWillResignActive()
    }

    @objc func applicationDidBecomeActive(_ notification: Notification) {
        startSignificantlyViewedTimer()
        trackAppDidBecomeActive()
    }

    @objc func coreDataStoreSetup(_ notification: Notification) {
        configureNavigationBar()

        // Sometimes there is a race condition where the Core Data store isn't yet ready to persist tabs information (for example, deep linking to an article when in a terminated state). We are trying again here.
        if coordinator?.tabIdentifier == nil || coordinator?.tabItemIdentifier == nil {
            Task {
                await coordinator?.trackArticleTab(articleViewController: self)
            }
        }
    }

    func setupMessagingController() {
        messagingController.delegate = self
    }

    func setupWebView() {
        
        let stackViewBottomConstraint: NSLayoutConstraint
        let containerView: UIView
        
        if #available(iOS 26.0, *) {
            let extensionView = UIBackgroundExtensionView()
            extensionView.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(extensionView)
            
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: extensionView.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: extensionView.trailingAnchor),
                view.topAnchor.constraint(equalTo: extensionView.topAnchor),
                view.bottomAnchor.constraint(equalTo: extensionView.bottomAnchor)
            ])
            
            stackViewBottomConstraint = view.bottomAnchor.constraint(equalTo: tableOfContentsController.stackView.bottomAnchor)
            
            containerView = extensionView
            
        } else {
            stackViewBottomConstraint = view.safeAreaLayoutGuide.bottomAnchor.constraint(equalTo: tableOfContentsController.stackView.bottomAnchor)
            
            containerView = view
        }

        // Add the stack view that contains the table of contents and the web view.
        // This stack view is owned by the tableOfContentsController to control presentation of the table of contents
        tableOfContentsController.stackView.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(tableOfContentsController.stackView)
        
        let stackViewTopConstraint = tableOfContentsController.stackView.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 0)
        
        NSLayoutConstraint.activate([
            stackViewTopConstraint,
            containerView.safeAreaLayoutGuide.leadingAnchor.constraint(equalTo: tableOfContentsController.stackView.leadingAnchor),
            containerView.safeAreaLayoutGuide.trailingAnchor.constraint(equalTo: tableOfContentsController.stackView.trailingAnchor),
            stackViewBottomConstraint
        ])

        self.tocStackViewTopConstraint = stackViewTopConstraint
        
        containerView.widthAnchor.constraint(equalTo: tableOfContentsController.inlineContainerView.widthAnchor, multiplier: 3).isActive = true

        // Prevent flash of white in dark mode
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear

        // Scroll view
        webView.scrollView.delegate = self
        webView.scrollView.keyboardDismissMode = .interactive
        webView.scrollView.refreshControl = refreshControl

        // Lead image
        setupLeadImageView()

        // Add overlay to prevent interaction while reloading
        webView.wmf_addSubviewWithConstraintsToEdges(refreshOverlay)

        view.addSubview(loadingIndicator)
        NSLayoutConstraint.activate([
            loadingIndicator.centerXAnchor.constraint(equalTo: webView.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: webView.centerYAnchor)
        ])
        if isWebViewHidden {
            loadingIndicator.startAnimating()
        }

        // Delegates
        webView.uiDelegate = self
        webView.navigationDelegate = self

        // User Agent
        webView.customUserAgent = WikipediaAppUtils.versionedUserAgent()
    }

    /// The constraints that position the lead image container within the web view's scroll view.
    private var leadImageContainerPositioningConstraints: [NSLayoutConstraint] {
        guard WMFDeveloperSettingsDataController.shared.allowGestureZoomArticleWebview,
              WMFDeveloperSettingsDataController.shared.alsoZoomLeadImageWithArticleWebview else {
            return [
                leadImageContainerView.topAnchor.constraint(equalTo: webView.scrollView.topAnchor),
                leadImageContainerView.leadingAnchor.constraint(equalTo: webView.leadingAnchor),
                leadImageContainerView.trailingAnchor.constraint(equalTo: webView.trailingAnchor)
            ]
        }

        // Pin to the content layout guide, not the web view's frame anchors — frame-anchor
        // constraints re-resolve against contentOffset during pinch-zooming, causing jitter.
        let contentGuide = webView.scrollView.contentLayoutGuide
        return [
            leadImageContainerView.topAnchor.constraint(equalTo: contentGuide.topAnchor),
            leadImageContainerView.leadingAnchor.constraint(equalTo: contentGuide.leadingAnchor),
            // Width rather than a trailing pin: the content guide's trailing edge tracks the
            // zoomed content width, which would stretch the container.
            leadImageContainerView.widthAnchor.constraint(equalTo: webView.widthAnchor)
        ]
    }

    /// Adds the lead image view to the web view's scroll view and configures the associated constraints
    func setupLeadImageView() {
        webView.scrollView.addSubview(leadImageContainerView)

        var constraints = leadImageContainerPositioningConstraints

        let imageTopConstraint = leadImageView.topAnchor.constraint(equalTo:  leadImageContainerView.topAnchor)
        imageTopConstraint.priority = UILayoutPriority(rawValue: 999)
        let imageBottomConstraint = leadImageContainerView.bottomAnchor.constraint(equalTo: leadImageView.bottomAnchor, constant: leadImageBorderHeight)

        constraints.append(contentsOf: [
            imageTopConstraint,
            imageBottomConstraint,
            leadImageHeightConstraint,
            leadImageLeadingMarginConstraint,
            leadImageTrailingMarginConstraint
        ])

        NSLayoutConstraint.activate(constraints)
    }

    func setupPageContentServiceJavaScriptInterface(with completion: @escaping () -> Void) {
        guard let siteURL = articleURL.wmf_site else {
            DDLogError("Missing site for \(articleURL)")
            showGenericError()
            return
        }

        // Need user groups to let the Page Content Service know if the page is editable for this user
        let user = authManager.permanentUser(siteURL: siteURL)
        setupPageContentServiceJavaScriptInterface(with: user?.groups ?? [])
        completion()
    }

    func setupPageContentServiceJavaScriptInterface(with userGroups: [String]) {
        let areTablesInitiallyExpanded = UserDefaults.standard.wmf_isAutomaticTableOpeningEnabled

        messagingController.setup(with: webView, languageCode: articleLanguageCode, theme: theme, layoutMargins: articleMargins, leadImageHeight: leadImageHeight, areTablesInitiallyExpanded: areTablesInitiallyExpanded, userGroups: userGroups)
    }

    func setupToolbar() {
        toolbarController = ArticleToolbarController(delegate: self)
        toolbarController?.apply(theme: theme)
        toolbarController?.setToolbarButtons(enabled: false)
        navigationController?.setToolbarHidden(false, animated: false)
    }

    var isWidgetCachedFeaturedArticle: Bool {
        let sharedCache = WMFSharedContainerCache(fileName: SharedContainerCacheCommonNames.widgetCache)

        let cache = sharedCache.loadCache() ?? WidgetCache(settings: .default, featuredContent: nil)
        guard let widgetFeaturedArticleURLString = cache.featuredContent?.featuredArticle?.contentURL.desktop.page,
              let widgetFeaturedArticleURL = URL(string: widgetFeaturedArticleURLString) else {
            return false
        }

        return widgetFeaturedArticleURL == articleURL
    }

}

extension ArticleViewController {
    func presentEmbedded(_ viewController: UIViewController) {
        let nc = WMFComponentNavigationController(rootViewController: viewController, modalPresentationStyle: .overFullScreen)
        present(nc, animated: true)
    }
}

extension ArticleViewController: ReadingThemesControlsResponding {
    func updateWebViewTextSize(textSize: Int) {
        messagingController.updateTextSizeAdjustmentPercentage(textSize)
    }

    func toggleSyntaxHighlighting(_ controller: ReadingThemesControlsViewController) {
        // no-op here, syntax highlighting shouldnt be displayed
    }
}

extension ArticleViewController: ImageScaleTransitionProviding {
    var imageScaleTransitionView: UIImageView? {
        return leadImageView
    }

    func prepareViewsForIncomingImageScaleTransition(with imageView: UIImageView?) {
        guard let imageView = imageView, let image = imageView.image else {
            return
        }

        leadImageHeightConstraint.constant = leadImageHeight
        leadImageView.image = image
        leadImageView.layer.contentsRect = imageView.layer.contentsRect

        view.layoutIfNeeded()
    }

}

// MARK: - Article Load Errors

extension ArticleViewController {
    func handleArticleLoadFailure(with error: Error, showEmptyView: Bool) {
        // A hidden web view stays blank and ignores touches. Show it with the error.
        setWebViewHidden(false, animated: false)
        if showEmptyView {
            wmf_showEmptyView(of: .articleDidNotLoad, frame: view.bounds)
        }
        showError(error)
        refreshControl.endRefreshing()
        updateRefreshOverlay(visible: false)
    }

    func articleLoadDidFail(with error: Error) {
        handleArticleLoadFailure(with: error, showEmptyView: !article.isSaved)
    }
}

extension ArticleViewController: WKNavigationDelegate {

    static func shouldAllowNavigation(type navigationType: WKNavigationType) -> Bool {
        switch navigationType {
        case .backForward, .reload, .other:
            return true
        default:
            return false
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if Self.shouldAllowNavigation(type: navigationAction.navigationType) {
            setupArticleLoadWaitGroup()
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, preferences: WKWebpagePreferences, decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        if Self.shouldAllowNavigation(type: navigationAction.navigationType) {
            setupArticleLoadWaitGroup()
            decisionHandler(.allow, preferences)
        } else {
            decisionHandler(.cancel, preferences)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        defer {
            decisionHandler(.allow)
        }
        guard let response = navigationResponse.response as? HTTPURLResponse else {
            return
        }
        currentETag = response.allHeaderFields[HTTPURLResponse.etagHeaderKey] as? String
        checkForScrollToAnchor(in: response)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        articleLoadDidFail(with: error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        articleLoadDidFail(with: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // On process did terminate, the WKWebView goes blank
        // Re-load the content in this case to show it again
        webView.reload()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if shouldPerformWebRefreshAfterScrollViewDeceleration {
            updateRefreshOverlay(visible: false)
            webView.scrollView.showsVerticalScrollIndicator = true
            shouldPerformWebRefreshAfterScrollViewDeceleration = false
        }
    }
}

extension ThemeableViewController { // Putting extension on ViewController rather than ArticleVC allows for re-use by EditPreviewVC

    var articleMargins: UIEdgeInsets {
        return UIEdgeInsets(top: 8, left: articleHorizontalMargin, bottom: 0, right: articleHorizontalMargin)
    }

    var articleHorizontalMargin: CGFloat {
        let viewForCalculation: UIView = navigationController?.view ?? view

        if let tableOfContentsVC = (self as? ArticleViewController)?.tableOfContentsController.viewController, tableOfContentsVC.isVisible {
            // full width
            return viewForCalculation.layoutMargins.left
        } else {
            // If (is EditPreviewVC) or (is TOC OffScreen) then use readableContentGuide to make text inset from screen edges.
            // Since readableContentGuide has no effect on compact width, both paths of this `if` statement result in an identical result for smaller screens.
            return viewForCalculation.readableContentGuide.layoutFrame.minX
        }
    }
}

// LogoutCoordinatorDelegate

extension ArticleViewController: LogoutCoordinatorDelegate {
    func didTapLogout(authInstrument: InstrumentImpl) {
        wmf_showKeepSavedArticlesOnDevicePanelIfNeeded(triggeredBy: .logout, theme: theme, authInstrument: authInstrument) {
            self.dataStore.authenticationManager.logout(initiatedBy: .user, authInstrument: authInstrument)
        }
    }
}

extension ArticleViewController: YearInReviewBadgeDelegate {
    func updateYIRBadgeVisibility() {
        updateProfileButton()
    }
}
