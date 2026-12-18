import Foundation

public protocol WMFDeveloperSettingsDataControlling: AnyObject {
    func loadFeatureConfig() -> WMFFeatureConfigResponse?
    var forceMaxArticleTabsTo5: Bool { get }
    var forceYiREntryPoint2026: Bool { get }
    var forceYiRDataState: WMFYearInReviewDataController.YiRDataState? { get }
    var forceYiRSlidesExperience: WMFYearInReviewDataController.YiRForcedSlidesExperience? { get }
    var forceYiR2026Announcement: Bool { get }
}

// @unchecked Sendable: must stay an NSObject subclass for Obj-C callers, so it
// cannot be an actor. All mutable state lives in WMFLockIsolated boxes below;
// everything else is immutable or delegates to the (Sendable) environment stores.
@objc public final class WMFDeveloperSettingsDataController: NSObject, WMFDeveloperSettingsDataControlling, @unchecked Sendable {

    @objc public static let shared = WMFDeveloperSettingsDataController()

    private let service: WMFService?
    private let _sharedCacheStore: WMFLockIsolated<WMFKeyValueStore?>
    /// Falls back to the environment's store because `shared` can be created during launch before
    /// the app assigns `WMFDataEnvironment.current.sharedCacheStore`.
    private var sharedCacheStore: WMFKeyValueStore? {
        _sharedCacheStore.value ?? WMFDataEnvironment.current.sharedCacheStore
    }
    private let injectedUserDefaultsStore: WMFKeyValueStore?
    private let _featureConfig = WMFLockIsolated<WMFFeatureConfigResponse?>(nil)
    private var featureConfig: WMFFeatureConfigResponse? {
        get { _featureConfig.value }
        set { _featureConfig.value = newValue }
    }
    
    static let cacheDirectoryName = WMFSharedCacheDirectoryNames.developerSettings.rawValue
    static let cacheFeatureConfigFileName = "AppsFeatureConfig"

    /// A nil user defaults store reads the environment's store at call time.
    public init(
        service: WMFService? = WMFDataEnvironment.current.basicService,
        sharedCacheStore: WMFKeyValueStore? = WMFDataEnvironment.current.sharedCacheStore,
        userDefaultsStore: WMFKeyValueStore? = nil
    ) {
        self.service = service
        self._sharedCacheStore = WMFLockIsolated(sharedCacheStore)
        self.injectedUserDefaultsStore = userDefaultsStore
        super.init()
    }

    // MARK: - Local Settings

    private var userDefaultsStore: WMFKeyValueStore? { injectedUserDefaultsStore ?? WMFDataEnvironment.current.userDefaultsStore }

    /// Shared read and write for the plain on/off settings below. Each one lives in user defaults
    /// and is off when nothing has been stored yet.
    private func loadFlag(_ key: WMFUserDefaultsKey) -> Bool {
        (try? userDefaultsStore?.load(key: key.rawValue)) ?? false
    }

    private func saveFlag(_ key: WMFUserDefaultsKey, _ value: Bool) {
        try? userDefaultsStore?.save(key: key.rawValue, value: value)
    }

    public var developerSettingsEnableDeveloperMode: Bool {
        get { loadFlag(.developerSettingsEnableDeveloperMode) }
        set {
            let oldValue = developerSettingsEnableDeveloperMode
            saveFlag(.developerSettingsEnableDeveloperMode, newValue)
            // The Year in Review force settings work only in developer mode, so the entry point and
            // the badge can change now.
            if oldValue != newValue {
                NotificationCenter.default.post(name: WMFNSNotification.yearInReviewActivityTabBadgeNeedsUpdate, object: nil)
                NotificationCenter.default.post(name: WMFNSNotification.yearInReviewEntryPointNeedsUpdate, object: nil)
            }
        }
    }

    public var doNotPostImageRecommendationsEdit: Bool {
        get { loadFlag(.developerSettingsDoNotPostImageRecommendationsEdit) }
        set { saveFlag(.developerSettingsDoNotPostImageRecommendationsEdit, newValue) }
    }

    @objc public var sendAnalyticsToWMFLabs: Bool {
        get { loadFlag(.developerSettingsSendAnalyticsToWMFLabs) }
        set { saveFlag(.developerSettingsSendAnalyticsToWMFLabs, newValue) }
    }

    public var bypassDonation: Bool {
        get { loadFlag(.bypassDonation) }
        set { saveFlag(.bypassDonation, newValue) }
    }

    public var forceEmailAuth: Bool {
        get { loadFlag(.forceEmailAuth) }
        set { saveFlag(.forceEmailAuth, newValue) }
    }

    public var forceMaxArticleTabsTo5: Bool {
        get { loadFlag(.developerSettingsForceMaxArticleTabsTo5) }
        set { saveFlag(.developerSettingsForceMaxArticleTabsTo5, newValue) }
    }

    public var forceHCaptchaChallenge: Bool {
        get { loadFlag(.forceHCaptchaChallenge) }
        set { saveFlag(.forceHCaptchaChallenge, newValue) }
    }

    public var allowGestureZoomArticleWebview: Bool {
        get { loadFlag(.allowGestureZoomArticleWebview) }
        set { saveFlag(.allowGestureZoomArticleWebview, newValue) }
    }

    /// Debugging convenience: shows the Analytics Inspector pill over the app with the events the
    /// event pipeline receives.
    public var showAnalyticsInspector: Bool {
        get { loadFlag(.developerSettingsShowAnalyticsInspector) }
        set {
            let oldValue = showAnalyticsInspector
            saveFlag(.developerSettingsShowAnalyticsInspector, newValue)
            if oldValue != newValue {
                NotificationCenter.default.post(name: WMFNSNotification.analyticsInspectorVisibilityDidChange, object: nil)
            }
        }
    }

    // MARK: - Year in Review

    /// The Year in Review force settings below work only while developer mode is on. When a tester
    /// turns developer mode off, the app acts as it does for everyone else. The saved values stay,
    /// so they work again when developer mode is turned back on.
    private func loadYiRFlag(_ key: WMFUserDefaultsKey) -> Bool {
        developerSettingsEnableDeveloperMode && loadFlag(key)
    }

    /// Debugging convenience: while on, 2026 Year in Review shows before its launch date. The 2026
    /// config counts as active before its `activeStartDate`, but not after its `activeEndDate`. The
    /// opt-out setting and the suppressed-country list still apply.
    ///
    /// While on, the 2026 config comes from the remote config, then from `WMFYearInReviewLocalConfig`.
    public var forceYiREntryPoint2026: Bool {
        get { loadYiRFlag(.developerSettingsForceYiREntryPoint2026) }
        set {
            let oldValue = forceYiREntryPoint2026
            saveFlag(.developerSettingsForceYiREntryPoint2026, newValue)
            if oldValue != newValue {
                NotificationCenter.default.post(name: WMFNSNotification.yearInReviewActivityTabBadgeNeedsUpdate, object: nil)
                NotificationCenter.default.post(name: WMFNSNotification.yearInReviewEntryPointNeedsUpdate, object: nil)
            }
        }
    }

    /// Debugging convenience: which Year in Review entry point and announcement to force,
    /// regardless of the reading history. Nil means no override. Has an effect only when
    /// `forceYiREntryPoint2026` is also true.
    public var forceYiRDataState: WMFYearInReviewDataController.YiRDataState? {
        get { developerSettingsEnableDeveloperMode ? loadRawValue(.developerSettingsForceYiRDataState) : nil }
        set {
            saveRawValue(.developerSettingsForceYiRDataState, newValue)
            NotificationCenter.default.post(name: WMFNSNotification.yearInReviewEntryPointNeedsUpdate, object: nil)
        }
    }

    /// Debugging convenience: which Year in Review slides to force, regardless of the log in state
    /// and the personalized data. Nil means no override. Has an effect only when
    /// `forceYiREntryPoint2026` is also true.
    public var forceYiRSlidesExperience: WMFYearInReviewDataController.YiRForcedSlidesExperience? {
        get { developerSettingsEnableDeveloperMode ? loadRawValue(.developerSettingsForceYiRSlidesExperience) : nil }
        set { saveRawValue(.developerSettingsForceYiRSlidesExperience, newValue) }
    }

    private func loadRawValue<Value: RawRepresentable>(_ key: WMFUserDefaultsKey) -> Value? where Value.RawValue == String {
        guard let rawValue: String = try? userDefaultsStore?.load(key: key.rawValue) else {
            return nil
        }
        return Value(rawValue: rawValue)
    }

    private func saveRawValue<Value: RawRepresentable>(_ key: WMFUserDefaultsKey, _ value: Value?) where Value.RawValue == String {
        if let value {
            try? userDefaultsStore?.save(key: key.rawValue, value: value.rawValue)
        } else {
            try? userDefaultsStore?.remove(key: key.rawValue)
        }
    }

    /// Debugging convenience: while on, the 2026 Year in Review announcement ignores every gate —
    /// the remote config, its active window, the opt-out toggle, suppressed countries and the
    /// once-per-user state — so it presents before a 2026 config exists remotely and can be
    /// retriggered without reinstalling. Named `force` for the same reason as
    /// `forceYiREntryPoint2026`:
    /// nothing below it is respected.
    public var forceYiR2026Announcement: Bool {
        get { loadYiRFlag(.developerSettingsForceYiR2026Announcement) }
        set { saveFlag(.developerSettingsForceYiR2026Announcement, newValue) }
    }

    // MARK: - Home

    /// Gates home feed work that ships after the initial Home tab experiment: the reworked community
    /// feed (replacing the embedded legacy Explore feed) and its settings.
    @objc public var enableHomePhase2: Bool {
        get { loadFlag(.developerSettingsEnableHomePhase2) }
        set {
            let oldValue = enableHomePhase2
            saveFlag(.developerSettingsEnableHomePhase2, newValue)
            if oldValue != newValue {
                NotificationCenter.default.post(name: WMFNSNotification.enableHomePhase2DidChange, object: nil)
            }
        }
    }

    /// True while the legacy Explore feed backs the Home tab's Community segment (phase 2 off).
    /// In this mode the feed is presented as the "Community feed" throughout the UI.
    public var isCommunityFeedMode: Bool {
        !enableHomePhase2
    }

    // MARK: - Fundraising

    /// Debugging convenience: when true, the fundraising campaign banner ignores country,
    /// date window, prompt state (maybe later / hidden), opt-out, and donation history gates,
    /// so it presents on every article view as long as any campaign config exists remotely.
    public var forceFundraisingCampaignBanner: Bool {
        get { loadFlag(.developerSettingsForceFundraisingCampaignBanner) }
        set { saveFlag(.developerSettingsForceFundraisingCampaignBanner, newValue) }
    }

    /// Debugging convenience: fetches the donate and fundraising campaign configs from Test Wiki
    /// instead of Donate wiki, so unpublished campaigns can be tested without the Alpha scheme.
    public var useTestWikiDonateConfigs: Bool {
        get { loadFlag(.developerSettingsUseTestWikiDonateConfigs) }
        set {
            let oldValue = useTestWikiDonateConfigs
            saveFlag(.developerSettingsUseTestWikiDonateConfigs, newValue)
            if oldValue != newValue {
                refetchDonateConfigs()
            }
        }
    }

    /// Debugging convenience: skips the getPaymentMethods API call and uses a hardcoded
    /// Apple Pay response, so the native donate form works when the payments API rate limits the device.
    public var useHardcodedPaymentMethods: Bool {
        get { loadFlag(.developerSettingsUseHardcodedPaymentMethods) }
        set {
            let oldValue = useHardcodedPaymentMethods
            saveFlag(.developerSettingsUseHardcodedPaymentMethods, newValue)
            if oldValue != newValue {
                refetchDonateConfigs()
            }
        }
    }

    public var hardcodedPaymentMethodsOverride: WMFPaymentMethods? {
        guard useHardcodedPaymentMethods,
              let fileURL = Bundle.module.url(forResource: "donate-hardcoded-payment-methods", withExtension: "json"),
              let data = try? Data(contentsOf: fileURL) else {
            return nil
        }

        return try? JSONDecoder().decode(WMFPaymentMethods.self, from: data)
    }

    private func refetchDonateConfigs() {
        WMFDonateDataController.shared.clearConfigCache()
        WMFFundraisingCampaignDataController.shared.clearConfigCache()
        guard let countryCode = Locale.current.region?.identifier else {
            return
        }
        WMFFundraisingCampaignDataController.shared.fetchConfig(countryCode: countryCode, currentDate: Date())
    }

    public var donateConfigsServiceEnvironment: WMFServiceEnvironment {
        useTestWikiDonateConfigs ? .staging : WMFDataEnvironment.current.serviceEnvironment
    }

    /// Resets everything that can suppress the fundraising campaign banner: the "maybe later" /
    /// permanently hidden prompt state, the local donation history, the saved donation reminder, the persisted donation
    /// reminder experiment bucket, and the wrap-up card seen state.
    public func clearFundraisingCampaignPersistence() {
        WMFFundraisingCampaignDataController.shared.clearPromptState()
        WMFDonateDataController.shared.deleteLocalDonationHistory()
        WMFDonationReminderDataController.shared.clearReminder()
        WMFDonationReminderDataController.shared.clearExperimentAssignment()
        WMFDonationReminderDataController.shared.clearWrapUpCardSeen()
    }

    /// Debugging convenience: overrides the persisted donation reminder experiment bucket at read
    /// time without re-rolling it. Nil means no override.
    public var forceDonationReminderExperimentAssignment: WMFDonationReminderDataController.ExperimentAssignment? {
        get {
            guard let rawValue: String = try? userDefaultsStore?.load(key: WMFUserDefaultsKey.developerSettingsForceDonationReminderExperimentAssignment.rawValue) else {
                return nil
            }
            return WMFDonationReminderDataController.ExperimentAssignment(rawValue: rawValue)
        }
        set {
            if let newValue {
                try? userDefaultsStore?.save(key: WMFUserDefaultsKey.developerSettingsForceDonationReminderExperimentAssignment.rawValue, value: newValue.rawValue)
            } else {
                try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.developerSettingsForceDonationReminderExperimentAssignment.rawValue)
            }
        }
    }

    /// Debugging convenience: skips the follow-up reminder's once-per-day limit so we can see
    /// repeat impressions without changing the device date.
    public var bypassDonationReminderDailyLimit: Bool {
        get { loadFlag(.developerSettingsBypassDonationReminderDailyLimit) }
        set { saveFlag(.developerSettingsBypassDonationReminderDailyLimit, newValue) }
    }

    /// Debugging convenience: overrides the date that the fundraising features treat as today, so we
    /// can test the campaign and reminder date windows.
    public var fundraisingOverriddenCurrentDate: Date? {
        get { try? userDefaultsStore?.load(key: WMFUserDefaultsKey.developerSettingsFundraisingOverriddenCurrentDate.rawValue) }
        set {
            if let newValue {
                try? userDefaultsStore?.save(key: WMFUserDefaultsKey.developerSettingsFundraisingOverriddenCurrentDate.rawValue, value: newValue)
            } else {
                try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.developerSettingsFundraisingOverriddenCurrentDate.rawValue)
            }
        }
    }

    public var fundraisingCurrentDate: Date {
        fundraisingOverriddenCurrentDate ?? Date()
    }

    // MARK: - Semantic Search

    public var enableSemanticSearch: Bool {
        get { loadFlag(.developerSettingsEnableSemanticSearch) }
        set { saveFlag(.developerSettingsEnableSemanticSearch, newValue) }
    }

    /// Debugging convenience: overrides the persisted semantic search experiment bucket at read
    /// time without re-rolling it. The target language gate still applies. Nil means no override.
    public var forceSemanticSearchExperimentAssignment: WMFSemanticSearchDataController.ExperimentAssignment? {
        get {
            guard let rawValue: String = try? userDefaultsStore?.load(key: WMFUserDefaultsKey.developerSettingsForceSemanticSearchExperimentAssignment.rawValue) else {
                return nil
            }
            return WMFSemanticSearchDataController.ExperimentAssignment(rawValue: rawValue)
        }
        set {
            if let newValue {
                try? userDefaultsStore?.save(key: WMFUserDefaultsKey.developerSettingsForceSemanticSearchExperimentAssignment.rawValue, value: newValue.rawValue)
            } else {
                try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.developerSettingsForceSemanticSearchExperimentAssignment.rawValue)
            }
        }
    }

    // MARK: - Semantic Search Interleaved

    /// Local flag that turns the semantic search interleaved experiment on while there is no remote config.
    /// TODO: Replace with a key in the remote feature config (the kill switch), keeping this as a
    /// developer override, once the key name is agreed with Android.
    public var enableSemanticSearchInterleaved: Bool {
        get { loadFlag(.developerSettingsEnableSemanticSearchInterleaved) }
        set { saveFlag(.developerSettingsEnableSemanticSearchInterleaved, newValue) }
    }

    /// Labels each row of the interleaved list with the request that gave it and the state the list ended in.
    public var showSemanticSearchInterleavedSourceBadge: Bool {
        get { loadFlag(.developerSettingsShowSemanticSearchInterleavedSourceBadge) }
        set { saveFlag(.developerSettingsShowSemanticSearchInterleavedSourceBadge, newValue) }
    }

    public var forceSemanticSearchInterleavedExperimentAssignment: WMFSemanticSearchInterleavedDataController.ExperimentAssignment? {
        get {
            guard let rawValue: String = try? userDefaultsStore?.load(key: WMFUserDefaultsKey.developerSettingsForceSemanticSearchInterleavedExperimentAssignment.rawValue) else {
                return nil
            }
            return WMFSemanticSearchInterleavedDataController.ExperimentAssignment(rawValue: rawValue)
        }
        set {
            if let newValue {
                try? userDefaultsStore?.save(key: WMFUserDefaultsKey.developerSettingsForceSemanticSearchInterleavedExperimentAssignment.rawValue, value: newValue.rawValue)
            } else {
                try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.developerSettingsForceSemanticSearchInterleavedExperimentAssignment.rawValue)
            }
        }
    }

    public var addSemanticSearchInterleavedTargetLanguageCode: String? {
        get { try? userDefaultsStore?.load(key: WMFUserDefaultsKey.developerSettingsAddSemanticSearchInterleavedTargetLanguageCode.rawValue) }
        set {
            if let newValue {
                try? userDefaultsStore?.save(key: WMFUserDefaultsKey.developerSettingsAddSemanticSearchInterleavedTargetLanguageCode.rawValue, value: newValue)
            } else {
                try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.developerSettingsAddSemanticSearchInterleavedTargetLanguageCode.rawValue)
            }
        }
    }

    public var forceSemanticSearchInterleavedRetrievalScenario: WMFSemanticSearchInterleavedDataController.ForcedRetrievalScenario? {
        get {
            guard let rawValue: String = try? userDefaultsStore?.load(key: WMFUserDefaultsKey.developerSettingsForceSemanticSearchInterleavedRetrievalScenario.rawValue) else {
                return nil
            }
            return WMFSemanticSearchInterleavedDataController.ForcedRetrievalScenario(rawValue: rawValue)
        }
        set {
            if let newValue {
                try? userDefaultsStore?.save(key: WMFUserDefaultsKey.developerSettingsForceSemanticSearchInterleavedRetrievalScenario.rawValue, value: newValue.rawValue)
            } else {
                try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.developerSettingsForceSemanticSearchInterleavedRetrievalScenario.rawValue)
            }
        }
    }

    // MARK: - Discover

    /// Forces the whole Discover feature on, without the remote feature config. In production the
    /// remote key `iosv1.discoverExperimentEnabled` turns the feature on.
    public var enableDiscover: Bool {
        get { loadFlag(.developerSettingsEnableDiscover) }
        set {
            saveFlag(.developerSettingsEnableDiscover, newValue)
            NotificationCenter.default.post(name: WMFNSNotification.discoverAnnouncementStateDidChange, object: nil)
        }
    }

    /// Debugging convenience: overrides the persisted Discover experiment bucket at read time
    /// without re-rolling it. Nil means no override.
    public var forceDiscoverExperimentAssignment: WMFDiscoverDataController.ExperimentAssignment? {
        get {
            guard let rawValue: String = try? userDefaultsStore?.load(key: WMFUserDefaultsKey.developerSettingsForceDiscoverExperimentAssignment.rawValue) else {
                return nil
            }
            return WMFDiscoverDataController.ExperimentAssignment(rawValue: rawValue)
        }
        set {
            if let newValue {
                try? userDefaultsStore?.save(key: WMFUserDefaultsKey.developerSettingsForceDiscoverExperimentAssignment.rawValue, value: newValue.rawValue)
            } else {
                try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.developerSettingsForceDiscoverExperimentAssignment.rawValue)
            }
            NotificationCenter.default.post(name: WMFNSNotification.discoverAnnouncementStateDidChange, object: nil)
        }
    }

    // MARK: - New For You modules

    /// Turns on the For You modules that are not released yet (T446651): the Random article and
    /// Games modules. This developer setting is the only thing that turns them on. While it is
    /// on, the Explore feed leaves out its game card, which the Games module replaces.
    public var enableNewForYouModules: Bool {
        get { loadFlag(.developerSettingsEnableNewForYouModules) }
        set {
            saveFlag(.developerSettingsEnableNewForYouModules, newValue)
            NotificationCenter.default.post(name: WMFNSNotification.forYouModuleVisibilityDidChange, object: nil)
        }
    }

    // MARK: - Comic

    /// Turns on the Revision History Comic, which is not released yet (T445639). This developer
    /// setting is the only thing that turns it on. For now that is the Comic row in the profile
    /// menu (T448988).
    public var enableComic: Bool {
        get { loadFlag(.developerSettingsEnableComic) }
        set { saveFlag(.developerSettingsEnableComic, newValue) }
    }

    /// Debugging convenience: shows the dot on the Comic row in the profile menu. The dot has no
    /// other trigger until the episode manifest exists (T448982). Has no effect while `enableComic`
    /// is off.
    public var forceComicEntryPointIndicator: Bool {
        get { loadFlag(.developerSettingsForceComicEntryPointIndicator) }
        set { saveFlag(.developerSettingsForceComicEntryPointIndicator, newValue) }
    }

    /// Temporary (T449533): uses the bundled comic JSON instead of `iosv1.wikiComics` from the remote
    /// feature config, until the remote config has the final data. Has no effect while `enableComic`
    /// is off. With `enableComic` on and this off, only the remote config is used.
    public var useLocalComicConfig: Bool {
        get { loadFlag(.developerSettingsUseLocalComicConfig) }
        set { saveFlag(.developerSettingsUseLocalComicConfig, newValue) }
    }

    // MARK: - Year in Review end screen cards

    /// Debugging convenience: overrides the persisted Year in Review end screen cards bucket at read
    /// time without re-rolling it. The language gate still applies. Nil means no override.
    public var forceYiREndCardsExperimentAssignment: WMFYearInReviewEndCardsDataController.Assignment? {
        get {
            guard developerSettingsEnableDeveloperMode,
                  let rawValue: String = try? userDefaultsStore?.load(key: WMFUserDefaultsKey.developerSettingsForceYiREndCardsExperimentAssignment.rawValue) else {
                return nil
            }
            return WMFYearInReviewEndCardsDataController.Assignment(rawValue: rawValue)
        }
        set {
            if let newValue {
                try? userDefaultsStore?.save(key: WMFUserDefaultsKey.developerSettingsForceYiREndCardsExperimentAssignment.rawValue, value: newValue.rawValue)
            } else {
                try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.developerSettingsForceYiREndCardsExperimentAssignment.rawValue)
            }
        }
    }

    // MARK: - Local Notifications

    /// Gates the daily top read local notification prototype. Off by default.
    public var enableDailyTopReadNotifications: Bool {
        get { Self.enableDailyTopReadNotifications }
        set { saveFlag(.developerSettingsEnableDailyTopReadNotifications, newValue) }
    }

    /// Static so app launch and background refresh can read the flag without initializing `shared`.
    public static var enableDailyTopReadNotifications: Bool {
        (try? WMFDataEnvironment.current.userDefaultsStore?.load(key: WMFUserDefaultsKey.developerSettingsEnableDailyTopReadNotifications.rawValue)) ?? false
    }

    // MARK: - Remote Feature Flags

    /// Comes from `iosv1.visualEditorEnabled` in the remote feature config. A missing key or a
    /// missing config keeps the legacy source editor flow.
    public var isVisualEditorEnabled: Bool {
        loadFeatureConfig()?.ios.visualEditorEnabled ?? false
    }

    /// True while the "Enable Semantic Search" developer setting is on. While it is off, comes from
    /// `iosv1.semanticSearchEnabledv2` in the remote feature config. A missing key or a missing
    /// config keeps the feature off.
    public var isSemanticSearchEnabled: Bool {
        enableSemanticSearch || (loadFeatureConfig()?.ios.semanticSearchEnabled ?? false)
    }

    // MARK: - Remote Settings

    /// The last config that the app fetched. Like Android, it does not expire: when the app cannot
    /// fetch a new config, it keeps the last values instead of turning every remote feature off.
    /// The app fetches again when its version changes, so a new version does not keep the old
    /// version's config.
    public func loadFeatureConfig() -> WMFFeatureConfigResponse? {
        if let featureConfig {
            return featureConfig
        }
        let cachedFeatureConfig: WMFFeatureConfigResponse? = try? sharedCacheStore?.load(key: Self.cacheDirectoryName, Self.cacheFeatureConfigFileName)
        self.featureConfig = cachedFeatureConfig
        return cachedFeatureConfig
    }

    @objc public func fetchFeatureConfig(completion: @escaping @Sendable (Error?) -> Void) {
        guard let service else {
            completion(WMFDataControllerError.basicServiceUnavailable)
            return
        }
        guard let primaryAppLanguage = WMFDataEnvironment.current.primaryAppLanguage,
              let featureConfigURL = URL.featureConfigURL(project: WMFProject.wikipedia(primaryAppLanguage)) else {
            completion(WMFDataControllerError.failureCreatingRequestURL)
            return
        }
        let featureConfigRequest = WMFBasicServiceRequest(url: featureConfigURL, method: .GET, acceptType: .json)
        service.performDecodableGETWithResponse(request: featureConfigRequest) { [weak self] (result: Result<WMFServiceResponse<WMFFeatureConfigResponse>, Error>) in
            guard let self else { return }
            switch result {
            case .success(let serviceResponse):
                self.featureConfig = serviceResponse.value
                self.featureConfig?.cachedDate = Date()
                self.featureConfig?.serverDate = serviceResponse.header("Date").flatMap { DateFormatter.httpHeaderDateFormatter.date(from: $0) }
                do {
                    try self.sharedCacheStore?.save(key: Self.cacheDirectoryName, Self.cacheFeatureConfigFileName, value: featureConfig)
                } catch {
                    print(error)
                }
                completion(nil)
            case .failure(let error):
                completion(error)
            }
        }
    }

    @_spi(Testing) public func reset() {
        featureConfig = nil
        _sharedCacheStore.value = WMFDataEnvironment.current.sharedCacheStore
    }
}
