import Foundation

@objc public final actor WMFHomeDataController {

    private let feedDataController: any WMFFeedDataControlling
    private let basicService: WMFService?
    private let relatedPagesDataController: WMFRelatedPagesDataController
    private let variantTitlesDataController: WMFVariantTitlesDataController
    private let savedArticlesDataController: WMFSavedArticlesDataController
    private let onThisDayDataController: WMFOnThisDayDataController
    private let articleSearchDataController: WMFArticleSearchDataController
    private let placesLocationDataController: WMFPlacesLocationDataController

    private var pageInterestDataController: WMFPageInterestDataController? {
        try? WMFPageInterestDataController()
    }

    private var pageViewsDataController: WMFPageViewsDataController? {
        try? WMFPageViewsDataController()
    }

    nonisolated private let userDefaultsStore: WMFKeyValueStore?
    /// True when the developer setting for the For You modules that are not released yet is on.
    nonisolated private let newForYouModulesAreEnabled: @Sendable () -> Bool

    private struct CommunityKey: Hashable {
        let project: WMFProject
        let day: WMFFeedDay
    }

    /// A fetched day, with the day on which its request started.
    private struct CommunityDay {
        let response: WMFCommunityResponse
        let fetchedOn: WMFFeedDay

        func isUsable(for day: WMFFeedDay, today: WMFFeedDay) -> Bool {
            WMFHomeDataController.communityCopyIsUsable(fetchedOn: fetchedOn, for: day, today: today)
        }
    }

    /// Editors fill a day in during that day, so a copy fetched on the day itself can be partial.
    /// It answers only for today. A copy fetched after the day is final. Internal for tests.
    nonisolated static func communityCopyIsUsable(fetchedOn: WMFFeedDay, for day: WMFFeedDay, today: WMFFeedDay) -> Bool {
        fetchedOn > day || (day == today && fetchedOn == today)
    }

    /// Community days fetched in this session. Only the newest first page is also kept on disk.
    private var communityDays: [CommunityKey: CommunityDay] = [:]
    /// How many days `communityDays` keeps. The oldest days go first.
    private static let maxCommunityDaysInMemory = 60

    /// Community requests in flight. Callers that ask for the same day at the same time, such as
    /// the onboarding prefetch and the Home feed, share one request.
    private var communityRequests: [CommunityKey: Task<WMFCommunityResponse, Error>] = [:]

    @objc public static let shared = WMFHomeDataController()

    public init(
        feedDataController: any WMFFeedDataControlling = WMFFeedDataController.shared,
        basicService: WMFService? = WMFDataEnvironment.current.basicService,
        userDefaultsStore: WMFKeyValueStore? = WMFDataEnvironment.current.userDefaultsStore,
        relatedPagesDataController: WMFRelatedPagesDataController = WMFRelatedPagesDataController.shared,
        savedArticlesDataController: WMFSavedArticlesDataController = WMFSavedArticlesDataController.shared,
        onThisDayDataController: WMFOnThisDayDataController = WMFOnThisDayDataController.shared,
        articleSearchDataController: WMFArticleSearchDataController = WMFArticleSearchDataController.shared,
        placesLocationDataController: WMFPlacesLocationDataController = WMFPlacesLocationDataController.shared,
        variantTitlesDataController: WMFVariantTitlesDataController = WMFVariantTitlesDataController.shared,
        newForYouModulesAreEnabled: @escaping @Sendable () -> Bool = { WMFDeveloperSettingsDataController.shared.enableNewForYouModules }
    ) {
        self.feedDataController = feedDataController
        self.basicService = basicService
        self.userDefaultsStore = userDefaultsStore
        self.relatedPagesDataController = relatedPagesDataController
        self.savedArticlesDataController = savedArticlesDataController
        self.onThisDayDataController = onThisDayDataController
        self.articleSearchDataController = articleSearchDataController
        self.placesLocationDataController = placesLocationDataController
        self.variantTitlesDataController = variantTitlesDataController
        self.newForYouModulesAreEnabled = newForYouModulesAreEnabled
        
        NotificationCenter.default.addObserver(
            forName: WMFNSNotification.pageViewHistoryDidChange,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            guard let self else { return }
            // Notification is not Sendable. Read the Sendable project value before the task starts.
            let project = notification.object as? WMFProject
            Task {
                await self.invalidateForYouCache(project: project)
            }
        }
    }

    private func invalidateForYouCache(project: WMFProject?) {
        guard let store = WMFDataEnvironment.current.sharedCacheStore else { return }
        let target = project ?? selectedLanguage().map { WMFProject.wikipedia($0) }
        guard let target else { return }
        try? store.remove(key: forYouCacheKey(for: target))
    }

    // MARK: - Settings: New Install Onboarding

    public nonisolated func didSendNewInstallOnboardingStartEvent() -> Bool {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.didSendNewInstallOnboardingStartEvent.rawValue)) ?? false
    }

    public nonisolated func setDidSendNewInstallOnboardingStartEvent(_ newValue: Bool) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.didSendNewInstallOnboardingStartEvent.rawValue, value: newValue)
    }
    
    public nonisolated func hasSeenUpdatedHomeOnboarding() -> Bool {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.hasSeenUpdatedHomeOnboarding.rawValue)) ?? false
    }

    public nonisolated func setHasSeenUpdatedHomeOnboarding(_ newValue: Bool) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.hasSeenUpdatedHomeOnboarding.rawValue, value: newValue)
    }

    public nonisolated func hasSeenOneTimeOnboarding() -> Bool {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.hasSeenOneTimeOnboardingHome.rawValue)) ?? false
    }

    public nonisolated func setHasSeenOneTimeOnboarding(_ newValue: Bool) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.hasSeenOneTimeOnboardingHome.rawValue, value: newValue)
    }

    // MARK: - Settings: For You Swipe Onboarding

    /// Whether the swipe-up hint has been shown over the For You feed. It is shown at most once.
    public nonisolated func hasSeenForYouSwipeOnboarding() -> Bool {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.hasSeenForYouSwipeOnboarding.rawValue)) ?? false
    }

    public nonisolated func setHasSeenForYouSwipeOnboarding(_ newValue: Bool) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.hasSeenForYouSwipeOnboarding.rawValue, value: newValue)
    }

    // MARK: - Settings: New For You modules tooltip

    /// Stores, one time, whether the reader used Home before they got the new For You modules
    /// (T444651). Call this on each launch, before onboarding and before Home shows. The first call
    /// in a launch that has the modules stores the answer. The other calls change nothing.
    ///
    /// These three values are the only record that the app keeps of a visit to Home. The app also
    /// sets them for a new reader, so they prove an earlier visit only when the app reads them
    /// before it shows anything. A reader who used Home in earlier launches without the modules
    /// gets the answer true in the first launch that has them.
    public nonisolated func recordUsedHomeBeforeNewForYouModulesIfNeeded() {
        guard areNewForYouModulesAvailable() else { return }

        let key = WMFUserDefaultsKey.homeFeedUsedHomeBeforeNewForYouModules.rawValue
        let storedValue: Bool? = try? userDefaultsStore?.load(key: key)
        guard storedValue == nil else { return }

        let usedHome = hasSeenUpdatedHomeOnboarding() || hasSeenOneTimeOnboarding() || hasSeenForYouSwipeOnboarding()
        try? userDefaultsStore?.save(key: key, value: usedHome)
    }

    /// Whether the reader used Home before they got the new For You modules. False until
    /// `recordUsedHomeBeforeNewForYouModulesIfNeeded()` stores the answer.
    public nonisolated func usedHomeBeforeNewForYouModules() -> Bool {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedUsedHomeBeforeNewForYouModules.rawValue)) ?? false
    }

    /// Whether the reader can see the tooltip that announces the new For You modules: the reader
    /// has the modules and used Home before them. The tooltip keeps its own record of its dismissal.
    public nonisolated func isEligibleForNewForYouModulesTooltip() -> Bool {
        return areNewForYouModulesAvailable() && usedHomeBeforeNewForYouModules()
    }

    // MARK: - Settings: Selected Language

    public nonisolated func selectedLanguage() -> WMFLanguage? {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeSelectedLanguage.rawValue)) ?? nil
    }

    public nonisolated func setSelectedLanguage(_ newValue: WMFLanguage) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeSelectedLanguage.rawValue, value: newValue)
    }

    // MARK: - Settings: See first content preference

    /// Which content the Home feed shows first, chosen during app onboarding.
    public nonisolated func seeFirstContent() -> WMFHomeFeedSeeFirst {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedSeeFirst.rawValue)) ?? .community
    }

    public nonisolated func setSeeFirstContent(_ newValue: WMFHomeFeedSeeFirst) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeFeedSeeFirst.rawValue, value: newValue)
    }

    // MARK: - Settings: Community Modules

    public nonisolated func communityFeaturedArticleIsOn() -> Bool {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedCommunityFeaturedArticleIsOn.rawValue)) ?? true
    }

    public nonisolated func setCommunityFeaturedArticleIsOn(_ newValue: Bool) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeFeedCommunityFeaturedArticleIsOn.rawValue, value: newValue)
        NotificationCenter.default.post(name: WMFNSNotification.communityModuleVisibilityDidChange, object: nil)
    }

    public nonisolated func communityTopReadIsOn() -> Bool {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedCommunityTopReadIsOn.rawValue)) ?? true
    }

    public nonisolated func setCommunityTopReadIsOn(_ newValue: Bool) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeFeedCommunityTopReadIsOn.rawValue, value: newValue)
        NotificationCenter.default.post(name: WMFNSNotification.communityModuleVisibilityDidChange, object: nil)
    }

    public nonisolated func communityInTheNewsIsOn() -> Bool {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedCommunityInTheNewsIsOn.rawValue)) ?? true
    }

    public nonisolated func setCommunityInTheNewsIsOn(_ newValue: Bool) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeFeedCommunityInTheNewsIsOn.rawValue, value: newValue)
        NotificationCenter.default.post(name: WMFNSNotification.communityModuleVisibilityDidChange, object: nil)
    }

    public nonisolated func communityOnThisDayIsOn() -> Bool {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedCommunityOnThisDayIsOn.rawValue)) ?? true
    }

    public nonisolated func setCommunityOnThisDayIsOn(_ newValue: Bool) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeFeedCommunityOnThisDayIsOn.rawValue, value: newValue)
        NotificationCenter.default.post(name: WMFNSNotification.communityModuleVisibilityDidChange, object: nil)
    }

    public nonisolated func communityPictureOfTheDayIsOn() -> Bool {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedCommunityPictureOfTheDayIsOn.rawValue)) ?? true
    }

    public nonisolated func setCommunityPictureOfTheDayIsOn(_ newValue: Bool) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeFeedCommunityPictureOfTheDayIsOn.rawValue, value: newValue)
        NotificationCenter.default.post(name: WMFNSNotification.communityModuleVisibilityDidChange, object: nil)
    }

    // MARK: - Settings: For You Modules

    public nonisolated func forYouBasedOnInterestsIsOn() -> Bool {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedForYouBasedOnInterestsIsOn.rawValue)) ?? true
    }

    public nonisolated func setForYouBasedOnInterestsIsOn(_ newValue: Bool) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeFeedForYouBasedOnInterestsIsOn.rawValue, value: newValue)
        NotificationCenter.default.post(name: WMFNSNotification.forYouModuleVisibilityDidChange, object: nil)
    }

    public nonisolated func forYouBecauseYouReadIsOn() -> Bool {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedForYouBecauseYouReadIsOn.rawValue)) ?? true
    }

    public nonisolated func setForYouBecauseYouReadIsOn(_ newValue: Bool) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeFeedForYouBecauseYouReadIsOn.rawValue, value: newValue)
        NotificationCenter.default.post(name: WMFNSNotification.forYouModuleVisibilityDidChange, object: nil)
    }

    public nonisolated func forYouContinueReadingIsOn() -> Bool {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedForYouContinueReadingIsOn.rawValue)) ?? true
    }

    public nonisolated func setForYouContinueReadingIsOn(_ newValue: Bool) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeFeedForYouContinueReadingIsOn.rawValue, value: newValue)
        NotificationCenter.default.post(name: WMFNSNotification.forYouModuleVisibilityDidChange, object: nil)
    }

    /// True when the For You modules that are not released yet (Places of interest, Random and
    /// Games) are part of the reader's feed: the developer setting for them is on. Without it there
    /// are no such modules and no settings for them.
    public nonisolated func areNewForYouModulesAvailable() -> Bool {
        newForYouModulesAreEnabled()
    }

    public nonisolated func forYouPlacesOfInterestIsOn() -> Bool {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedForYouPlacesOfInterestIsOn.rawValue)) ?? true
    }

    /// Whether the feed shows the Places of interest module: it is available to the reader and on
    /// in settings.
    public nonisolated func isForYouPlacesOfInterestVisible() -> Bool {
        areNewForYouModulesAvailable() && forYouPlacesOfInterestIsOn()
    }

    public nonisolated func setForYouPlacesOfInterestIsOn(_ newValue: Bool) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeFeedForYouPlacesOfInterestIsOn.rawValue, value: newValue)
        NotificationCenter.default.post(name: WMFNSNotification.forYouModuleVisibilityDidChange, object: nil)
    }

    /// The setting for the Random article module. Hiding the module from its card menu does not
    /// change this: that hides the module for the rest of the day only.
    public nonisolated func forYouRandomIsOn() -> Bool {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedForYouRandomIsOn.rawValue)) ?? true
    }

    public nonisolated func setForYouRandomIsOn(_ newValue: Bool) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeFeedForYouRandomIsOn.rawValue, value: newValue)
        if newValue {
            // A reader who turns the module on in settings expects to see it now, even when they
            // hid it from the card earlier today.
            try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.homeFeedForYouRandomHiddenDate.rawValue)
        }
        NotificationCenter.default.post(name: WMFNSNotification.forYouModuleVisibilityDidChange, object: nil)
    }

    /// Hides the Random article module until the next day. The "Hide module" action of the random
    /// card calls this rather than turning the module off: the module is meant to come back with
    /// tomorrow's article.
    public nonisolated func hideForYouRandomForToday(now: Date = Date()) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeFeedForYouRandomHiddenDate.rawValue, value: now)
        NotificationCenter.default.post(name: WMFNSNotification.forYouModuleVisibilityDidChange, object: nil)
    }

    /// Whether the feed shows the Random article module: it is available to the reader, it is on
    /// in settings, and the reader did not hide it today.
    public nonisolated func isForYouRandomVisible(now: Date = Date()) -> Bool {
        areNewForYouModulesAvailable() && forYouRandomIsOn() && !isForYouRandomHiddenToday(now: now)
    }

    private nonisolated func isForYouRandomHiddenToday(now: Date) -> Bool {
        guard let hiddenDate: Date = try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedForYouRandomHiddenDate.rawValue) else {
            return false
        }
        return Calendar.current.isDate(hiddenDate, inSameDayAs: now)
    }

    // MARK: - Settings: Games module

    public nonisolated func forYouGamesIsOn() -> Bool {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedForYouGamesIsOn.rawValue)) ?? true
    }

    public nonisolated func setForYouGamesIsOn(_ newValue: Bool) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeFeedForYouGamesIsOn.rawValue, value: newValue)
        NotificationCenter.default.post(name: WMFNSNotification.forYouModuleVisibilityDidChange, object: nil)
    }

    public nonisolated func isForYouGamesVisible() -> Bool {
        areNewForYouModulesAvailable() && forYouGamesIsOn()
    }

    /// The card of the Games module: the first question of the day's "Which came first?" game and
    /// the state of the reader's session. Nil when the module is not visible, when the wiki has no
    /// games, or when there is no game for the day.
    ///
    /// Not part of `fetchForYou`: the state of the game changes during the day, and the feed must
    /// not wait for the On this day request that the first question needs.
    public func fetchForYouGamesTeaser(project: WMFProject, date: Date = Date()) async -> WMFForYouGamesTeaser? {
        guard isForYouGamesVisible(),
              WMFGamesDataController.isWhichCameFirstSupported(project: project),
              WMFDataEnvironment.current.coreDataStore != nil else { return nil }

        let dailyGameDate = DateFormatter.onThisDayAPIDateFormatter.string(from: date)
        let gamesDataController = WMFGamesDataController()
        guard let preview = try? await gamesDataController.fetchWhichCameFirstDailyContentPreview(date: dailyGameDate, project: project, onThisDayDataController: onThisDayDataController),
              let optionA = preview.optionA,
              let optionB = preview.optionB else { return nil }

        return WMFForYouGamesTeaser(project: project, dailyGameDate: dailyGameDate, optionA: optionA, optionB: optionB, state: preview.state)
    }

    /// The state of the reader's session of one day's game.
    /// Nil when the state cannot be read.
    public func fetchForYouGameState(project: WMFProject, dailyGameDate: String) async -> WMFDailyGameContentPreview.GameState? {
        guard WMFDataEnvironment.current.coreDataStore != nil else { return nil }
        do {
            let session = try await WMFGamesDataController().fetchWhichCameFirstDailySession(date: dailyGameDate, project: project)
            return WMFGamesDataController.contentPreviewState(for: session)
        } catch {
            return nil
        }
    }

    // MARK: - Seen Articles

    /// How long an article that the user saw stays out of the feed.
    public static let seenArticleSuppressionDays = 30

    /// The largest number of seen articles that the app keeps. The oldest go away first.
    private static let maxSeenArticles = 1000

    private nonisolated func seenArticleKey(title: String, project: WMFProject) -> String {
        "\(project.id)_\(title.normalizedForDisplay)"
    }

    /// Records that the user saw this article. Call this only when a card is on the screen.
    public nonisolated func recordSeenArticle(title: String, project: WMFProject, date: Date = Date()) {
        var seen = storedSeenArticles()
        seen[seenArticleKey(title: title, project: project)] = date

        // Remove the articles that are too old, then the oldest of the others, so the list has a limit.
        seen = Self.removingExpired(seen, now: date)
        if seen.count > Self.maxSeenArticles {
            let newest = seen.sorted { $0.value > $1.value }.prefix(Self.maxSeenArticles)
            seen = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        }

        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeFeedSeenArticles.rawValue, value: seen)
    }

    /// The titles of the articles that the user saw in the suppression period, for one project.
    public nonisolated func seenArticleTitles(project: WMFProject, now: Date = Date()) -> Set<String> {
        let seen = Self.removingExpired(storedSeenArticles(), now: now)
        let prefix = "\(project.id)_"

        return Set(seen.keys.compactMap { key in
            guard key.hasPrefix(prefix) else { return nil }
            return String(key.dropFirst(prefix.count))
        })
    }

    private nonisolated func storedSeenArticles() -> [String: Date] {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedSeenArticles.rawValue)) ?? [:]
    }

    private nonisolated static func removingExpired(_ seen: [String: Date], now: Date) -> [String: Date] {
        guard let oldest = Calendar.current.date(byAdding: .day, value: -seenArticleSuppressionDays, to: now) else {
            return seen
        }
        return seen.filter { $0.value > oldest }
    }

    // MARK: - Settings: Hidden Cards

    private static let maxHiddenCardKeys = 100

    public nonisolated func hiddenCardKeys() -> [String] {
        return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedHiddenCardKeys.rawValue)) ?? []
    }

    public nonisolated func hideCard(key: String) {
        var keys = hiddenCardKeys()
        guard !keys.contains(key) else { return }
        keys.append(key)
        if keys.count > Self.maxHiddenCardKeys {
            keys = Array(keys.dropFirst(keys.count - Self.maxHiddenCardKeys))
        }
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeFeedHiddenCardKeys.rawValue, value: keys)
    }

    public nonisolated func isCardHidden(key: String) -> Bool {
        return hiddenCardKeys().contains(key)
    }

    // MARK: - Settings: Interest Topics

    public nonisolated func interestTopics() -> [WMFArticleTopic] {
        let ids: [String] = (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.homeFeedInterestTopics.rawValue)) ?? []
        return ids.compactMap { WMFArticleTopic(rawValue: $0) }
    }

    public nonisolated func setInterestTopics(_ topics: [WMFArticleTopic]) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.homeFeedInterestTopics.rawValue, value: topics.map { $0.rawValue })
    }

    // MARK: - Warm-up for the For You fetch

    /// How long a warmed article group stays valid. The window covers the time between an
    /// interest selection and the fetch that uses it. It is short, so a later refresh of the
    /// feed gets new random articles.
    private static let warmedArticlesLifetime: TimeInterval = 5 * 60

    // MARK: - Daily seed interests

    /// How many interests seed the feed on one day, for each kind. The user can select an
    /// unbounded number of article interests, and each seed costs one network request when the
    /// feed loads. The caps bound that cost, and match the Android app: up to 5 topics and up to
    /// 5 article interests each day.
    private static let maxDailyTopicSeeds = 5
    private static let maxDailyPageInterestSeeds = 5

    /// Orders items for one calendar day, the same way on every call. The order comes from a
    /// stable hash of the day, the project, and the item key. Because of this, the warm-up and
    /// the fetch select the same seeds, the selection is random across users and items, and a
    /// new day gives a fresh selection. Swift's `Hasher` cannot do this: it has a new random
    /// seed on each launch.
    private nonisolated func dailySeedOrder<Item>(_ items: [Item], project: WMFProject, key: (Item) -> String) -> [Item] {
        Self.dailySeedOrder(items, project: project, now: Date(), key: key)
    }

    nonisolated static func dailySeedOrder<Item>(_ items: [Item], project: WMFProject, now: Date, key: (Item) -> String) -> [Item] {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: now)
        return items.sorted {
            Self.stableHash("\(day).\(project.id).\(key($0))") < Self.stableHash("\(day).\(project.id).\(key($1))")
        }
    }

    /// FNV-1a. Stable across launches and devices.
    private nonisolated static func stableHash(_ string: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return hash
    }

    private nonisolated func dailyTopicSeeds(from topics: [WMFArticleTopic], project: WMFProject) -> [WMFArticleTopic] {
        Array(dailySeedOrder(topics, project: project, key: { $0.rawValue }).prefix(Self.maxDailyTopicSeeds))
    }

    private nonisolated func dailyPageInterestSeeds(_ interests: [WMFPageInterest], project: WMFProject) -> [WMFPageInterest] {
        Array(dailySeedOrder(interests, project: project, key: { $0.title }).prefix(Self.maxDailyPageInterestSeeds))
    }

    private struct WarmedTopicArticles {
        let date: Date
        let articles: [WMFRandomArticle]
    }

    private struct WarmedRelatedPages {
        let date: Date
        let pages: [WMFRelatedPagesDataController.WMFRelatedPage]
    }

    private var warmedTopicArticles: [String: WarmedTopicArticles] = [:]
    /// A caller that waits for a topic download in flight. The id lets a cancelled caller leave the line.
    private struct TopicWaiter {
        let id: UUID
        let continuation: CheckedContinuation<[WMFRandomArticle], Error>
    }

    /// The callers of each topic download in flight, by key. A key is present while its download runs.
    private var warmedTopicWaiters: [String: [TopicWaiter]] = [:]
    private var warmedRelatedPages: [String: WarmedRelatedPages] = [:]
    private var warmedRelatedWaiters: [String: [CheckedContinuation<[WMFRelatedPagesDataController.WMFRelatedPage], Error>]] = [:]

    /// Fetches the article groups for the current interests into a short-lived cache. Call this
    /// after each interest change, while the user is still on the selection screen. The next
    /// `fetchForYou` then reads the groups from the cache instead of the network, so the feed
    /// is ready almost immediately. Repeated calls are cheap: a fresh group is not fetched again,
    /// and equal requests in flight share one download.
    public func warmForYouArticles(project: WMFProject) async {
        let topics = interestTopics()
        let interests = (try? await pageInterestDataController?.fetchPageInterests(project: project)) ?? []
        await warmForYouArticles(project: project, topics: topics, pageTitles: interests.map { $0.title })
    }

    /// Warm-up that accepts an explicit page-interest list, avoiding a Core Data read.
    /// Use this when the caller already holds the current in-memory state and the Core Data
    /// write may not have completed yet (e.g. immediately after toggling an article card).
    public func warmForYouArticles(project: WMFProject, topics: [WMFArticleTopic], pageTitles: [String]) async {
        // Warm only the seeds of the day, never every interest: the seed selection is what
        // bounds the network cost, and the fetch computes the same selection.
        let seedTopics = dailyTopicSeeds(from: topics, project: project)
        let seedTitles = Array(dailySeedOrder(pageTitles, project: project, key: { $0 }).prefix(Self.maxDailyPageInterestSeeds))

        await withTaskGroup(of: Void.self) { group in
            for topic in seedTopics {
                group.addTask {
                    _ = try? await self.warmedOrFetchedTopicArticles(for: topic, project: project)
                }
            }
            for title in seedTitles {
                group.addTask {
                    _ = try? await self.warmedOrFetchedRelatedPages(title: title, project: project)
                }
            }
        }
    }

    private func warmedOrFetchedTopicArticles(for topic: WMFArticleTopic, project: WMFProject) async throws -> [WMFRandomArticle] {
        let key = "\(topic.rawValue).\(project.id)"
        if let warmed = warmedTopicArticles[key], Date().timeIntervalSince(warmed.date) < Self.warmedArticlesLifetime {
            return warmed.articles
        }

        // Merge concurrent requests for the same group: the warm-up and a fetch that follows it
        // quickly must share one download.
        if warmedTopicWaiters[key] == nil {
            startTopicDownload(for: topic, project: project, key: key)
        }
        return try await waitForTopicArticles(key: key)
    }

    /// Starts the download of a topic in a task of its own. Every caller, the first one too, waits
    /// for it in `warmedTopicWaiters`, so no caller can stop the download for the others: the
    /// Discover run and the For You feed ask for the same topics, and a stopped run must not make
    /// the feed fail. A download that no caller waits for any more still fills the warm cache.
    private func startTopicDownload(for topic: WMFArticleTopic, project: WMFProject, key: String) {
        warmedTopicWaiters[key] = []
        Task {
            let result: Result<[WMFRandomArticle], Error>
            do {
                result = .success(try await fetchArticlesFromNetwork(for: topic, project: project))
            } catch {
                result = .failure(error)
            }
            if case .success(let articles) = result {
                warmedTopicArticles[key] = WarmedTopicArticles(date: Date(), articles: articles)
            }
            resumeWarmedTopicWaiters(key: key, with: result)
        }
    }

    /// Waits for the download in flight. A cancelled caller stops waiting with `CancellationError`,
    /// while the download goes on for the other callers.
    private func waitForTopicArticles(key: String) async throws -> [WMFRandomArticle] {
        let waiterID = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                warmedTopicWaiters[key]?.append(TopicWaiter(id: waiterID, continuation: continuation))
            }
        } onCancel: {
            Task { await self.cancelTopicWaiter(key: key, id: waiterID) }
        }
    }

    private func cancelTopicWaiter(key: String, id: UUID) {
        guard var waiters = warmedTopicWaiters[key], let index = waiters.firstIndex(where: { $0.id == id }) else {
            return
        }
        let waiter = waiters.remove(at: index)
        warmedTopicWaiters[key] = waiters
        waiter.continuation.resume(throwing: CancellationError())
    }

    private func resumeWarmedTopicWaiters(key: String, with result: Result<[WMFRandomArticle], Error>) {
        let waiters = warmedTopicWaiters[key] ?? []
        warmedTopicWaiters[key] = nil
        for waiter in waiters {
            waiter.continuation.resume(with: result)
        }
    }

    private func warmedOrFetchedRelatedPages(title: String, project: WMFProject) async throws -> [WMFRelatedPagesDataController.WMFRelatedPage] {
        let key = "\(title).\(project.id)"
        if let warmed = warmedRelatedPages[key], Date().timeIntervalSince(warmed.date) < Self.warmedArticlesLifetime {
            return warmed.pages
        }

        if warmedRelatedWaiters[key] != nil {
            return try await withCheckedThrowingContinuation { continuation in
                warmedRelatedWaiters[key]?.append(continuation)
            }
        }

        warmedRelatedWaiters[key] = []
        do {
            let pages = try await relatedPagesDataController.fetchRelatedPages(title: title, project: project)
            warmedRelatedPages[key] = WarmedRelatedPages(date: Date(), pages: pages)
            resumeWarmedRelatedWaiters(key: key, with: .success(pages))
            return pages
        } catch {
            resumeWarmedRelatedWaiters(key: key, with: .failure(error))
            throw error
        }
    }

    private func resumeWarmedRelatedWaiters(key: String, with result: Result<[WMFRelatedPagesDataController.WMFRelatedPage], Error>) {
        let waiters = warmedRelatedWaiters[key] ?? []
        warmedRelatedWaiters[key] = nil
        for waiter in waiters {
            waiter.resume(with: result)
        }
    }

    // MARK: - Public API

    public func fetchForYou(project: WMFProject, policy: WMFForYouFetchPolicy = .cached) async throws -> WMFForYouResponse {
        guard WMFDataEnvironment.current.coreDataStore != nil else {
            throw WMFDataControllerError.coreDataStoreUnavailable
        }

        if policy == .cached, let cached = cachedForYouResponse(for: project) {
            // The cached feed never waits for the network. When today has no random article
            // yet, the feed shows without one, and `forYouRandomArticleDidLoad` tells the feed
            // when the article is there.
            return cached.replacingRandomArticle(todaysRandomArticleOrStartFetch(project: project))
        }

        let clock = ContinuousClock()
        let start = clock.now

        let excluded = await excludedSuggestionTitles(project: project)

        async let interestTopicRandomArticles = fetchForYouInterestTopicRandomArticles(project: project, excluding: excluded)
        async let interestPageRelatedArticles = fetchForYouInterestPageRelatedArticles(project: project, excluding: excluded)
        async let becauseYouReadArticles = fetchForYouBecauseYouReadArticles(project: project, excluding: excluded)
        async let continueReading = fetchForYouContinueReading(project: project)
        // A hard refresh while the reader has the module hidden for today keeps today's article:
        // a new one would not show.
        let replacesRandomArticle = policy == .hardRefresh && isForYouRandomVisible()
        async let randomArticle = fetchForYouRandomArticle(project: project, replacingToday: replacesRandomArticle)
        var response = try await WMFForYouResponse(
            interestTopicRandomArticles: interestTopicRandomArticles,
            interestPageRelatedArticles: interestPageRelatedArticles,
            becauseYouReadArticles: becauseYouReadArticles,
            continueReadingArticles: continueReading,
            randomArticle: randomArticle
        )
        response = await addingVariantTitles(to: response, project: project)
        response.networkLatency = clock.now - start
        // The random article is not encoded with the response: it has its own cache. A hard
        // refresh stores its new article only here, after the whole feed loaded: when the refresh
        // fails or is cancelled, the reader keeps the feed on screen, so today's article must stay
        // the one that feed shows.
        //
        // A cancelled fetch stores nothing. The caller no longer wants this feed, and it can be
        // out of date: an interests change cancels the load and removes the stored feed, so a
        // write here would bring back the feed of the old interests for the rest of the day.
        guard !Task.isCancelled else { return response }
        cacheForYouResponse(response, for: project)
        if replacesRandomArticle, let newRandomArticle = response.randomArticle {
            cacheRandomArticle(newRandomArticle, for: project)
        }
        return response
    }

    /// A failed lookup leaves the canonical titles, so the feed still shows.
    private func addingVariantTitles(to response: WMFForYouResponse, project: WMFProject) async -> WMFForYouResponse {
        guard project.languageVariantCode != nil else { return response }
        let titles = response.allArticles.filter { $0.displayTitle == nil }.map(\.title)
        guard !titles.isEmpty,
              let variantTitles = try? await variantTitlesDataController.fetchVariantTitles(titles: titles, project: project),
              !variantTitles.isEmpty else {
            return response
        }
        return response.withVariantTitles(variantTitles)
    }

    /// The titles that must never be a suggestion: the articles of the user, and the articles they saw.
    private func excludedSuggestionTitles(project: WMFProject) async -> Set<String> {
        var titles: Set<String> = []

        if let pageInterestDataController,
           let interests = try? await pageInterestDataController.fetchPageInterests(project: project) {
            titles.formUnion(interests.map { $0.title.normalizedForDisplay })
        }

        // A new article is better than an article that the user saw in the last days.
        titles.formUnion(seenArticleTitles(project: project))

        return titles
    }

    /// Puts the articles that the app can suggest first, so that a module never becomes empty.
    private nonisolated func candidatesPreferringNotExcluded(_ articles: [WMFRelatedPagesDataController.WMFRelatedPage], excluding excluded: Set<String>) -> [WMFRelatedPagesDataController.WMFRelatedPage] {
        let allowed = articles.filter { !excluded.contains($0.title.normalizedForDisplay) }
        let rest = articles.filter { excluded.contains($0.title.normalizedForDisplay) }

        return allowed.shuffled() + rest.shuffled()
    }

    private func fetchForYouInterestTopicRandomArticles(project: WMFProject, excluding excluded: Set<String>) async throws -> [WMFForYouInterestTopicRandomArticles] {
        let topics = dailyTopicSeeds(from: interestTopics(), project: project)
        guard !topics.isEmpty else { return [] }

        return try await withThrowingTaskGroup(of: WMFForYouInterestTopicRandomArticles.self) { group in
            for topic in topics {
                group.addTask {
                    let articles = try await self.warmedOrFetchedTopicArticles(for: topic, project: project)
                    let allowed = articles.filter { !excluded.contains($0.title.normalizedForDisplay) }
                    // The topic search gives a new random group each time, thus this is only a safety net.
                    let candidates = allowed.count >= 4 ? allowed : articles
                    let mapped = await self.assignCardSlots(candidates)
                        .map { WMFForYouArticle(title: $0.title, project: project, displayTitle: $0.variantDisplayTitle(languageVariantCode: project.languageVariantCode), description: $0.description, thumbnailURL: $0.thumbnail?.url) }
                    return WMFForYouInterestTopicRandomArticles(topic: topic, articles: mapped)
                }
            }
            var results: [WMFForYouInterestTopicRandomArticles] = []
            for try await item in group { results.append(item) }
            return results
        }
    }

    private func fetchForYouInterestPageRelatedArticles(project: WMFProject, excluding excluded: Set<String>) async throws -> [WMFForYouInterestPageRelatedArticles] {
        guard let pageInterestDataController else { return [] }
        let interests = try await pageInterestDataController.fetchPageInterests(project: project)
        let selected = dailyPageInterestSeeds(interests, project: project)
        guard !selected.isEmpty else { return [] }

        return try await withThrowingTaskGroup(of: WMFForYouInterestPageRelatedArticles.self) { group in
            for interest in selected {
                group.addTask {
                    let related = try await self.warmedOrFetchedRelatedPages(title: interest.title, project: project)
                    let candidates = self.candidatesPreferringNotExcluded(related, excluding: excluded)
                    let slotted = await self.assignCardSlots(Array(candidates.prefix(8)))
                    let mapped = slotted.map { WMFForYouArticle(title: $0.title, project: project, displayTitle: $0.displayTitle, description: $0.description, thumbnailURL: $0.thumbnailURL) }
                    return WMFForYouInterestPageRelatedArticles(pageInterest: WMFForYouArticle(title: interest.title, project: project), articles: mapped)
                }
            }
            var results: [WMFForYouInterestPageRelatedArticles] = []
            for try await item in group { results.append(item) }
            return results
        }
    }
    
    private func assignCardSlots(_ articles: [WMFRelatedPagesDataController.WMFRelatedPage]) -> [WMFRelatedPagesDataController.WMFRelatedPage] {
        let withThumbnail = articles.filter { $0.thumbnailURL != nil }
        let withoutThumbnail = articles.filter { $0.thumbnailURL == nil }

        var imageQueue = withThumbnail.makeIterator()
        var textQueue = withoutThumbnail.makeIterator()

        func next(preferImage: Bool) -> WMFRelatedPagesDataController.WMFRelatedPage? {
            preferImage ? (imageQueue.next() ?? textQueue.next())
                        : (textQueue.next() ?? imageQueue.next())
        }

        return [
            next(preferImage: true),
            next(preferImage: true),
            next(preferImage: false),
            next(preferImage: true)
        ].compactMap { $0 }
    }
    
    private func assignCardSlots(_ articles: [WMFRandomArticle]) -> [WMFRandomArticle] {
        let withThumbnail = articles.filter { $0.thumbnail != nil }
            .sorted { ($0.index ?? Int.max) < ($1.index ?? Int.max) }
        let withoutThumbnail = articles.filter { $0.thumbnail == nil }
            .sorted { ($0.index ?? Int.max) < ($1.index ?? Int.max) }

        // Slot layout: 0 = image, 1 = image, 2 = text, 3 = image
        var imageQueue = withThumbnail.makeIterator()
        var textQueue = withoutThumbnail.makeIterator()

        func next(preferImage: Bool) -> WMFRandomArticle? {
            if preferImage {
                return imageQueue.next() ?? textQueue.next()
            } else {
                return textQueue.next() ?? imageQueue.next()
            }
        }

        return [
            next(preferImage: true),   // slot 0 — image
            next(preferImage: true),   // slot 1 — image
            next(preferImage: false),  // slot 2 — text
            next(preferImage: true)   // slot 3 — image
        ].compactMap { $0 }
    }

    private func fetchForYouBecauseYouReadArticles(project: WMFProject, excluding excluded: Set<String>) async throws -> WMFForYouBecauseYouReadArticles? {
        guard let pageViewsDataController else { return nil }
        // T427675:  Ensure freshness: instead of just taking the last article read, for every new explore day, take all articles that were read for 1+ minutes in the last month and randomly pick one as the seed
        var pages = try await pageViewsDataController.fetchRecentlyReadPages(project: project, minimumSeconds: 60, mainNamespaceOnly: true)
        if pages.isEmpty {
            pages = try await pageViewsDataController.fetchRecentlyReadPages(project: project, minimumSeconds: 10, mainNamespaceOnly: true)
        }
        guard let recentlyRead = pages.randomElement() else { return nil }
        let related = try await relatedPagesDataController.fetchRelatedPages(title: recentlyRead.title, project: project)
        let candidates = candidatesPreferringNotExcluded(related, excluding: excluded)
        let slotted = assignCardSlots(Array(candidates.prefix(8)))
        let mapped = slotted.map { WMFForYouArticle(title: $0.title, project: project, displayTitle: $0.displayTitle, description: $0.description, thumbnailURL: $0.thumbnailURL) }
        return WMFForYouBecauseYouReadArticles(
            recentlyRead: WMFForYouArticle(title: recentlyRead.title, project: project),
            articles: mapped
        )
    }

    private func fetchForYouContinueReading(project: WMFProject) async throws -> WMFForYouContinueReading? {
        guard let pageViewsDataController else { return nil }
        let pages = try await pageViewsDataController.fetchRecentlyReadPages(project: project, minimumSeconds: 60, mainNamespaceOnly: true)
        let saved = try await savedArticlesDataController.fetchRecentlySavedArticles(limit: 3, project: project)
        let fromReadingList = saved.compactMap { item -> WMFForYouArticle? in
            guard let itemProject = WMFProject(id: item.page.projectID),
                  itemProject.languageCode == project.languageCode else { return nil }
            return WMFForYouArticle(title: item.page.title, project: itemProject)
        }
        if let seed = pages.randomElement() {
            return WMFForYouContinueReading(
                continueReadingArticle: WMFForYouArticle(title: seed.title, project: project),
                fromReadingListArticles: fromReadingList
            )
        } else {
            return WMFForYouContinueReading(
                continueReadingArticle: nil,
                fromReadingListArticles: fromReadingList
            )
        }
    }

    // MARK: - Places of interest

    /// How many nearby articles the module asks for. The daily selection picks from these.
    static let placesOfInterestCandidateLimit = 10
    /// Just under 10 km, the geosearch API's largest radius. From 10 km `searchNearby` switches to a
    /// full text search ranked by relevance; the geosearch gives the nearest articles, as on Android.
    static let placesOfInterestRadiusMeters: Double = 9_999
    /// How many cards the module shows. The feed takes them from the daily order, after it leaves
    /// out the articles that other modules show.
    public static let placesOfInterestCardCount = 4

    /// The Places of interest module for the feed, or nil when it has nothing to show: there is a
    /// location but no article near it.
    ///
    /// As on Android, the module shows articles only when the reader allows location access and
    /// Places has a saved location. Otherwise it shows the prompt to open Places. The articles are
    /// near the last location in Places, not the device. Not part of `fetchForYou` and its daily
    /// cache, because that location can change at any time.
    ///
    /// - Parameter hasLocationPermission: True when the reader allows the app to use their
    ///   location. WMFData does not read it itself: the permission lives app-side.
    public func fetchPlacesOfInterest(project: WMFProject, hasLocationPermission: Bool, now: Date = Date()) async throws -> WMFForYouPlacesOfInterest? {
        guard hasLocationPermission, let location = await placesLocationDataController.lastLocation() else {
            return .needsLocation
        }

        let nearby = try await articleSearchDataController.searchNearby(
            project: project,
            latitude: location.latitude,
            longitude: location.longitude,
            radius: Self.placesOfInterestRadiusMeters,
            limit: Self.placesOfInterestCandidateLimit
        )

        let places = Self.dailyPlaces(from: nearby, near: location, project: project, now: now)
        guard !places.isEmpty else { return nil }
        return .places(places)
    }

    /// Rotates the nearby articles once a day: they come back in a daily order, from the same stable
    /// hash as the daily interest seeds. A day keeps its order however often the feed reloads.
    /// All the candidates come back, not only `placesOfInterestCardCount`: the feed leaves out the
    /// articles that other modules show, then takes the first cards and puts them nearest first.
    /// Internal for tests.
    nonisolated static func dailyPlaces(from nearby: [WMFArticleSearchResult], near location: WMFLocationCoordinate, project: WMFProject, now: Date) -> [WMFForYouPlace] {
        var seenTitles: Set<String> = []
        let unique = nearby.compactMap { result -> (result: WMFArticleSearchResult, coordinate: WMFLocationCoordinate)? in
            guard let coordinate = result.coordinate, seenTitles.insert(result.title).inserted else { return nil }
            return (result, WMFLocationCoordinate(latitude: coordinate.latitude, longitude: coordinate.longitude))
        }

        return dailySeedOrder(unique, project: project, now: now, key: { $0.result.title })
            .map { result, coordinate in
                WMFForYouPlace(
                    article: WMFForYouArticle(title: result.title, project: project, description: result.description, thumbnailURL: result.thumbnail?.url),
                    distanceMeters: location.distance(to: coordinate)
                )
            }
    }

    // MARK: - Random article

    private struct RandomArticleFetch {
        let id: UUID
        let task: Task<WMFForYouArticle?, Never>
        /// True when a load of the cached feed went on without the article. The feed on screen
        /// then has no random card, so it must hear when the article is cached.
        var notifiesWhenCached: Bool
    }

    /// The fetch of a new random article per project, while one runs. A second caller waits for it
    /// rather than fetching another article, so that every caller gets the article of the day.
    private var randomArticleFetches: [WMFProject: RandomArticleFetch] = [:]

    /// The article of the Random article module. It replaces `WMFRandomContentSource` (WMF
    /// Framework), which kept one random article per day for the Explore feed: like it, this keeps
    /// one article per project per day, and asks for a new one only on a new day or a hard refresh.
    ///
    /// This cache is the only copy of the article. The For You response does not store it, because
    /// reading an article throws the response away (see `invalidateForYouCache`), and the Shuffle
    /// button opens the randomizer, which reads articles: the reader must still find the article
    /// they left when they come back to the feed.
    ///
    /// - Parameter replacingToday: True for a hard refresh, which asks for a new article. When that
    ///   fetch fails, the reader keeps today's article. This call does not store the new article:
    ///   `fetchForYou` does, after the whole refresh succeeds.
    /// - Returns: nil when the module is off in settings, or when there is no article for today and
    ///   the fetch fails. The rest of the feed must not fail because of this module.
    private func fetchForYouRandomArticle(project: WMFProject, replacingToday: Bool) async -> WMFForYouArticle? {
        guard areNewForYouModulesAvailable(), forYouRandomIsOn() else { return nil }

        let todaysArticle = cachedRandomArticle(for: project)
        if !replacingToday {
            if let todaysArticle { return todaysArticle }
            if let running = randomArticleFetches[project] { return await running.task.value }
        }

        let task = startRandomArticleFetch(project: project, replacingToday: replacingToday, notifiesWhenCached: false)
        return await task.value ?? todaysArticle
    }

    /// For a load of the cached feed, which must not wait for the network: today's article when
    /// it is cached. Otherwise nil, and a fetch runs that posts `forYouRandomArticleDidLoad` when
    /// it caches the article.
    private func todaysRandomArticleOrStartFetch(project: WMFProject) -> WMFForYouArticle? {
        guard areNewForYouModulesAvailable(), forYouRandomIsOn() else { return nil }
        if let todaysArticle = cachedRandomArticle(for: project) { return todaysArticle }

        if randomArticleFetches[project] != nil {
            randomArticleFetches[project]?.notifiesWhenCached = true
        } else {
            startRandomArticleFetch(project: project, replacingToday: false, notifiesWhenCached: true)
        }
        return nil
    }

    /// An unstructured task, because callers share it: one caller that is cancelled must not
    /// cancel the fetch for the others. It is one small request. A task that fetches the first
    /// article of the day caches it itself, so that the article is kept when no caller waits.
    @discardableResult
    private func startRandomArticleFetch(project: WMFProject, replacingToday: Bool, notifiesWhenCached: Bool) -> Task<WMFForYouArticle?, Never> {
        let randomDataController = WMFRandomDataController(basicService: basicService)
        let id = UUID()
        let task = Task { () -> WMFForYouArticle? in
            var article: WMFForYouArticle?
            if let summary = try? await randomDataController.fetchRandomArticleSummary(project: project),
               let title = summary.title, !title.isEmpty {
                article = WMFForYouArticle(title: title, project: project, displayTitle: summary.displayTitle, description: summary.description, thumbnailURL: summary.thumbnailURL)
            }
            let notifies = await self.didFinishRandomArticleFetch(id: id, project: project, article: replacingToday ? nil : article)
            if notifies {
                // On the main actor, because the view model that listens is main actor isolated.
                await MainActor.run {
                    NotificationCenter.default.post(name: WMFNSNotification.forYouRandomArticleDidLoad, object: nil)
                }
            }
            return article
        }
        randomArticleFetches[project] = RandomArticleFetch(id: id, task: task, notifiesWhenCached: notifiesWhenCached)
        return task
    }

    /// - Parameter article: The article to cache, or nil to cache nothing.
    /// - Returns: True when the article is cached and a feed waits to hear about it.
    private func didFinishRandomArticleFetch(id: UUID, project: WMFProject, article: WMFForYouArticle?) -> Bool {
        // A newer hard refresh that started during the fetch owns the cache.
        guard let fetch = randomArticleFetches[project], fetch.id == id else { return false }
        randomArticleFetches[project] = nil
        guard let article else { return false }
        cacheRandomArticle(article, for: project)
        return fetch.notifiesWhenCached
    }

    private func randomArticleCacheKey(for project: WMFProject) -> String {
        "home.forYou.random.\(project.id)"
    }

    private func cachedRandomArticle(for project: WMFProject) -> WMFForYouArticle? {
        guard let store = WMFDataEnvironment.current.sharedCacheStore,
              let entry: WMFHomeRandomArticleCacheEntry = try? store.load(key: randomArticleCacheKey(for: project)),
              Calendar.current.isDateInToday(entry.date) else { return nil }
        return entry.article
    }

    private func cacheRandomArticle(_ article: WMFForYouArticle, for project: WMFProject) {
        guard let store = WMFDataEnvironment.current.sharedCacheStore else { return }
        let entry = WMFHomeRandomArticleCacheEntry(date: Date(), article: article)
        try? store.save(key: randomArticleCacheKey(for: project), value: entry)
    }

    // MARK: - Fetching articles by topic

    /// Fetches random articles for display when no interest topics have been selected.
    public func fetchRandomArticles(project: WMFProject) async throws -> [WMFRandomArticle] {
        return try await WMFRandomDataController(basicService: basicService).fetchRandomArticles(project: project)
    }

    /// Fetches articles matching a specific interest topic, reading from the warm cache when available.
    public func fetchArticles(for topic: WMFArticleTopic, project: WMFProject) async throws -> [WMFRandomArticle] {
        return try await warmedOrFetchedTopicArticles(for: topic, project: project)
    }

    private func fetchArticlesFromNetwork(for topic: WMFArticleTopic, project: WMFProject) async throws -> [WMFRandomArticle] {
        let topicID = topic.rawValue
        guard let service = basicService else {
            throw WMFDataControllerError.basicServiceUnavailable
        }

        guard case .wikipedia = project else {
            throw WMFDataControllerError.unsupportedProject
        }

        guard let url = URL.mediaWikiAPIURL(project: project) else {
            throw WMFDataControllerError.failureCreatingRequestURL
        }

        let parameters: [String: Any] = [
            "format": "json",
            "formatversion": "2",
            "errorformat": "html",
            "errorsuselocal": "1",
            "action": "query",
            "generator": "search",
            "redirects": "",
            "converttitles": "",
            "prop": "description|pageimages|pageprops|info|extracts",
            "ppprop": "mainpage|disambiguation",
            "exchars": "500",
            "exintro": "1",
            "explaintext": "1",
            "piprop": "thumbnail",
            "pilicense": "any",
            "gsrnamespace": "0",
            "inprop": "varianttitles|displaytitle",
            "pithumbsize": "330",
            "gsrsearch": "articletopic:\(topicID)^95",
            "gsrlimit": "20",
            "gsrqiprofile": "classic_noboostlinks",
            "gsrsort": "random"
        ]

        let request = WMFBasicServiceRequest(url: url, method: .GET, languageVariantCode: project.languageVariantCode, parameters: parameters, acceptType: .json)

        // A cancelled caller stops the request, so a run with a time budget ends on time.
        try Task.checkCancellation()
        let cancellation = WMFRequestCancellation()
        let response: WMFTopicArticlesAPIResponse = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let task = service.performCancellableDecodableGET(request: request) { (result: Result<WMFTopicArticlesAPIResponse, Error>) in
                    continuation.resume(with: result)
                }
                cancellation.setTask(task)
            }
        } onCancel: {
            cancellation.cancel()
        }
        // A disambiguation page and the main page are not good content for a suggestion.
        return (response.query?.pages ?? []).filter { page in
            return page.pageprops?.disambiguation == nil && page.pageprops?.mainpage == nil
        }
    }

    // MARK: - Community

    /// The Community feed of one project on one day. Pass nothing for today.
    ///
    /// The controller keeps no position in the feed: the caller asks for the day it needs, such
    /// as the day before the oldest day on screen. So any caller can fetch any day in any order
    /// without an effect on the others.
    ///
    /// Today's page comes from memory or disk. An earlier day comes from memory only when it was
    /// fetched after that day: a copy from the day itself can be partial, so it is fetched again.
    /// `forceFetch` skips both and asks the network.
    @discardableResult
    public func fetchCommunity(project: WMFProject, day: WMFFeedDay = .today(), forceFetch: Bool = false) async throws -> WMFCommunityResponse {
        let key = CommunityKey(project: project, day: day)
        let today = WMFFeedDay.today()

        if !forceFetch {
            if let cached = communityDays[key], cached.isUsable(for: day, today: today) {
                return cached.response
            }
            if day == today, let stored = storedCommunityFirstPage(for: project), stored.response.day == day {
                remember(stored.response, for: key, fetchedOn: WMFFeedDay(date: stored.date))
                return stored.response
            }
            if let running = communityRequests[key] {
                return try await running.value
            }
        }

        let request = Task { try await self.requestCommunity(project: project, day: day) }
        communityRequests[key] = request
        defer {
            if communityRequests[key] == request {
                communityRequests[key] = nil
            }
        }

        let response = try await request.value
        remember(response, for: key, fetchedOn: today)
        if day == .today() {
            storeCommunityFirstPage(response, for: project)
        }
        return response
    }

    /// The newest first page on disk for the project, from any earlier day too. The Home feed
    /// shows it before it asks the network for today, so the feed never opens empty when a
    /// reader has opened it before, also offline. Nil on the first launch. Throws when the stored
    /// page cannot be read, for example after a change to its format.
    public func lastStoredCommunity(project: WMFProject) async throws -> WMFCommunityResponse? {
        guard let store = WMFDataEnvironment.current.sharedCacheStore else { return nil }
        let entry: WMFHomeCommunityFirstPageCacheEntry? = try store.load(key: Self.communityCacheKey(for: project))
        return entry?.response
    }

    private func requestCommunity(project: WMFProject, day: WMFFeedDay) async throws -> WMFCommunityResponse {
        async let feedResponse = feedDataController.fetchFeed(project: project, date: day.date)
        async let onThisDay = try? onThisDayDataController.fetchOnThisDay(project: project, month: day.month, day: day.day)
        return try await WMFCommunityResponse(date: day.date, feedResponse: feedResponse, onThisDay: onThisDay)
    }

    private func remember(_ response: WMFCommunityResponse, for key: CommunityKey, fetchedOn: WMFFeedDay) {
        communityDays[key] = CommunityDay(response: response, fetchedOn: fetchedOn)
        guard communityDays.count > Self.maxCommunityDaysInMemory,
              let oldest = communityDays.keys.min(by: { $0.day < $1.day }) else { return }
        communityDays[oldest] = nil
    }

    // MARK: - Private

    private nonisolated func forYouCacheKey(for project: WMFProject) -> String {
        "home.forYou.\(project.id)"
    }

    /// Removes the For You feed and the Community first page that are stored on disk for this
    /// project. The next load of each feed then fetches again.
    public nonisolated func removeStoredFeeds(project: WMFProject) {
        guard let store = WMFDataEnvironment.current.sharedCacheStore else { return }
        try? store.remove(key: forYouCacheKey(for: project))
        try? store.remove(key: Self.communityCacheKey(for: project))
    }

    /// Removes only the For You feed that is stored on disk for this project. The Community page
    /// stays.
    public nonisolated func removeStoredForYouFeed(project: WMFProject) {
        guard let store = WMFDataEnvironment.current.sharedCacheStore else { return }
        try? store.remove(key: forYouCacheKey(for: project))
    }

    /// Internal for tests, which store an earlier day to open the feed with.
    nonisolated static func communityCacheKey(for project: WMFProject) -> String {
        "home.community.\(project.id)"
    }

    private func cachedForYouResponse(for project: WMFProject) -> WMFForYouResponse? {
        guard let store = WMFDataEnvironment.current.sharedCacheStore,
              let entry: WMFHomeForYouCacheEntry = try? store.load(key: forYouCacheKey(for: project)),
              Calendar.current.isDateInToday(entry.date) else { return nil }
        return entry.response
    }

    private func cacheForYouResponse(_ response: WMFForYouResponse, for project: WMFProject) {
        guard let store = WMFDataEnvironment.current.sharedCacheStore else { return }
        let entry = WMFHomeForYouCacheEntry(date: Date(), response: response)
        try? store.save(key: forYouCacheKey(for: project), value: entry)
    }

    private func storedCommunityFirstPage(for project: WMFProject) -> WMFHomeCommunityFirstPageCacheEntry? {
        guard let store = WMFDataEnvironment.current.sharedCacheStore else { return nil }
        return try? store.load(key: Self.communityCacheKey(for: project))
    }

    private func storeCommunityFirstPage(_ response: WMFCommunityResponse, for project: WMFProject) {
        guard let store = WMFDataEnvironment.current.sharedCacheStore else { return }
        let entry = WMFHomeCommunityFirstPageCacheEntry(date: Date(), response: response)
        try? store.save(key: Self.communityCacheKey(for: project), value: entry)
    }
}

// MARK: - See first preference

/// The content type the Home feed opens on, chosen during app onboarding.
public enum WMFHomeFeedSeeFirst: String, Codable, Sendable {
    case community
    case personalized
}

// MARK: - Community response model

public struct WMFCommunityResponse: Codable, Sendable {
    public let date: Date
    public let feedResponse: WMFFeedAPIResponse
    public let onThisDay: WMFOnThisDayResponse?

    /// The day of this feed. Responses saved before `WMFFeedDay` hold the time of the fetch as
    /// `date`, which gives the same day.
    public var day: WMFFeedDay { WMFFeedDay(date: date) }
}

// MARK: - For You response models

public struct WMFForYouArticle: Codable, Sendable {
    public let title: String
    public let project: WMFProject

    /// Can contain HTML. Nil when the source had none, and in responses cached before it existed.
    public let displayTitle: String?

    /// The description and the thumbnail from the search response that suggested the article.
    /// The response carries them anyway, so callers can show a card without a summary fetch.
    /// They are nil for articles from local sources, and in responses cached before these
    /// fields existed.
    public let description: String?
    public let thumbnailURL: URL?

    public init(title: String, project: WMFProject, displayTitle: String? = nil, description: String? = nil, thumbnailURL: URL? = nil) {
        self.title = title
        self.project = project
        self.displayTitle = displayTitle
        self.description = description
        self.thumbnailURL = thumbnailURL
    }

    /// An article that has a display title keeps it.
    func withVariantTitle(from variantTitles: [String: String]) -> WMFForYouArticle {
        guard displayTitle == nil, let variantTitle = variantTitles[title.normalizedForDisplay] else { return self }
        return WMFForYouArticle(title: title, project: project, displayTitle: variantTitle, description: description, thumbnailURL: thumbnailURL)
    }
}

public struct WMFForYouInterestTopicRandomArticles: Codable, Sendable {
    public let topic: WMFArticleTopic
    public let articles: [WMFForYouArticle]
}

public struct WMFForYouInterestPageRelatedArticles: Codable, Sendable {
    public let pageInterest: WMFForYouArticle
    public let articles: [WMFForYouArticle]
}

public struct WMFForYouBecauseYouReadArticles: Codable, Sendable {
    public let recentlyRead: WMFForYouArticle
    public let articles: [WMFForYouArticle]
}

public struct WMFForYouContinueReading: Codable, Sendable {
    public let continueReadingArticle: WMFForYouArticle?
    public let fromReadingListArticles: [WMFForYouArticle]
}

public struct WMFForYouResponse: Codable, Sendable {
    public let interestTopicRandomArticles: [WMFForYouInterestTopicRandomArticles]
    public let interestPageRelatedArticles: [WMFForYouInterestPageRelatedArticles]
    public let becauseYouReadArticles: WMFForYouBecauseYouReadArticles?
    public let continueReadingArticles: WMFForYouContinueReading?

    /// The article of the Random article module. It is not encoded with the rest of the response:
    /// the article has its own daily cache, which outlives the response.
    public let randomArticle: WMFForYouArticle?

    /// How long the network fetch of the feed took, from its start until every module was in.
    /// Nil when the response came from today's cache: it is not encoded, so a cached response
    /// never repeats the latency of the fetch that stored it.
    public internal(set) var networkLatency: Duration? = nil

    private enum CodingKeys: String, CodingKey {
        case interestTopicRandomArticles
        case interestPageRelatedArticles
        case becauseYouReadArticles
        case continueReadingArticles
    }

    init(
        interestTopicRandomArticles: [WMFForYouInterestTopicRandomArticles],
        interestPageRelatedArticles: [WMFForYouInterestPageRelatedArticles],
        becauseYouReadArticles: WMFForYouBecauseYouReadArticles?,
        continueReadingArticles: WMFForYouContinueReading?,
        randomArticle: WMFForYouArticle? = nil
    ) {
        self.interestTopicRandomArticles = interestTopicRandomArticles
        self.interestPageRelatedArticles = interestPageRelatedArticles
        self.becauseYouReadArticles = becauseYouReadArticles
        self.continueReadingArticles = continueReadingArticles
        self.randomArticle = randomArticle
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        interestTopicRandomArticles = try container.decode([WMFForYouInterestTopicRandomArticles].self, forKey: .interestTopicRandomArticles)
        interestPageRelatedArticles = try container.decode([WMFForYouInterestPageRelatedArticles].self, forKey: .interestPageRelatedArticles)
        becauseYouReadArticles = try container.decodeIfPresent(WMFForYouBecauseYouReadArticles.self, forKey: .becauseYouReadArticles)
        continueReadingArticles = try container.decodeIfPresent(WMFForYouContinueReading.self, forKey: .continueReadingArticles)
        randomArticle = nil
    }

    var allArticles: [WMFForYouArticle] {
        var articles = interestTopicRandomArticles.flatMap(\.articles)
        for group in interestPageRelatedArticles {
            articles.append(group.pageInterest)
            articles.append(contentsOf: group.articles)
        }
        if let becauseYouReadArticles {
            articles.append(becauseYouReadArticles.recentlyRead)
            articles.append(contentsOf: becauseYouReadArticles.articles)
        }
        if let continueReadingArticles {
            articles.append(contentsOf: continueReadingArticles.continueReadingArticle.map { [$0] } ?? [])
            articles.append(contentsOf: continueReadingArticles.fromReadingListArticles)
        }
        if let randomArticle {
            articles.append(randomArticle)
        }
        return articles
    }

    func withVariantTitles(_ variantTitles: [String: String]) -> WMFForYouResponse {
        var response = WMFForYouResponse(
            interestTopicRandomArticles: interestTopicRandomArticles.map {
                WMFForYouInterestTopicRandomArticles(topic: $0.topic, articles: $0.articles.map { $0.withVariantTitle(from: variantTitles) })
            },
            interestPageRelatedArticles: interestPageRelatedArticles.map {
                WMFForYouInterestPageRelatedArticles(
                    pageInterest: $0.pageInterest.withVariantTitle(from: variantTitles),
                    articles: $0.articles.map { $0.withVariantTitle(from: variantTitles) }
                )
            },
            becauseYouReadArticles: becauseYouReadArticles.map {
                WMFForYouBecauseYouReadArticles(
                    recentlyRead: $0.recentlyRead.withVariantTitle(from: variantTitles),
                    articles: $0.articles.map { $0.withVariantTitle(from: variantTitles) }
                )
            },
            continueReadingArticles: continueReadingArticles.map {
                WMFForYouContinueReading(
                    continueReadingArticle: $0.continueReadingArticle?.withVariantTitle(from: variantTitles),
                    fromReadingListArticles: $0.fromReadingListArticles.map { $0.withVariantTitle(from: variantTitles) }
                )
            },
            randomArticle: randomArticle?.withVariantTitle(from: variantTitles)
        )
        response.networkLatency = networkLatency
        return response
    }

    func replacingRandomArticle(_ randomArticle: WMFForYouArticle?) -> WMFForYouResponse {
        WMFForYouResponse(
            interestTopicRandomArticles: interestTopicRandomArticles,
            interestPageRelatedArticles: interestPageRelatedArticles,
            becauseYouReadArticles: becauseYouReadArticles,
            continueReadingArticles: continueReadingArticles,
            randomArticle: randomArticle
        )
    }
}

/// The card of the For You Games module.
public struct WMFForYouGamesTeaser: Sendable {
    public let project: WMFProject
    /// The day of the game, as `yyyy-MM-dd`.
    public let dailyGameDate: String
    public let optionA: WMFWhichCameFirstEvent
    public let optionB: WMFWhichCameFirstEvent
    public let state: WMFDailyGameContentPreview.GameState

    public init(project: WMFProject, dailyGameDate: String, optionA: WMFWhichCameFirstEvent, optionB: WMFWhichCameFirstEvent, state: WMFDailyGameContentPreview.GameState) {
        self.project = project
        self.dailyGameDate = dailyGameDate
        self.optionA = optionA
        self.optionB = optionB
        self.state = state
    }
}

/// How `WMFHomeDataController.fetchForYou` gets the For You feed.
public enum WMFForYouFetchPolicy: Sendable {
    /// Today's cached response, when there is one. Otherwise it fetches, like `rebuild`.
    case cached
    /// Fetches the personalized modules again, but keeps the random article of the day. For a
    /// rebuild that the reader did not ask for, such as an interest change.
    case rebuild
    /// Pull to refresh: fetches every module again, and gives the Random article module a new
    /// article.
    case hardRefresh
}

public struct WMFForYouPlace: Sendable {
    public let article: WMFForYouArticle
    /// From the last location in Places, not from the device.
    public let distanceMeters: Double

    public init(article: WMFForYouArticle, distanceMeters: Double) {
        self.article = article
        self.distanceMeters = distanceMeters
    }
}

public enum WMFForYouPlacesOfInterest: Sendable {
    /// The reader does not allow location access, or Places has no saved location yet.
    case needsLocation
    /// The nearby articles in today's order, up to `placesOfInterestCandidateLimit`. The module
    /// shows the first ones that no other module shows. Never empty.
    case places([WMFForYouPlace])
}

// MARK: - Cache entry models

private struct WMFHomeForYouCacheEntry: Codable {
    let date: Date
    let response: WMFForYouResponse
}

private struct WMFHomeRandomArticleCacheEntry: Codable {
    let date: Date
    let article: WMFForYouArticle
}

/// Internal for tests, which store an earlier day to open the feed with.
struct WMFHomeCommunityFirstPageCacheEntry: Codable {
    let date: Date
    let response: WMFCommunityResponse
}

// MARK: - Topic articles response models

struct WMFTopicArticlesAPIResponse: Decodable {
    let query: WMFTopicArticlesQuery?
}

struct WMFTopicArticlesQuery: Decodable {
    let pages: [WMFRandomArticle]?
}
