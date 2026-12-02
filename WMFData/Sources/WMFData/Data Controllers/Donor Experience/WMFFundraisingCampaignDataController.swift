import Foundation

// @unchecked Sendable: must stay an NSObject subclass for Obj-C callers, so it
// cannot be an actor. All mutable state lives in WMFLockIsolated boxes below.
@objc final public class WMFFundraisingCampaignDataController: NSObject, @unchecked Sendable {
    
    // MARK: - Properties

    private let _service: WMFLockIsolated<WMFService?>
    var service: WMFService? {
        get { _service.value }
        set { _service.value = newValue }
    }
    private let _sharedCacheStore: WMFLockIsolated<WMFKeyValueStore?>
    var sharedCacheStore: WMFKeyValueStore? {
        get { _sharedCacheStore.value }
        set { _sharedCacheStore.value = newValue }
    }
    private let _mediaWikiService: WMFLockIsolated<WMFService?>
    var mediaWikiService: WMFService? {
        get { _mediaWikiService.value }
        set { _mediaWikiService.value = newValue }
    }

    private let _activeCountryConfigs = WMFLockIsolated<[WMFFundraisingCampaignConfig]>([])
    private var activeCountryConfigs: [WMFFundraisingCampaignConfig] {
        get { _activeCountryConfigs.value }
        set { _activeCountryConfigs.value = newValue }
    }
    private let _promptState = WMFLockIsolated<WMFFundraisingCampaignPromptState?>(nil)
    private var promptState: WMFFundraisingCampaignPromptState? {
        get { _promptState.value }
        set { _promptState.value = newValue }
    }
    private let preferencesBannerOptIns = WMFLockIsolated<[WMFProject: Bool]>([:])
    // The donor preference belongs to the account, so one value is correct for all wikis.
    private let isWebDonor = WMFLockIsolated(false)
    // Only the newest options request sets `isWebDonor`. A slow response of an earlier account must not replace it.
    private let latestWebDonorRequest = WMFLockIsolated(0)
    private let _hasPresentedCampaignThisSession = WMFLockIsolated(false)
    
    private let cacheDirectoryName = WMFSharedCacheDirectoryNames.donorExperience.rawValue
    private let cacheConfigFileName = "AppsCampaignConfig"
    private let cachePromptStateFileName = "WMFFundraisingCampaignPromptState"

    private var isForcingBannerForDevelopment: Bool {
        WMFDeveloperSettingsDataController.shared.forceFundraisingCampaignBanner
    }

    // MARK: - Lifecycle
    private init(service: WMFService? = WMFDataEnvironment.current.basicService, sharedCacheStore: WMFKeyValueStore? = WMFDataEnvironment.current.sharedCacheStore, mediaWikiService: WMFService? = WMFDataEnvironment.current.mediaWikiService) {
        self._service = WMFLockIsolated(service)
        self._sharedCacheStore = WMFLockIsolated(sharedCacheStore)
        self._mediaWikiService = WMFLockIsolated(mediaWikiService)
        super.init()
    }
    
    @objc(sharedInstance)
    public static let shared = WMFFundraisingCampaignDataController()
    
    // MARK: - Session State
    /// True once the campaign banner has shown in this app session. Year in Review reads this so its
    /// announcement does not show right after the banner. Kept in memory only. The app clears it
    /// when it goes to the background, so the announcement waits for the next app open.
    public var hasPresentedCampaignThisSession: Bool {
        _hasPresentedCampaignThisSession.value
    }
    /// Call this when the campaign banner is shown.
    public func markCampaignPresentedThisSession() {
        _hasPresentedCampaignThisSession.value = true
    }
    /// Call this when the app goes to the background. The next app open is a new session.
    public func clearSessionState() {
        _hasPresentedCampaignThisSession.value = false
    }

    @objc private func appDidEnterBackground() {
        _hasPresentedCampaignThisSession.value = false
    }

    /// True until the app has gone inactive once. The app saves this date as a plain `Date`, not
    /// JSON, so it is read from `UserDefaults` directly rather than through `WMFKeyValueStore`.
    private var isFirstAppSession: Bool {
        UserDefaults.standard.object(forKey: WMFUserDefaultsKey.appResignActiveDate.rawValue) as? Date == nil
    }
    
    // MARK: - Public
    
    public func isOptedIn(project: WMFProject) async -> Bool {
        return preferencesBannerOptIns.value[project] ?? true
    }

    /// Whether the campaign banner would show for this project right now. Uses the same checks as
    /// the article banner, but shows nothing and saves nothing.
    /// - Parameters:
    ///   - countryCode: Country code of the user. Can use Locale.current.region?.identifier
    ///   - wmfProject: Project to check. The article view passes the article's project.
    ///   - currentDate: Current date, sent in as a parameter for stable unit testing.
    /// - Returns: True if the banner would show.
    public func shouldShowCampaign(countryCode: String, wmfProject: WMFProject, currentDate: Date = Date()) async -> Bool {

        guard let asset = loadActiveCampaignAsset(countryCode: countryCode, wmfProject: wmfProject, currentDate: currentDate),
              asset.actions.first?.url != nil else {
            return false
        }

        if isForcingBannerForDevelopment {
            return true
        }

        guard await isOptedIn(project: wmfProject) else {
            return false
        }

        // A reader who consented to the donor recognition on the web gets fewer fundraising appeals.
        guard !isWebDonor.value else {
            return false
        }

        // The banner never shows in the first app session.
        guard !isFirstAppSession else {
            return false
        }

        let twoFiftyDaysAgo = currentDate.addingTimeInterval(-TimeInterval(60 * 60 * 24 * 250))
        let recentDonations = WMFDonateDataController.shared.loadLocalDonationHistory(startDate: twoFiftyDaysAgo, endDate: currentDate) ?? []
        guard recentDonations.isEmpty else {
            return false
        }

        let hasDonationReminderOutcome = WMFDonationReminderDataController.shared.loadReminder() != nil && currentDate < WMFDonationReminderDataController.reminderEndDate
        guard !hasDonationReminderOutcome else {
            return false
        }

        return true
    }
    
    /// Set asset as "maybe later" in persistence, so that it can be loaded later only once the maybe later date has passed
    /// - Parameters:
    ///   - asset: WMFAsset to mark as maybe later
    ///   - currentDate: Current date, sent in as a parameter for stable unit testing.
    public func markAssetAsMaybeLater(asset: WMFFundraisingCampaignConfig.WMFAsset, currentDate: Date) {
        guard let oneDayLater = Calendar.current.date(byAdding: .day, value: 1, to: currentDate) else {
            return
        }
        let nextDayMidnight = Calendar.current.startOfDay(for: oneDayLater)
        let promptState = WMFFundraisingCampaignPromptState(campaignID: asset.id, isHidden: false, maybeLaterDate: nextDayMidnight)
        try? sharedCacheStore?.save(key: cacheDirectoryName, cachePromptStateFileName, value: promptState)
        self.promptState = promptState
    }

    
    /// Determine if "maybe later option"should be displayed
    /// - Parameters:
    ///   - asset: WMFAsset displayed
    ///   - currentDate: Current date, sent in as a parameter for stable unit testing.
    /// - Returns: Bool
    public func showShowMaybeLaterOption(asset: WMFFundraisingCampaignConfig.WMFAsset, currentDate: Date) -> Bool {

        let calendar = Calendar.current
        let endDateComponents = calendar.dateComponents([.year, .month, .day], from: asset.endDate)
        let currentDateComponents = calendar.dateComponents([.year, .month, .day], from: currentDate)

        return !(endDateComponents == currentDateComponents)
    }

    /// Set asset as permanently hidden in persistence, so that it cannot be loaded and displayed on subsequent attempts.
    /// - Parameter asset: WMFAsset to mark as hidden
    public func markAssetAsPermanentlyHidden(asset: WMFFundraisingCampaignConfig.WMFAsset) {
        let promptState = WMFFundraisingCampaignPromptState(campaignID: asset.id, isHidden: true, maybeLaterDate: nil)
        try? sharedCacheStore?.save(key: cacheDirectoryName, cachePromptStateFileName, value: promptState)
        self.promptState = promptState
    }
    
    /// Load actively running campaign text. This method automatically filters out campaigns that:
    ///     1. Have start or end dates that do not contain the current date param
    ///     2. That were flagged as permanently hidden or "maybe later" and "maybe later" date has not come to pass
    ///     3. That do not have a country code that matches the country code param
    ///     4. That do not have translation text for the associated wiki param (wmfProject).
    ///
    /// - Parameters:
    ///   - countryCode: Country code of the user. Can use Locale.current.regionCode
    ///   - wmfProject: wmfProject to pull translated campaign text against. Send in the article view project if displaying campaign text on article.
    ///   - currentDate: Current date, sent in as a parameter for stable unit testing.
    /// - Returns: WMFAsset containing information to display in campaign modal.
    public func loadActiveCampaignAsset(countryCode: String, wmfProject: WMFProject, currentDate: Date) -> WMFFundraisingCampaignConfig.WMFAsset? {

        guard !isForcingBannerForDevelopment else {
            return forcedCampaignAssetForDevelopment(countryCode: countryCode, wmfProject: wmfProject, currentDate: currentDate)
        }

        guard activeCountryConfigs.isEmpty else {
            
            // re-filter activeCountryConfigs in case campaigns have ended
            self.activeCountryConfigs = activeCountryConfigs(from: activeCountryConfigs, currentDate: currentDate)
            
            return queuedActiveLanguageSpecificAsset(languageCode: wmfProject.languageCode, languageVariantCode: wmfProject.languageVariantCode, currentDate: currentDate)
        }
        
        // Load old response from cache and return first asset with matching country code, valid date, and matching language assets.
        let cachedResult: WMFFundraisingCampaignConfigResponse? = try? sharedCacheStore?.load(key: cacheDirectoryName, cacheConfigFileName)
        
        if let cachedResult {
            activeCountryConfigs = activeCountryConfigs(from: cachedResult, countryCode: countryCode, currentDate: currentDate)

            return queuedActiveLanguageSpecificAsset(languageCode: wmfProject.languageCode, languageVariantCode: wmfProject.languageVariantCode, currentDate: currentDate)
        }
        
        return nil
    }
    
    @objc public func fetchConfig(countryCode: String, currentDate: Date) {
        fetchConfig(countryCode: countryCode, currentDate: currentDate) { result in
            
        }
    }

    /// Fetches the apps campaign configuration data (MediaWiki:AppsCampaignConfig.json, from donate.wikimedia.org, or from test.wikipedia.org when the Use Test Wiki Donate Configs developer setting is on) and caches the response. Valid assets can be loaded with loadActiveCampaignAsset
    /// - Parameters:
    ///   - countryCode: Country code of the user. Can use Locale.current.regionCode
    ///   - currentDate: Current date, sent in as a parameter for stable unit testing.
    ///   - completion: Completion handler indicating if the fetch was successful or not.
    public func fetchConfig(countryCode: String, currentDate: Date, completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        guard let service else {
            completion(.failure(WMFDataControllerError.basicServiceUnavailable))
            return
        }
        
        guard let url = URL.fundraisingCampaignConfigURL(environment: WMFDeveloperSettingsDataController.shared.donateConfigsServiceEnvironment)
        else {
            completion(.failure(WMFDataControllerError.failureCreatingRequestURL))
            return
        }
        
        let parameters: [String: Any] = [
            "action": "raw"
        ]
        
        let request = WMFBasicServiceRequest(url: url, method: .GET, parameters: parameters, acceptType: .json)
        service.performDecodableGET(request: request) { [weak self] (result: Result<WMFFundraisingCampaignConfigResponse, Error>) in
            
            guard let self else {
                return
            }

            switch result {
            case .success(let response):
                
                activeCountryConfigs = self.activeCountryConfigs(from: response, countryCode: countryCode, currentDate: currentDate)

                try? sharedCacheStore?.save(key: cacheDirectoryName, cacheConfigFileName, value: response)
                
                completion(.success(()))
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }
    
    /// Removes the donor status of the account that logged out. A logged-out reader is never a web donor,
    /// so the status is correct also when the next options request fails.
    public func clearWebDonorStatus() {
        latestWebDonorRequest.withLock { latestRequest in
            latestRequest += 1
            isWebDonor.value = false
        }
    }

    public func fetchMediaWikiBannerOptIn(project: WMFProject, completion: (@Sendable (Result<Void, Error>) -> Void)? = nil) {
        guard let mediaWikiService else {
            completion?(.failure(WMFDataControllerError.mediaWikiServiceUnavailable))
            return
        }
        
        guard let url = URL.mediaWikiAPIURL(project: project) else {
            completion?(.failure(WMFDataControllerError.failureCreatingRequestURL))
            return
        }
        
        let parameters: [String: Any] = [
            "action": "query",
            "meta": "userinfo",
            "uiprop": "options",
            "format": "json"
        ]
        
        let request = WMFMediaWikiServiceRequest(url:url, method: .GET, backend: .mediaWiki, parameters: parameters)
        let webDonorRequest = latestWebDonorRequest.withLock { latestRequest in
            latestRequest += 1
            return latestRequest
        }
        
        let completion: @Sendable (Result<[String: Any]?, Error>) -> Void = { result in
            switch result {
            case .success(let dict):
                
                if let query = dict?["query"] as? [String: Any],
                   let userInfo = query["userinfo"] as? [String: Any],
                   let options = userInfo["options"] as? [String: Any] {
                    
                    if options.keys.contains("centralnotice-display-campaign-type-fundraising") {
                        
                        let responseOptInFlag = (options["centralnotice-display-campaign-type-fundraising"] as? Bool) ?? false
                        self.preferencesBannerOptIns.withLock { $0[project] = responseOptInFlag }
                    }

                    let donorPreference = options[WMFDonorStatusDataController.preferenceName] as? String ?? ""
                    let isWebDonor = WMFDonorStatusDataController.webDonorStatus(fromPreference: donorPreference)?.isRecentDonor == true
                    self.latestWebDonorRequest.withLock { latestRequest in
                        if latestRequest == webDonorRequest {
                            self.isWebDonor.value = isWebDonor
                        }
                    }
                }
                
                completion?(.success(()))
            case .failure(let error):
                completion?(.failure(error))
            }
        }
        
        mediaWikiService.perform(request: request, completion: completion)
    }
    
    // MARK: - Development

    /// Clears the persisted "maybe later" / permanently hidden prompt state so the campaign banner
    /// can present again. Orchestrated by WMFDeveloperSettingsDataController for the developer
    /// settings screen; lives here because the prompt state cache is private to this controller.
    public func clearPromptState() {
        promptState = nil
        try? sharedCacheStore?.remove(key: cacheDirectoryName, cachePromptStateFileName)
    }

    public func clearConfigCache() {
        activeCountryConfigs = []
        try? sharedCacheStore?.remove(key: cacheDirectoryName, cacheConfigFileName)
    }

    /// Only reachable via the "Force Fundraising Campaign Banner" developer setting. Reads the raw
    /// cached config (saved unfiltered by fetchConfig) and returns the first asset, ignoring country,
    /// date window, and prompt state, falling back to any language if the wiki has no asset.
    private func forcedCampaignAssetForDevelopment(countryCode: String, wmfProject: WMFProject, currentDate: Date) -> WMFFundraisingCampaignConfig.WMFAsset? {

        guard let cachedResult: WMFFundraisingCampaignConfigResponse = try? sharedCacheStore?.load(key: cacheDirectoryName, cacheConfigFileName) else {
            return nil
        }

        let configs = activeCountryConfigs(from: cachedResult, countryCode: countryCode, currentDate: currentDate, ignoringCountryAndDateFilters: true)

        if let languageCode = wmfProject.languageCode {
            for config in configs {
                if let asset = config.assets[languageCode] {
                    return asset
                }
            }
        }

        return configs.first?.assets.values.first
    }

    // MARK: - Testing

    @_spi(Testing) public func reset() {
        service = WMFDataEnvironment.current.basicService
        mediaWikiService = WMFDataEnvironment.current.mediaWikiService
        sharedCacheStore = WMFDataEnvironment.current.sharedCacheStore
        activeCountryConfigs = []
        promptState = nil
        preferencesBannerOptIns.value = [:]
        clearWebDonorStatus()
        _hasPresentedCampaignThisSession.value = false
    }
    
    // MARK: - Private
    
    private func queuedActiveLanguageSpecificAsset(languageCode: String?, languageVariantCode: String?, currentDate: Date) -> WMFFundraisingCampaignConfig.WMFAsset? {
        
        guard let asset = activeLanguageSpecificAsset(languageCode: languageCode, languageVariantCode: languageVariantCode) else {
            return nil
        }

        let validateAsset: ((WMFFundraisingCampaignConfig.WMFAsset, WMFFundraisingCampaignPromptState) -> WMFFundraisingCampaignConfig.WMFAsset?) = { asset, promptState in
            guard promptState.campaignID == asset.id else {
                return asset
            }
            
            // We have saved some state on the campaign ID. Check to confirm it hasn't been permanently hidden and maybe later date has passed
            
            guard promptState.isHidden == false else {
                return nil
            }
            
            guard let maybeLaterDate = promptState.maybeLaterDate else {
                return asset
            }
            
            guard maybeLaterDate <= currentDate else {
                return nil
            }
            
            return asset
        }
         
        if let promptState {
            return validateAsset(asset, promptState)
        } else if let promptState: WMFFundraisingCampaignPromptState = try? sharedCacheStore?.load(key: cacheDirectoryName, cachePromptStateFileName) {
            return validateAsset(asset, promptState)
        } else {
            return asset
        }
    }
    
    private func activeLanguageSpecificAsset(languageCode: String?, languageVariantCode: String?) -> WMFFundraisingCampaignConfig.WMFAsset? {
        
        guard let languageCode else {
            return nil
        }
        
        for config in activeCountryConfigs {
            if let languageCodeAsset = config.assets[languageCode] {
                return languageCodeAsset
            } else if let languageVariantCode,
                let languageVariantCodeAsset = config.assets[languageVariantCode] {
                return languageVariantCodeAsset
            }
        }

        return nil
    }
    
    private func activeCountryConfigs(from currentConfigs: [WMFFundraisingCampaignConfig], currentDate: Date) -> [WMFFundraisingCampaignConfig] {
        
        var configs: [WMFFundraisingCampaignConfig] = []
        currentConfigs.forEach { config in
            
            guard let firstAsset = config.assets.values.first else {
                return
            }
            
            
            guard (firstAsset.startDate...firstAsset.endDate).contains(currentDate) else {
                return
            }

            configs.append(config)
        }
        
        return configs
    }
    
    private func activeCountryConfigs(from response: WMFFundraisingCampaignConfigResponse, countryCode: String, currentDate: Date, ignoringCountryAndDateFilters: Bool = false) -> [WMFFundraisingCampaignConfig] {

        var configs: [WMFFundraisingCampaignConfig] = []

        response.configs.forEach({ config in

            guard config.countryCodes.contains(countryCode) || ignoringCountryAndDateFilters else {
                return
            }

            let dateFormatter = DateFormatter.mediaWikiAPIDateFormatter
            guard let startDate = dateFormatter.date(from: config.startTimeString),
                  let endDate = dateFormatter.date(from: config.endTimeString) else {
                return
            }

            guard (startDate...endDate).contains(currentDate) || ignoringCountryAndDateFilters else {
                return
            }
            
            var finalAssets: [String: WMFFundraisingCampaignConfig.WMFAsset] = [:]
            
            for (key, value) in config.assets {
                
                guard !value.isEmpty else {
                    continue
                }
                let appInstallID = WMFDataEnvironment.current.appInstallIDUtility?() ?? "TEST-INSTALL-ID"

                let seed = "\(config.id)|\(key)|\(appInstallID)"
                let randomAsset = randomAssetFrom(assets: value, seed: seed)

                let actions: [WMFFundraisingCampaignConfig.WMFAsset.WMFAction] = randomAsset.actions.map { action in
                    
                    guard let urlString = action.urlString,
                       let url = URL(string: urlString) else {
                        return WMFFundraisingCampaignConfig.WMFAsset.WMFAction(title: action.title, url: nil)
                    }
                    
                    return WMFFundraisingCampaignConfig.WMFAsset.WMFAction(title: action.title, url: url)
                }

                let asset = WMFFundraisingCampaignConfig.WMFAsset(id: config.id, assetID: randomAsset.id, textHtml: randomAsset.text, footerHtml: randomAsset.footer, actions: actions, countryCode: countryCode, currencyCode: randomAsset.currencyCode, startDate: startDate, endDate: endDate, languageCode: key)
                finalAssets[key] = asset
            }
            
            configs.append(WMFFundraisingCampaignConfig(id: config.id, assets: finalAssets))
        })
        
        return configs
    }


    // MARK: - Deterministic bucketing

    /// Stable hash mapped to [0, 1).
    private func stableHash01(_ seed: String) -> Double {
        // FNV-1a 64-bit
        var hash: UInt64 = 1469598103934665603
        let prime: UInt64 = 1099511628211
        for b in seed.utf8 {
            hash ^= UInt64(b)
            hash &*= prime
        }
        return Double(hash) / Double(UInt64.max)
    }

    /// Deterministically picks one asset using (optionally) weighted A/B configuration.
    private func randomAssetFrom(assets: [WMFFundraisingCampaignConfigResponse.FundraisingCampaignConfig.Asset], seed: String
    ) -> WMFFundraisingCampaignConfigResponse.FundraisingCampaignConfig.Asset {
        guard !assets.isEmpty else { return assets[0] }

        let weights = assets.compactMap { $0.weight.map(Double.init) }
        if weights.count != assets.count || !weights.allSatisfy({ $0 >= 0 }) {
            return assets[0]
        }

        let sum = weights.reduce(0, +)
        if abs(sum - 1.0) >= 1e-6 { // tolerence for 0.000001
            return assets[0]
        }

        let stableSeed = stableHash01(seed)
        var currentSum = 0.0
        for (index, weight) in weights.enumerated() {
            currentSum += weight
            if stableSeed <= currentSum || index == weights.count - 1 {
                return assets[index]
            }
        }
        return assets[0]
    }

}

// MARK: - Private Models

private struct WMFFundraisingCampaignConfigResponse: Codable {
    
    struct FundraisingCampaignConfig: Codable {
        
        struct Platforms: Codable {
            let ios: [String: String]
            
            enum CodingKeys: String, CodingKey {
                case ios = "iOS"
            }
        }
        
        struct Asset: Codable {
            
            struct Action: Codable {
                let title: String
                let urlString: String?
                
                enum CodingKeys: String, CodingKey {
                    case title = "title"
                    case urlString = "url"
                }
            }
            
            let weight: Float?
            let id: String?
            let text: String
            let footer: String
            let actions: [Action]
            let currencyCode: String
            
            enum CodingKeys: String, CodingKey {
                case id, weight
                case text = "text"
                case footer = "footer"
                case actions = "actions"
                case currencyCode = "currency_code"
            }
        }

        let startTimeString: String
        let endTimeString: String
        let id: String
        let platforms: Platforms
        let version: Int
        let countryCodes: [String]
        let assets: [String: [Asset]]
        
        enum CodingKeys: String, CodingKey {
            case startTimeString = "start_time"
            case endTimeString = "end_time"
            case id = "id"
            case platforms = "platforms"
            case version = "version"
            case countryCodes = "countries"
            case assets = "assets"
        }
    }
    
    static let currentVersion = 3
    let configs: [FundraisingCampaignConfig]
    
    init(from decoder: Decoder) throws {
        
        // Custom decoding to ignore invalid versions
        
        var versionContainer = try decoder.unkeyedContainer()
        var campaignContainer = try decoder.unkeyedContainer()
        
        var validVersionConfigs: [FundraisingCampaignConfig] = []
        while !versionContainer.isAtEnd {
            
            let wmfVersion: WMFConfigVersion
            let config: FundraisingCampaignConfig
            do {
                wmfVersion = try versionContainer.decode(WMFConfigVersion.self)
            } catch {
                // Skip
                _ = try? versionContainer.decode(WMFDiscardedElement.self)
                _ = try? campaignContainer.decode(WMFDiscardedElement.self)
                continue
            }
            
            guard wmfVersion.version == Self.currentVersion else {
                _ = try? campaignContainer.decode(WMFDiscardedElement.self)
                continue
            }
                
            do {
                config = try campaignContainer.decode(FundraisingCampaignConfig.self)
            } catch {
                // Skip
                _ = try? campaignContainer.decode(WMFDiscardedElement.self)
                continue
            }
            
            validVersionConfigs.append(config)
        }
        
        self.configs = validVersionConfigs
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(contentsOf: configs)
    }
}

private struct WMFFundraisingCampaignPromptState: Codable {
    let campaignID: String
    let isHidden: Bool
    let maybeLaterDate: Date?
}
