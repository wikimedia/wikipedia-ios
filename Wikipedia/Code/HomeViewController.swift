import UIKit
import WMF
import WMFComponents
import WMFData
import WMFNativeLocalizations
import WMFTestKitchen

final class WMFHomeHostingController: WMFComponentHostingController<WMFHomeView> {}

/// App-side root view controller for the Home tab. Hosts the SwiftUI `WMFHomeView` and configures the
/// standard tab navigation bar (profile + tabs buttons), matching the other root tabs.
final class HomeViewController: UIViewController, WMFNavigationBarConfiguring, Themeable {

    private var theme: Theme
    private let dataStore: MWKDataStore
    let viewModel: WMFHomeViewModel
    private let hostingController: WMFHomeHostingController

    private var yirDataController: WMFYearInReviewDataController? {
        return try? WMFYearInReviewDataController()
    }

    private let homeDataController = WMFHomeDataController.shared
    
    private weak var homeCoordinator: HomeCoordinator?

    private var isPresentingYearInReview = false

    init(dataStore: MWKDataStore, theme: Theme, viewModel: WMFHomeViewModel, homeCoordinator: HomeCoordinator) {
        self.dataStore = dataStore
        self.theme = theme
        self.viewModel = viewModel
        self.hostingController = WMFHomeHostingController(rootView: WMFHomeView(viewModel: viewModel))
        self.homeCoordinator = homeCoordinator
        super.init(nibName: nil, bundle: nil)
    }

    @MainActor required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.accessibilityIdentifier = AccessibilityIdentifiers.Home.view

        edgesForExtendedLayout = .all
        extendedLayoutIncludesOpaqueBars = true

        // `HomeCoordinator` sets the feed actions, including the saved-state lookups, before it
        // makes this view controller. Thus they are set when the embed below loads the feed.
        embedHostingController()

        viewModel.didSelectLanguage = { [weak self] language in
            self?.selectLanguage(language)
        }
        viewModel.didTapEditLanguages = { [weak self] in
            self?.presentLanguagesViewController()
        }
        // While the reworked community feed (home phase 2) is in development, the Community segment
        // hosts the legacy Explore feed. With phase 2 enabled, the new community feed renders instead.
        if !WMFDeveloperSettingsDataController.shared.enableHomePhase2 {
            viewModel.makeEmbeddedCommunityViewController = { [weak self] in
                self?.embeddedExploreViewController() ?? UIViewController()
            }
        }
        viewModel.didChangeTab = { [weak self] tab in
            self?.updateChromeAppearance(for: tab)
        }

        UISegmentedControl.appearance(whenContainedInInstancesOf: [WMFHomeHostingController.self]).backgroundColor = .clear
        reloadLanguages()
        NotificationCenter.default.addObserver(self, selector: #selector(articleDidChange(_:)), name: NSNotification.Name.WMFArticleUpdated, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(dayMayHaveChanged), name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(dayMayHaveChanged), name: UIApplication.significantTimeChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applicationDidBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(coreDataStoreSetup), name: WMFNSNotification.coreDataStoreSetup, object: nil)

        apply(theme: theme)
    }

    @objc private func dayMayHaveChanged() {
        viewModel.refreshFeedsIfDayChanged()
    }

    @objc private func applicationDidBecomeActive() {
        // Home stays alive in the tab bar when another tab is on screen. Only run when Home is visible.
        guard viewIfLoaded?.window != nil else { return }
        // The reader may have changed location access in the Settings app.
        viewModel.reloadPlacesOfInterestIfNeeded()
        presentYearInReviewAnnouncementIfNeeded()
    }
    
    @objc private func coreDataStoreSetup() {
        // The store is ready now, so the data controller and coordinator can be built.
        configureNavigationBar()

        // Same visibility check as applicationDidBecomeActive().
        guard viewIfLoaded?.window != nil else { return }
        presentYearInReviewAnnouncementIfNeeded()
    }

    // MARK: - Year in Review Announcement

    /// The Community segment embeds Explore, which runs its own modal chain. So this only runs when
    /// that embedded feed is not on screen, such as on the For You segment.
    private func presentYearInReviewAnnouncementIfNeeded() {
        guard _embeddedExploreViewController?.viewIfLoaded?.window == nil else { return }
        guard !isPresentingYearInReview, canShowModalNow, let yirCoordinator else { return }

        isPresentingYearInReview = true
        Task { [weak self] in
            guard let self else { return }
            defer { isPresentingYearInReview = false }

            // TODO: Confirm the logging ID for Home with data before release.
            if await yirCoordinator.presentFeatureAnnouncement(introSlideLoggingID: "") {
                updateProfileButton()
            }
        }
    }

    // MARK: - New For You Modules Tip

    /// The tip points at the Home tab and tells a reader who used Home before about the new For You
    /// modules. It can show only while Home is on screen, and after the pop-ups of Home.
    private func updateNewForYouModulesTip(isHomeOnScreen: Bool) {
        homeCoordinator?.updateNewForYouModulesTip(isHomeOnScreen: isHomeOnScreen) { [weak self] in
            self?.isCheckingForPopUps == false
        }
    }

    /// True while Home or the embedded Explore feed can still decide to show a pop-up. The tip waits,
    /// because Home shows no pop-up while the tip is on screen. Until the store is ready, the check
    /// for the Year in Review announcement did not start.
    private var isCheckingForPopUps: Bool {
        // The Community segment can host the Explore feed, which starts its check when it comes on screen.
        let waitsForEmbeddedExplore = viewModel.selectedTab == .community
            && viewModel.makeEmbeddedCommunityViewController != nil
            && _embeddedExploreViewController?.viewIfLoaded?.window == nil

        return WMFDataEnvironment.current.coreDataStore == nil
            || waitsForEmbeddedExplore
            || isPresentingYearInReview
            || _embeddedExploreViewController?.isPresentingModals == true
    }

    /// Home decides whether a pop-up may show now. The coordinator only loads, shows and reports back.
    private var canShowModalNow: Bool {
        guard WMFYearInReviewDataController.AnnouncementPresentationContext.home(isFromDeepLink: didOpenAppFromExternalLink).allowsAnnouncement else {
            return false
        }

        if UIDevice.current.userInterfaceIdiom == .pad, navigationController?.navigationBar.isHidden == true {
            return false
        }

        guard let navigationController,
              presentedViewController == nil,
              navigationController.presentedViewController == nil,
              isViewLoaded, view.window != nil else {
            return false
        }
        return true
    }

    /// True when this session was started by a deep link. Set by `WMFAppViewController`, which is
    /// told about the link when `SceneDelegate` routes it. Modals are suppressed in that case so we
    /// do not interrupt whatever the link was pointing at. The embedded Explore feed runs its own
    /// modal chain, so it gets the same value.
    var didOpenAppFromExternalLink = false {
        didSet {
            _embeddedExploreViewController?.didOpenAppFromExternalLink = didOpenAppFromExternalLink
        }
    }

    @objc private func articleDidChange(_ note: Notification) {
        guard let article = note.object as? WMFArticle,
              article.hasChangedValuesForCurrentEventThatAffectSavedState,
              let changedKey = article.inMemoryKey else { return }

        // Only refresh the card for the article that actually changed. Matching on the in-memory
        // key is how the rest of the app identifies an article, and it handles language variants.
        viewModel.refreshSavedStates { card in
            HomeCoordinator.articleURL(for: card)?.wmf_inMemoryKey == changedKey
        }
        viewModel.refreshCommunitySavedStates { title, project in
            HomeCoordinator.articleURL(title: title, project: project)?.wmf_inMemoryKey == changedKey
        }
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        viewModel.isOnScreen = true
        // The SwiftUI task of the Home view might not run again when the reader comes back.
        viewModel.loadCurrentTabFeedIfNeeded()
        homeCoordinator?.startFunnelIfNeeded()
        configureNavigationBar()
        updateChromeAppearance(for: viewModel.selectedTab)
        reloadLanguages()

        // The notification does not always arrive for changes made by a background sync, so also
        // reconcile whenever the feed comes back on screen.
        viewModel.refreshSavedStates()
        // The reader may have picked a location in Places, or allowed or denied location access.
        viewModel.forYouFeedWillAppear()
        // The reader can leave the game before the first answer, which posts no change.
        viewModel.refreshGameState()

        apply(theme: theme)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        updateChromeAppearance(for: viewModel.selectedTab)
        apply(theme: theme)
        presentYearInReviewAnnouncementIfNeeded()
        updateNewForYouModulesTip(isHomeOnScreen: true)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        viewModel.isOnScreen = false
        homeCoordinator?.stopFunnelIfNeeded()
        updateNewForYouModulesTip(isHomeOnScreen: false)

        updateChromeAppearance(for: .community)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        viewModel.forYouFeedDidDisappear()
    }

    // MARK: - Chrome Appearance

    private func updateChromeAppearance(for tab: WMFHomeViewModel.Tab) {
        updateNavigationBarAppearance(for: tab)
        updateNavigationBarItemsAppearance(for: tab)
        updateTabBarAppearance(for: tab)
    }

    private func updateNavigationBarItemsAppearance(for tab: WMFHomeViewModel.Tab) {
        guard #unavailable(iOS 26.0) else { return }

        let isForYou = tab == .forYou
        navigationController?.navigationBar.tintColor = isForYou ? WMFTheme.black.navigationBarTintColor : WMFAppEnvironment.current.theme.navigationBarTintColor
        navigationItem.leftBarButtonItem?.tintColor = isForYou ? Theme.black.colors.logoTintColor : theme.colors.logoTintColor
        updateProfileButton()
    }

    private func updateNavigationBarAppearance(for tab: WMFHomeViewModel.Tab) {
        guard let navController = navigationController as? WMFComponentNavigationController else { return }
        if tab == .forYou, #unavailable(iOS 26.0) {
            navController.setTransparentAppearance(false)
            let appearance = UINavigationBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = Theme.black.colors.chromeBackground
            appearance.shadowColor = .clear
            navController.navigationBar.standardAppearance = appearance
            navController.navigationBar.scrollEdgeAppearance = appearance
            navController.navigationBar.compactAppearance = appearance
            if #available(iOS 18.0, *) {
                navController.navigationBar.compactScrollEdgeAppearance = appearance
            }
        } else {
            navController.setTransparentAppearance(tab == .forYou)
        }
    }

    private func updateTabBarAppearance(for tab: WMFHomeViewModel.Tab) {
        guard #unavailable(iOS 26.0), let appViewController = tabBarController as? WMFAppViewController else { return }
        appViewController.applyTabBarTheme(tab == .forYou ? .black : theme)
    }

    // MARK: - Languages

    private func reloadLanguages() {
        let preferredLanguages = dataStore.languageLinkController.preferredLanguages
        let languages = preferredLanguages.map { WMFLanguage(languageCode: $0.languageCode, languageVariantCode: $0.languageVariantCode) }
        viewModel.languageNames = Dictionary(zip(languages.map(\.id), preferredLanguages.map(\.name)), uniquingKeysWith: { first, _ in first })
        viewModel.languageCodes = Dictionary(zip(languages.map(\.id), preferredLanguages.map { $0.siteURL.wmf_legacyLanguageVariantCode ?? $0.languageCode }), uniquingKeysWith: { first, _ in first })
        viewModel.languages = languages

        if let persisted = homeDataController.selectedLanguage(), preferredLanguages.contains(where: { $0.languageCode == persisted.languageCode && $0.languageVariantCode == persisted.languageVariantCode }) {
            viewModel.selectedLanguage = persisted
        } else if let appLanguage = dataStore.languageLinkController.appLanguage {
            viewModel.selectedLanguage = WMFLanguage(languageCode: appLanguage.languageCode, languageVariantCode: appLanguage.languageVariantCode)
        } else if let first = preferredLanguages.first {
            viewModel.selectedLanguage = WMFLanguage(languageCode: first.languageCode, languageVariantCode: first.languageVariantCode)
        }
    }

    private func selectLanguage(_ language: WMFLanguage) {
        homeDataController.setSelectedLanguage(language)
        viewModel.selectedLanguage = language
    }

    private func presentLanguagesViewController() {
        let languagesVC = WMFPreferredLanguagesViewController.preferredLanguagesViewController()
        languagesVC.showExploreFeedCustomizationSettings = true
        languagesVC.delegate = self
        (languagesVC as Themeable?)?.apply(theme: theme)
        let navVC = WMFComponentNavigationController(rootViewController: languagesVC, modalPresentationStyle: .overFullScreen)
        present(navVC, animated: true)
    }

    // MARK: - Embedded Explore Feed

    // Temporary: while the native community feed is under development, the Community segment hosts
    // the legacy Explore feed. Remove once the community feed rework ships.
    private var _embeddedExploreViewController: ExploreViewController?
    private func embeddedExploreViewController() -> ExploreViewController {
        if let _embeddedExploreViewController {
            return _embeddedExploreViewController
        }
        let vc = ExploreViewController()
        vc.dataStore = dataStore
        vc.isEmbeddedInHomeTab = true
        vc.didOpenAppFromExternalLink = didOpenAppFromExternalLink
        vc.additionalSafeAreaInsets = UIEdgeInsets(top: 16, left: 0, bottom: 0, right: 0)
        vc.notificationsCenterPresentationDelegate = tabBarController as? NotificationsCenterPresentationDelegate
        vc.onEmbeddedEmptyStateChange = { [weak self] isEmpty in
            self?.viewModel.isEmbeddedCommunityFeedEmpty = isEmpty
        }
        vc.apply(theme: theme)
        _embeddedExploreViewController = vc
        return vc
    }

    private func embedHostingController() {
        addChild(hostingController)
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        hostingController.view.backgroundColor = .clear
        view.addSubview(hostingController.view)
        NSLayoutConstraint.activate([
            hostingController.view.topAnchor.constraint(equalTo: view.topAnchor),
            hostingController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        hostingController.didMove(toParent: self)
    }

    // MARK: - Coordinators

    private var _yirCoordinator: YearInReviewCoordinator?
    private var yirCoordinator: YearInReviewCoordinator? {
        guard let navigationController, let yirDataController else { return nil }
        if let _yirCoordinator { return _yirCoordinator }
        let coordinator = YearInReviewCoordinator(navigationController: navigationController, theme: theme, dataStore: dataStore, dataController: yirDataController)
        coordinator.badgeDelegate = self
        _yirCoordinator = coordinator
        return coordinator
    }

    private lazy var tabsCoordinator: TabsOverviewCoordinator? = { [weak self] in
        guard let self, let nav = self.navigationController else { return nil }
        return TabsOverviewCoordinator(navigationController: nav, theme: self.theme, dataStore: self.dataStore)
    }()

    private var _profileCoordinator: ProfileCoordinator?
    private var profileCoordinator: ProfileCoordinator? {
        guard let navigationController, let yirCoordinator else { return nil }
        if let _profileCoordinator { return _profileCoordinator }
        let coordinator = ProfileCoordinator(navigationController: navigationController, theme: theme, dataStore: dataStore, donateSouce: .exploreProfile, logoutDelegate: self, sourcePage: .explore, yirCoordinator: yirCoordinator)
        coordinator.badgeDelegate = self
        _profileCoordinator = coordinator
        return coordinator
    }

    // MARK: - Navigation Bar

    private func configureNavigationBar() {
        let titleConfig = WMFNavigationBarTitleConfig(title: CommonStrings.homeTabTitle, customView: nil, alignment: .hidden)

        let profileButtonConfig = self.profileButtonConfig(target: self, action: #selector(userDidTapProfile), dataStore: dataStore, yirDataController: yirDataController)
        let tabsButtonConfig = self.tabsButtonConfig(target: self, action: #selector(userDidTapTabs), dataStore: dataStore)

        configureNavigationBar(titleConfig: titleConfig, closeButtonConfig: nil, profileButtonConfig: profileButtonConfig, tabsButtonConfig: tabsButtonConfig, searchBarConfig: nil, hideNavigationBarOnScroll: false)

        if #available(iOS 26.0, *) {
            let transparentAppearance = UINavigationBarAppearance()
            transparentAppearance.configureWithTransparentBackground()
            navigationItem.standardAppearance = transparentAppearance
            navigationItem.scrollEdgeAppearance = transparentAppearance
            navigationItem.compactAppearance = transparentAppearance
        }

        let logoBarButtonItem = UIBarButtonItem(image: UIImage(named: "W"), style: .plain, target: self, action: #selector(userDidTapLogo))
        logoBarButtonItem.accessibilityLabel = CommonStrings.homeScrollToTopAccessibilityLabel
        navigationItem.leftBarButtonItem = logoBarButtonItem
        if #unavailable(iOS 26.0) {
            logoBarButtonItem.tintColor = theme.colors.logoTintColor
        }
    }

    @objc func userDidTapLogo() {
        scrollSelectedFeedToTop()
    }

    func scrollSelectedFeedToTop() {
        if viewModel.selectedTab == .community, let embeddedExploreViewController = _embeddedExploreViewController {
            embeddedExploreViewController.scrollToTop()
            return
        }

        viewModel.scrollSelectedFeedToTop()
    }

    @objc func userDidTapTabs() {
        tabsCoordinator?.start()
        ArticleTabsFunnel.shared.logIconClick(interface: .feed, project: nil)
    }

    @objc func userDidTapProfile() {
        guard let languageCode = dataStore.languageLinkController.appLanguage?.languageCode,
              DonateCoordinator.metricsID(for: .exploreProfile, languageCode: languageCode) != nil else {
            return
        }
        profileCoordinator?.start()
    }

    func updateProfileButton() {
        let config = self.profileButtonConfig(target: self, action: #selector(userDidTapProfile), dataStore: dataStore, yirDataController: yirDataController)
        updateNavigationBarProfileButton(needsBadge: config.needsBadge, needsBadgeLabel: CommonStrings.profileButtonBadgeTitle, noBadgeLabel: CommonStrings.profileButtonTitle, theme: navigationBarItemsTheme)
    }

    /// The theme for the buttons of the navigation bar. For You is always dark, and before iOS 26 the
    /// buttons do not get that from the theme of the app.
    private var navigationBarItemsTheme: WMFTheme {
        guard #unavailable(iOS 26.0), viewModel.selectedTab == .forYou else {
            return WMFAppEnvironment.current.theme
        }
        return WMFTheme.black
    }

    // MARK: - Themeable

    func apply(theme: Theme) {
        self.theme = theme
        guard viewIfLoaded != nil else { return }
        updateProfileButton()
        profileCoordinator?.theme = theme
        _embeddedExploreViewController?.apply(theme: theme)
        if #unavailable(iOS 26.0) {
            navigationItem.leftBarButtonItem?.tintColor = theme.colors.logoTintColor
        }

        updateChromeAppearance(for: viewModel.selectedTab)
    }
}

extension HomeViewController: LogoutCoordinatorDelegate {
    func didTapLogout(authInstrument: InstrumentImpl) {
        wmf_showKeepSavedArticlesOnDevicePanelIfNeeded(triggeredBy: .logout, theme: theme, authInstrument: authInstrument) {
            self.dataStore.authenticationManager.logout(initiatedBy: .user, authInstrument: authInstrument)
        }
    }
}

extension HomeViewController: YearInReviewBadgeDelegate {
    func updateYIRBadgeVisibility() {
        updateProfileButton()
    }
}

extension HomeViewController: WMFPreferredLanguagesViewControllerDelegate {
    func languagesController(_ controller: WMFPreferredLanguagesViewController, didUpdatePreferredLanguages languages: [MWKLanguageLink]) {
        reloadLanguages()
    }
}
