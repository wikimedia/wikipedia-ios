import WMFData
import CocoaLumberjackSwift
import WMFComponents
import WMF
import Combine
import WMFNativeLocalizations

public final class WMFSettingsHostingController: WMFComponentHostingController<WMFSettingsView> {}

/// A view controller that manages the settings tab in the app, when the Explore Feed is disabled.
@objc final class SettingsTabViewController: WMFCanvasViewController, WMFNavigationBarConfiguring, Themeable {

    // MARK: - Properties

    private var theme: Theme
    private let dataStore: MWKDataStore?
    private let hostingController: WMFSettingsHostingController
    private let viewModel: WMFSettingsViewModel
    private weak var coordinatorDelegate: SettingsCoordinatorDelegate?
    private var settingsCoordinator: SettingsCoordinator?
    private let dataController: WMFSettingsDataController?

    private var yirDataController: WMFYearInReviewDataController? {
        return try? WMFYearInReviewDataController()
    }

    // MARK: - Coordinators

    private lazy var tabsCoordinator: TabsOverviewCoordinator? = { [weak self] in
        guard let self, let nav = self.navigationController, let dataStore else { return nil }
        return TabsOverviewCoordinator(
            navigationController: nav,
            theme: self.theme,
            dataStore: dataStore
        )
    }()

    private var _yirCoordinator: YearInReviewCoordinator?
    private var yirCoordinator: YearInReviewCoordinator? {
        guard let navigationController,
              let yirDataController,
              let dataStore else {
            return nil
        }

        guard let existingYirCoordinator = _yirCoordinator else {
            _yirCoordinator = YearInReviewCoordinator(
                navigationController: navigationController,
                theme: theme,
                dataStore: dataStore,
                dataController: yirDataController
            )
            return _yirCoordinator
        }

        return existingYirCoordinator
    }

    private var _profileCoordinator: ProfileCoordinator?
    private var profileCoordinator: ProfileCoordinator? {
        guard let navigationController,
              let yirCoordinator = self.yirCoordinator,
              let dataStore else {
            return nil
        }

        guard let existingProfileCoordinator = _profileCoordinator else {
            _profileCoordinator = ProfileCoordinator(
                navigationController: navigationController,
                theme: theme,
                dataStore: dataStore,
                donateSouce: .settingsProfile,
                logoutDelegate: nil,
                sourcePage: .exploreOptOut,
                yirCoordinator: yirCoordinator
            )
            return _profileCoordinator
        }

        return existingProfileCoordinator
    }

    // MARK: - Initialization

    public init(viewModel: WMFSettingsViewModel, coordinatorDelegate: SettingsCoordinatorDelegate? = nil, dataStore: MWKDataStore?, theme: Theme, dataController: WMFSettingsDataController? = nil) {
        self.viewModel = viewModel
        self.coordinatorDelegate = coordinatorDelegate
        self.dataStore = dataStore
        self.theme = theme
        self.dataController = dataController

        let view = WMFSettingsView(viewModel: viewModel)
        self.hostingController = WMFSettingsHostingController(rootView: view)

        super.init()
    }

    @MainActor required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Lifecycle

    public override func viewDidLoad() {
        super.viewDidLoad()

        // If no coordinator was provided (tab bar context), create one now that we have a navigation controller
        if coordinatorDelegate == nil,
           let navigationController = self.navigationController,
           let dataStore = self.dataStore,
           let dataController = self.dataController {
            let settingsCoordinator = SettingsCoordinator(
                navigationController: navigationController,
                theme: theme,
                dataStore: dataStore,
                dataController: dataController
            )
            self.settingsCoordinator = settingsCoordinator
            self.coordinatorDelegate = settingsCoordinator
            self.viewModel.coordinatorDelegate = settingsCoordinator

            // Build sections now that we have a coordinator
            Task { @MainActor in
                await self.viewModel.refreshSections()
            }
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(userAuthenticationStateDidChange),
            name: WMFAuthenticationManager.didLogInNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(userAuthenticationStateDidChange),
            name: WMFAuthenticationManager.didLogOutNotification,
            object: nil
        )

        // The Year in Review row depends on the remote config, which can arrive after the rows are built.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(yearInReviewEntryPointNeedsUpdate),
            name: WMFNSNotification.yearInReviewEntryPointNeedsUpdate,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(pushNotificationBannerDidDisplayInForeground(_:)),
            name: .pushNotificationBannerDidDisplayInForeground,
            object: nil
        )

        addComponent(hostingController, pinToEdges: true, respectSafeArea: true)

        configureNavigationBar()
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateProfileButton()

        // Matches WMFSettingsViewController — without this the rows that display a current value
        // (language, feed, app theme, editing preferences) stay stale after returning from a sub screen.
        if let values = coordinatorDelegate?.fetchDynamicValues() {
            viewModel.updateDynamicValues(
                primaryLanguage: values.primaryLanguage,
                readingPreferenceTheme: values.readingPreferenceTheme
            )
        }
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        // Set user activity for Handoff/Spotlight
        NSUserActivity.wmf_makeActive(NSUserActivity.wmf_settingsView())

        // Trigger notification load
        dataStore?.remoteNotificationsController.triggerLoadNotifications(force: false)

        if let yirDataController,
           yirDataController.shouldShowYearInReviewSettingsItem(countryCode: Locale.current.region?.identifier) {
            DonateFunnel.shared.logYearInReviewSettingsDidAppear()
        }
    }

    // MARK: - Navigation Bar Configuration

    private func configureNavigationBar() {
        var titleConfig: WMFNavigationBarTitleConfig = WMFNavigationBarTitleConfig(
            title: CommonStrings.settingsTitle,
            customView: nil,
            alignment: .leadingLarge
        )

        extendedLayoutIncludesOpaqueBars = false

        if #available(iOS 18, *) {
            if UIDevice.current.userInterfaceIdiom == .pad && traitCollection.horizontalSizeClass == .regular {
                titleConfig = WMFNavigationBarTitleConfig(
                    title: CommonStrings.settingsTitle,
                    customView: nil,
                    alignment: .leadingLarge
                )
                extendedLayoutIncludesOpaqueBars = true
            }
        }

        let profileButtonConfig: WMFNavigationBarProfileButtonConfig?
        let tabsButtonConfig: WMFNavigationBarTabsButtonConfig?

        if let dataStore {
            profileButtonConfig = self.profileButtonConfig(
                target: self,
                action: #selector(userDidTapProfile),
                dataStore: dataStore,
                yirDataController: yirDataController
            )
            tabsButtonConfig = self.tabsButtonConfig(
                target: self,
                action: #selector(userDidTapTabs),
                dataStore: dataStore,
                leadingBarButtonItem: nil
            )
        } else {
            profileButtonConfig = nil
            tabsButtonConfig = nil
        }

        configureNavigationBar(
            titleConfig: titleConfig,
            closeButtonConfig: nil,
            profileButtonConfig: profileButtonConfig,
            tabsButtonConfig: tabsButtonConfig,
            searchBarConfig: nil,
            hideNavigationBarOnScroll: true
        )
    }

    // MARK: - Actions

    @objc private func userDidTapTabs() {
        tabsCoordinator?.start()
        ArticleTabsFunnel.shared.logIconClick(interface: .mainPage, project: nil)
    }

    @objc private func userDidTapProfile() {
        guard let dataStore else {
            return
        }

        guard let languageCode = dataStore.languageLinkController.appLanguage?.languageCode,
              DonateCoordinator.metricsID(for: .settingsProfile, languageCode: languageCode) != nil else {
            return
        }

        profileCoordinator?.start()

        if let metricsID = DonateCoordinator.metricsID(for: .settingsProfile, languageCode: languageCode) {
            DonateFunnel.shared.logExploreOptOutProfileClick(metricsID: metricsID)
        }
    }

    @objc private func yearInReviewEntryPointNeedsUpdate() {
        Task { @MainActor [weak self] in
            await self?.viewModel.refreshSections()
        }
    }

    @objc private func userAuthenticationStateDidChange() {
        Task { @MainActor [weak self] in
            guard let self = self else { return }

            let username = self.dataStore?.authenticationManager.authStatePermanentUsername
            let tempUsername = self.dataStore?.authenticationManager.authStateTemporaryUsername
            let isTempAccount = WMFTempAccountDataController.shared.primaryWikiHasTempAccountsEnabled &&
                                self.dataStore?.authenticationManager.authStateIsTemporary == true

            await self.viewModel.updateAuthenticationState(
                username: username,
                tempUsername: tempUsername,
                isTempAccount: isTempAccount
            )

            updateProfileButton()
        }
    }

    @objc func updateProfileButton() {
        guard let dataStore else {
            return
        }

        let config = self.profileButtonConfig(
            target: self,
            action: #selector(userDidTapProfile),
            dataStore: dataStore,
            yirDataController: yirDataController
        )

        updateNavigationBarProfileButton(
            needsBadge: config.needsBadge,
            needsBadgeLabel: CommonStrings.profileButtonBadgeTitle,
            noBadgeLabel: CommonStrings.profileButtonTitle
        )
    }

    @objc private func pushNotificationBannerDidDisplayInForeground(_ notification: Notification) {
        // Reload notifications when a banner is displayed in the foreground
        dataStore?.remoteNotificationsController.triggerLoadNotifications(force: true)
    }

    // MARK: - Themeable

    func apply(theme: Theme) {
        self.theme = theme
        hostingController.view.setNeedsLayout()
    }
}
