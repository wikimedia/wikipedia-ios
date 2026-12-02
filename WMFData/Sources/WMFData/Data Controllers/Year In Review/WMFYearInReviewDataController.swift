import Foundation
import UIKit
import CoreData

@preconcurrency
@objc public class WMFYearInReviewDataController: NSObject, @unchecked Sendable {

    public enum CustomError: Error {
        case missingExperimentsDataController
        case unexpectedAssignment
        case alreadyAssignedExperiment
        case notQualifiedForExperiment
        case missingPrimaryAppLanguage
        case missingUserDefaultsStore
    }

    public let coreDataStore: WMFCoreDataStore
    private let userDefaultsStore: WMFKeyValueStore?
    private let developerSettingsDataController: WMFDeveloperSettingsDataControlling
    private let experimentsDataController: WMFExperimentsDataController?
    private let appStoreBuildNumber: Int?

    @objc public static let targetYear = 2026
    public static let appShareLink = "https://apps.apple.com/app/apple-store/id324715238?pt=208305&ct=yir_2026_share&mt=8"

    private let service = WMFDataEnvironment.current.mediaWikiService
    private var dataPopulationBackgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    
    /// Which entry point and announcement to show. Only the local reading history decides it.
    /// Use "data-rich" and "low-data" only for the entry points and the announcement.
    public enum YiRDataState: String, Sendable, CaseIterable {
        case dataRich = "data-rich"
        case lowData = "low-data"
    }

    /// Which slides to show after the reader taps Explore. Use "personalized" and "collective"
    /// only for the slides.
    public enum YiRSlidesExperience: String, Sendable {
        case personalized
        case collective
    }

    /// The slides that the developer settings force, regardless of the personalized data.
    public enum YiRForcedSlidesExperience: String, Sendable, CaseIterable {
        case personalized
        case collective
        /// The personalized slides, each in its empty version. Use it to check the empty states.
        case allEmptyStates = "all-empty-states"
    }

    @objc public static func dataControllerForObjectiveC() -> WMFYearInReviewDataController? {
        return try? WMFYearInReviewDataController()
    }

    public var config: WMFFeatureConfigResponse.Common.YearInReview? {
        let featureConfig = developerSettingsDataController.loadFeatureConfig()
        let remoteConfig = featureConfig?.common.yir(year: Self.targetYear)

        // TEMPORARY: while the developer force flag is on, use the remote entry, then the local copy.
        // The test wiki config has no `yirv3` entry, so a staging build uses the local copy. Builds
        // without the flag use only the remote entry, so the remote config still controls launch.
        if developerSettingsDataController.forceYiREntryPoint2026 {
            return remoteConfig ?? WMFYearInReviewLocalConfig.year2026
        }

        // Same rule as Android: without `yirMinAppVersion`, the App Store app does not show Year in Review.
        if let appStoreBuildNumber {
            let minAppVersion = featureConfig?.ios.yirMinAppVersion ?? Int.max
            guard appStoreBuildNumber >= minAppVersion else {
                return nil
            }
        }

        return remoteConfig
    }

    private static let appStoreBundleIdentifier = "org.wikimedia.wikipedia"

    /// Nil for all builds other than the App Store app. Alpha, Staging and Experimental builds count
    /// from different numbers, and local builds have build number 0, so `yirMinAppVersion` does not apply to them.
    public static func appStoreBuildNumber(bundle: Bundle = .main) -> Int? {
        guard bundle.bundleIdentifier == appStoreBundleIdentifier,
              let buildString = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
              let buildNumber = Int(buildString),
              buildNumber > 0 else {
            return nil
        }
        return buildNumber
    }

    public init(coreDataStore: WMFCoreDataStore? = WMFDataEnvironment.current.coreDataStore, userDefaultsStore: WMFKeyValueStore? = WMFDataEnvironment.current.userDefaultsStore, developerSettingsDataController: WMFDeveloperSettingsDataControlling = WMFDeveloperSettingsDataController.shared, experimentStore: WMFKeyValueStore? = WMFDataEnvironment.current.sharedCacheStore, appStoreBuildNumber: Int? = WMFYearInReviewDataController.appStoreBuildNumber()) throws {

        guard let coreDataStore else {
            throw WMFDataControllerError.coreDataStoreUnavailable
        }
        self.coreDataStore = coreDataStore
        self.userDefaultsStore = userDefaultsStore
        self.developerSettingsDataController = developerSettingsDataController
        self.appStoreBuildNumber = appStoreBuildNumber
        if let experimentStore {
            self.experimentsDataController = WMFExperimentsDataController(store: experimentStore)
        } else {
            self.experimentsDataController = nil
        }
    }

    // MARK: - Feature Announcement

    public var hasTappedActivityTabAfterYiRReady: Bool {
        get {
            return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.tappedActivityTabYIR.rawValue)) ?? false
        } set {
            try? userDefaultsStore?.save(key: WMFUserDefaultsKey.tappedActivityTabYIR.rawValue, value: newValue)
        }
    }
    
    // MARK: - Date Ranges

    /// The period for the contributor slide and for donor and editor rewards: December 1 of the
    /// previous year to December 1 of `year`, at 00:00 UTC. The end date is the first instant
    /// outside the period. This is set in the app, not in the remote config. Edits use
    /// `editCountDateRange(config:)` instead.
    public static func contributorDateRange(year: Int) -> DateInterval? {
        guard let start = utcDate(year: year - 1, month: 12, day: 1),
              let end = utcDate(year: year, month: 12, day: 1) else {
            return nil
        }
        return DateInterval(start: start, end: end)
    }

    /// The period for the edit count: `contribStartDate` to `contribEndDate` of the remote config, or
    /// `contributorDateRange(year:)` when the config does not have them. The monthly metrics API
    /// rounds the end down to the start of its month, so the end date is the first month not counted.
    public static func editCountDateRange(config: WMFFeatureConfigResponse.Common.YearInReview) -> DateInterval? {
        if let start = config.contribStartDate,
           let end = config.contribEndDate,
           start < end {
            return DateInterval(start: start, end: end)
        }
        return contributorDateRange(year: config.year)
    }

    private static func utcDate(year: Int, month: Int, day: Int) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        if let utc = TimeZone(secondsFromGMT: 0) {
            calendar.timeZone = utc
        }
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
    }

    // MARK: - Data State

    /// A reader is data rich when they read at least this number of articles in the data window.
    static let dataRichArticleThreshold = 3

    /// Which entry point and announcement to show. The developer settings override wins, but only
    /// when `forceYiREntryPoint2026` is on. Otherwise the number of articles read in the data window
    /// decides, with the same rule as the read count slide. Only local data is used: no slide
    /// eligibility and no API calls.
    public func fetchDataState(mainPageIdentifier: WMFMainPageIdentifying?) async throws -> YiRDataState {
        if let forcedDataState {
            return forcedDataState
        }

        guard let config,
              let startDate = config.dataStartDate,
              let endDate = config.dataEndDate else {
            return .lowData
        }

        let pageViewsDataController = try WMFPageViewsDataController(coreDataStore: coreDataStore)
        let mainPageTitles = try await YearInReviewMainPageTitles.lookUp(startDate: startDate, endDate: endDate, pageViewsDataController: pageViewsDataController, mainPageIdentifier: mainPageIdentifier)
        let readCount = try await YearInReviewReadCountSlideDataController.fetchReadCount(startDate: startDate, endDate: endDate, pageViewsDataController: pageViewsDataController, mainPageTitles: mainPageTitles)
        return readCount >= Self.dataRichArticleThreshold ? .dataRich : .lowData
    }

    private var forcedDataState: YiRDataState? {
        guard developerSettingsDataController.forceYiREntryPoint2026 else {
            return nil
        }
        return developerSettingsDataController.forceYiRDataState
    }

    // MARK: - Slides Experience

    /// A logged-in reader sees the personalized slides when at least this number of personalized
    /// slides have enough data to show their full version.
    static let personalizedEligibleSlideThreshold = 2

    /// Which slides to show. Call it after the reader taps Explore and after any log in. The
    /// developer settings override wins, but only when `forceYiREntryPoint2026` is on. A logged-out
    /// reader always sees the collective slides. Otherwise the slides in the stored report decide.
    /// Without a report, the reader sees the collective slides.
    @MainActor
    public func fetchSlidesExperience(isLoggedIn: Bool) throws -> YiRSlidesExperience {
        switch forcedSlidesExperience {
        case .personalized, .allEmptyStates:
            return .personalized
        case .collective:
            return .collective
        case nil:
            break
        }

        guard isLoggedIn,
              let report = try fetchYearInReviewReport(forYear: Self.targetYear) else {
            return .collective
        }
        return Self.eligibleSlideCount(for: report.slides) >= Self.personalizedEligibleSlideThreshold ? .personalized : .collective
    }

    /// True if the developer settings force the empty version of each personalized slide.
    public var forcesAllEmptyStates: Bool {
        forcedSlidesExperience == .allEmptyStates
    }

    private var forcedSlidesExperience: YiRForcedSlidesExperience? {
        guard developerSettingsDataController.forceYiREntryPoint2026 else {
            return nil
        }
        return developerSettingsDataController.forceYiRSlidesExperience
    }

    /// The number of slides that the report shows in their full version, not their empty version.
    /// The edit views and most-viewed articles slides show only after at least one edit in the
    /// period, the same rule as the app's editor slides. The most-viewed articles are not limited to
    /// the period, so without this a past editor could reach the personalized flow and see only
    /// empty slides.
    ///
    /// Whether the reader edited comes from `editCount(in:)`, the same rule as the app's slides. The
    /// edit count slide counts once when the reader edited, also when the count is only in the
    /// donate count slide.
    static func eligibleSlideCount(for slides: [WMFYearInReviewSlide]) -> Int {
        let hasEdits = ((try? editCount(in: slides)) ?? nil).map { $0 > 0 } ?? false
        let otherSlideCount = slides.reduce(0) { count, slide in
            guard slide.id != .editCount else {
                return count
            }
            let needsEdits = slide.id == .viewCount || slide.id == .mostViewedArticles
            guard hasEdits || !needsEdits else {
                return count
            }
            return count + fullSlideCount(for: slide)
        }
        return otherSlideCount + (hasEdits ? 1 : 0)
    }

    /// The edits in the contributor period, from the edit count slide, or else from the edit count
    /// in the donate count slide. `nil` when no slide has it, for example after a failed request.
    /// The slide count and the app's edit slides both read it here, so they agree on whether the
    /// reader edited.
    public static func editCount(in slides: [WMFYearInReviewSlide]) throws -> Int? {
        let decoder = JSONDecoder()
        if let data = slides.first(where: { $0.id == .editCount })?.data,
           let editCount = try decoder.decode(Int?.self, from: data) {
            return editCount
        }
        if let data = slides.first(where: { $0.id == .donateCount })?.data {
            return try decoder.decode(DonateAndEditCounts.self, from: data).editCount
        }
        return nil
    }

    /// True when the reader consented on the web to be recognized as a recent donor, from the
    /// donate count slide. `nil` when no slide has the status, for example for a logged-out reader.
    public static func isWebDonor(in slides: [WMFYearInReviewSlide]) throws -> Bool? {
        guard let data = slides.first(where: { $0.id == .donateCount })?.data else {
            return nil
        }
        return try JSONDecoder().decode(DonateAndEditCounts.self, from: data).isWebDonor
    }

    /// The number of slides that this report entry shows in their full version, not their empty
    /// version. The read count entry holds two slides, the total articles and the minutes read, and
    /// each counts on its own. The top topics entry holds two slides, the top topic and the runners-up,
    /// and Android counts each of them. The biggest reading day entry also holds two slides: the day
    /// and its articles. The rabbit holes and longest read entries are one slide each: the reveal
    /// replaces the guess in place.
    static func fullSlideCount(for slide: WMFYearInReviewSlide) -> Int {
        guard let data = slide.data else {
            return 0
        }
        let decoder = JSONDecoder()
        switch slide.id {
        case .readCount:
            guard let readData = try? decoder.decode(WMFYearInReviewReadData.self, from: data) else {
                return 0
            }
            return (readData.isEligible ? 1 : 0) + (readData.isMinutesReadEligible ? 1 : 0)
        case .topArticles:
            return (try? decoder.decode(WMFYearInReviewTopArticlesSlideData.self, from: data))?.isEligible == true ? 1 : 0
        case .topTopics:
            guard let topTopics = try? decoder.decode(WMFYearInReviewTopTopicsSlideData.self, from: data) else {
                return 0
            }
            return (topTopics.isEligible ? 1 : 0) + (topTopics.showsRunnerUps ? 1 : 0)
        case .daysVisited:
            return (try? decoder.decode(WMFYearInReviewDaysVisitedSlideData.self, from: data))?.isEligible == true ? 1 : 0
        case .mostReadCategories:
            return (try? decoder.decode(WMFYearInReviewNicheCategorySlideData.self, from: data))?.isEligible == true ? 1 : 0
        case .rabbitHoles:
            return (try? decoder.decode(WMFYearInReviewRabbitHolesSlideData.self, from: data))?.isEligible == true ? 1 : 0
        case .readingPattern:
            return (try? decoder.decode(WMFYearInReviewReadingPatternSlideData.self, from: data))?.isEligible == true ? 1 : 0
        case .longestRead:
            return (try? decoder.decode(WMFYearInReviewLongestReadSlideData.self, from: data))?.isEligible == true ? 1 : 0
        case .readingStreak:
            return (try? decoder.decode(WMFYearInReviewReadingStreakSlideData.self, from: data))?.isEligible == true ? 1 : 0
        case .biggestReadingDay:
            guard let biggestReadingDay = try? decoder.decode(WMFYearInReviewBiggestReadingDaySlideData.self, from: data) else {
                return 0
            }
            return (biggestReadingDay.isEligible ? 1 : 0) + (biggestReadingDay.showsArticles ? 1 : 0)
        case .editCount:
            // Android counts its total edits slide from one edit, also before the edit slides are built here.
            return (try? decoder.decode(Int.self, from: data)).map { $0 > 0 ? 1 : 0 } ?? 0
        case .saveCount:
            return (try? decoder.decode(SavedArticleSlideData.self, from: data))?.isEligible == true ? 1 : 0
        case .viewCount:
            return (try? decoder.decode(WMFYearInReviewViewCountSlideData.self, from: data))?.isEligible == true ? 1 : 0
        case .mostViewedArticles:
            return (try? decoder.decode(WMFYearInReviewMostViewedArticlesSlideData.self, from: data))?.isEligible == true ? 1 : 0
        case .donateCount, .mostReadDate, .location:
            // These slides are not in the 2026 flow yet. Add each one when its slide is built.
            return 0
        }
    }

    /// How many distinct days the reader opened at least one article, in the same data window as
    /// `fetchDataState(mainPageIdentifier:)`. The announcement copy shows this number.
    ///
    /// The window is applied to the page view timestamps in the fetch, then each is turned into a
    /// day in `calendar`. The window bounds are UTC instants, so comparing local starts of day with
    /// them would be wrong away from UTC.
    public func fetchReadingDayCount(calendar: Calendar = .current) async throws -> Int {
        guard let config = self.config,
              let startDate = config.dataStartDate,
              let endDate = config.dataEndDate else {
            return 0
        }

        let pageViewsDataController = try WMFPageViewsDataController(coreDataStore: coreDataStore)
        let days = try await pageViewsDataController.fetchDistinctPageViewDays(startDate: startDate, endDate: endDate, calendar: calendar)
        return days.count
    }

    /// The badge shows for logged-in and logged-out users alike, so this gates only on availability.
    public func shouldShowActivityTabBadge(countryCode: String?) -> Bool {
        guard shouldShowYearInReviewEntryPoint(countryCode: countryCode) else {
            return false
        }
        return !hasTappedActivityTabAfterYiRReady
    }

    public func shouldShowYiRNotification(isLoggedOut: Bool, isTemporaryAccount: Bool) -> Bool {

        // The entry point gate checks the Year in Review setting, the config, the active dates and the country.
        guard shouldShowYearInReviewEntryPoint(countryCode: Locale.current.region?.identifier) else {
            return false
        }

        if isTemporaryAccount {
            return false
        }

        if isLoggedOut {
            return !hasTappedProfileItem && !hasSeenYiRIntroSlide
        }
        return !hasSeenYiRIntroSlide
    }

    public var hasTappedProfileItem: Bool {
        get {
            return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.tappedYIR2026.rawValue)) ?? false
        } set {
            try? userDefaultsStore?.save(key: WMFUserDefaultsKey.tappedYIR2026.rawValue, value: newValue)
        }
    }

    /// Set by the 2026 flow when the first slide is displayed.
    public var hasSeenYiRIntroSlide: Bool {
        get {
            return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.seenYearInReview2026IntroSlide.rawValue)) ?? false
        } set {
            try? userDefaultsStore?.save(key: WMFUserDefaultsKey.seenYearInReview2026IntroSlide.rawValue, value: newValue)
        }
    }

    /// Set on the reader's first touch on the slides, so the swipe-up hint shows once per device.
    public var hasSeenYiRSwipeOnboarding: Bool {
        get {
            return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.seenYearInReview2026SwipeOnboarding.rawValue)) ?? false
        } set {
            try? userDefaultsStore?.save(key: WMFUserDefaultsKey.seenYearInReview2026SwipeOnboarding.rawValue, value: newValue)
        }
    }

    /// Forgets that the swipe-up hint was seen, so it shows again the next time the slides open.
    /// For developer settings.
    public func resetSwipeOnboarding() throws {
        guard let userDefaultsStore else {
            throw CustomError.missingUserDefaultsStore
        }
        try userDefaultsStore.remove(key: WMFUserDefaultsKey.seenYearInReview2026SwipeOnboarding.rawValue)
    }

    // MARK: - Developer testing state

    /// What the reader has seen of Year in Review 2026: the announcement, the intro slide, the swipe
    /// hint, the survey and the badges.
    private static let seenState2026Keys: [WMFUserDefaultsKey] = [
        .seenYearInReview2026FeatureAnnouncement,
        .seenYearInReview2026IntroSlide,
        .seenYearInReview2026SwipeOnboarding,
        .yearInReview2026SurveyPresented,
        .tappedYIR2026,
        .tappedActivityTabYIR
    ]

    private static let developerSettingsKeys: [WMFUserDefaultsKey] = [
        .developerSettingsForceYiREntryPoint2026,
        .developerSettingsForceYiR2026Announcement,
        .developerSettingsForceYiRDataState,
        .developerSettingsForceYiRSlidesExperience,
        .developerSettingsForceYiREndCardsExperimentAssignment
    ]

    /// Forgets the seen state, so the announcement, the swipe hint, the survey and the badges show
    /// again. For developer settings.
    public func resetSeenState2026() throws {
        guard let userDefaultsStore else {
            throw CustomError.missingUserDefaultsStore
        }
        try Self.removeSeenState2026(userDefaultsStore: userDefaultsStore)
    }

    private static func removeSeenState2026(userDefaultsStore: WMFKeyValueStore) throws {
        for key in seenState2026Keys {
            try userDefaultsStore.remove(key: key.rawValue)
        }
    }

    /// Before the 2026 launch, testers could see Year in Review only with the force settings. That
    /// testing saved the same seen state as a real reader, so on their devices the badge and the
    /// announcement do not show. This runs once per device. If a force setting was ever saved, it
    /// removes the force settings and the seen state. The report, the reading history and the opt-out
    /// toggle stay. Call it at launch, before anything reads the seen state.
    public static func resetDeveloperTestingStateIfNeeded(userDefaultsStore: WMFKeyValueStore? = WMFDataEnvironment.current.userDefaultsStore) {
        guard let userDefaultsStore else {
            return
        }
        let doneKey = WMFUserDefaultsKey.yearInReview2026DeveloperTestingStateReset.rawValue
        let isDone: Bool = (try? userDefaultsStore.load(key: doneKey)) ?? false
        guard !isDone else {
            return
        }

        let forcedEntryPoint: Bool? = try? userDefaultsStore.load(key: WMFUserDefaultsKey.developerSettingsForceYiREntryPoint2026.rawValue)
        let forcedAnnouncement: Bool? = try? userDefaultsStore.load(key: WMFUserDefaultsKey.developerSettingsForceYiR2026Announcement.rawValue)
        if forcedEntryPoint != nil || forcedAnnouncement != nil {
            for key in developerSettingsKeys {
                try? userDefaultsStore.remove(key: key.rawValue)
            }
            try? removeSeenState2026(userDefaultsStore: userDefaultsStore)
        }

        try? userDefaultsStore.save(key: doneKey, value: true)
    }

    /// Set as soon as the announcement is presented, so a force quit before interacting with it does
    /// not earn a second showing.
    public var hasPresentedYiRFeatureAnnouncement: Bool {
        get {
            (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.seenYearInReview2026FeatureAnnouncement.rawValue)) ?? false
        }
        set {
            try? userDefaultsStore?.save(key: WMFUserDefaultsKey.seenYearInReview2026FeatureAnnouncement.rawValue, value: newValue)
        }
    }

    /// True when the developer settings force the announcement.
    public var isForcingFeatureAnnouncement: Bool {
        developerSettingsDataController.forceYiREntryPoint2026 && developerSettingsDataController.forceYiR2026Announcement
    }

    public func shouldShowYearInReviewFeatureAnnouncement() -> Bool {

        // Developer setting: show the announcement regardless of everything below — the remote
        // config, the active date window, the opt-out toggle, suppressed countries and the
        // once-per-user gate. Deliberately the first thing checked, so the announcement can be built
        // and tested before a 2026 block exists in the remote feature config. This is why the flag
        // is named `force` rather than `show`: none of the gates below survive it.
        //
        // This only gets the announcement on screen. Everything behind it that needs `config` —
        // report population and every personalized slide — still has nothing to work with until a
        // 2026 config is published.
        //
        // The flag is a sub-setting of forceYiREntryPoint2026 and has no effect without it.
        if isForcingFeatureAnnouncement {
            return true
        }

        guard let config = self.config else {
            return false
        }

        guard config.isActive(for: Date()) else {
            return false
        }

        guard yearInReviewSettingsIsEnabled else {
            return false
        }

        // Checks the remote config, the active date range, the Settings toggle, and the hidden countries.
        guard shouldShowYearInReviewEntryPoint(countryCode: Locale.current.region?.identifier) else {
            return false
        }

        guard !hasPresentedYiRFeatureAnnouncement else {
            return false
        }

        guard !hasSeenYiRIntroSlide else {
            return false
        }

        // Fundraising goes first. If the campaign banner showed this session, wait for the next app open.
        guard !WMFFundraisingCampaignDataController.shared.hasPresentedCampaignThisSession else {
            return false
        }

        return true
    }

    // MARK: Entry Point

    public func shouldShowYearInReviewEntryPoint(countryCode: String?, currentDate: Date? = Date()) -> Bool {
        assert(Thread.isMainThread, "This method must be called from the main thread in order to keep it synchronous")

        guard yearInReviewSettingsIsEnabled else {
            return false
        }

        // The developer force flag does not skip these checks. It only lets `isActive(for:)` pass
        // before the start date.
        let currentDate = currentDate ?? Date()

        guard let countryCode else {
            return false
        }

        guard let config = self.config else {
            return false
        }

        guard config.isActive(for: currentDate) else {
            return false
        }

        // Check remote valid country codes
        let uppercaseConfigHideCountryCodes = config.hideCountryCodes.map { $0.uppercased() }
        guard !uppercaseConfigHideCountryCodes.contains(countryCode.uppercased()) else {
            return false
        }

        return true
    }

    // MARK: - Survey

    public var hasPresentedYiRSurvey: Bool {
        get {
            return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.yearInReview2026SurveyPresented.rawValue)) ?? false
        } set {
            try? userDefaultsStore?.save(key: WMFUserDefaultsKey.yearInReview2026SurveyPresented.rawValue, value: newValue)
        }
    }

    // MARK: - Hide Year in Review

    @objc public func shouldShowYearInReviewSettingsItem(countryCode: String?) -> Bool {

        guard let countryCode else {
            return false
        }

        guard let config = self.config else {
            return false
        }

        // Note: Purposefully not checking config's yirConfig.isActive here. We want to continue showing the Settings item after we have disabled the feature remotely.

        // Check remote valid country codes
        let uppercaseConfigHideCountryCodes = config.hideCountryCodes.map { $0.uppercased() }
        guard !uppercaseConfigHideCountryCodes.contains(countryCode.uppercased()) else {
            return false
        }

        return true
    }

    /// Deliberately not year scoped: a user who turned Year in Review off in 2025 stays opted out.
    @objc public var yearInReviewSettingsIsEnabled: Bool {
        get {
            return (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.yearInReviewSettingsIsEnabled.rawValue)) ?? true
        } set {
            try? userDefaultsStore?.save(key: WMFUserDefaultsKey.yearInReviewSettingsIsEnabled.rawValue, value: newValue)
        }
    }

    // MARK: - Experiment

    public enum YiRLoginExperimentAssignment {
        case control
        case groupB
    }

    private var assignmentCache: YiRLoginExperimentAssignment?

    public func assignLoginExperimentIfNeeded() throws -> YiRLoginExperimentAssignment {

        guard let experimentsDataController else {
            throw CustomError.missingExperimentsDataController
        }

        let bucketValue = try experimentsDataController.determineBucketForExperiment(.yirLoginPrompt, withPercentage: 50)

        let assignment: YiRLoginExperimentAssignment

        switch bucketValue {
        case .yirLoginPromptControl:
            assignment = .control
        case .yirLoginPromptGroupB:
            assignment = .groupB
        default:
            throw CustomError.unexpectedAssignment
        }

        self.assignmentCache = assignment
        return assignment
    }

    public var bypassLoginForPersonalizedFlow: Bool {
        let assignment = getLoginExperimentAssignment()
        if let assignment {
            switch assignment {
            case .control:
                return false
            case .groupB:
                return true
            }
        }

        return false
    }

    public func getLoginExperimentAssignment() -> YiRLoginExperimentAssignment? {
        guard let primaryAppLanguage = WMFDataEnvironment.current.primaryAppLanguage else {
            return nil
        }

        guard let experimentsDataController else {
            return nil
        }

        guard primaryAppLanguage.qualifiesForExperiment else {
            return nil
        }

        if let assignmentCache {
            return assignmentCache
        }

        guard let bucketValue = experimentsDataController.bucketForExperiment(.yirLoginPrompt) else {
            return nil
        }

        let assignment: YiRLoginExperimentAssignment
        switch bucketValue {

        case .yirLoginPromptControl:
            assignment = .control
        case .yirLoginPromptGroupB:
            assignment = .groupB
        default:
            return nil
        }

        self.assignmentCache = assignment
        return assignment
    }

    // MARK: Report Data Population

    func shouldPopulateYearInReviewReportData(countryCode: String?) -> Bool {

        guard yearInReviewSettingsIsEnabled else {
            return false
        }

        guard let countryCode else {
            return false
        }

        guard let config = self.config else {
            return false
        }

        guard config.isActive(for: Date()) else {
            return false
        }

        // Check remote valid country codes
        let uppercaseConfigHideCountryCodes = config.hideCountryCodes.map { $0.uppercased() }
        guard !uppercaseConfigHideCountryCodes.contains(countryCode.uppercased()) else {
            return false
        }

        return true
    }

    private func beginDataPopulationBackgroundTask() async {

        guard dataPopulationBackgroundTaskID == .invalid else {
            return
        }

        dataPopulationBackgroundTaskID = await UIApplication.shared.beginBackgroundTask(withName: WMFBackgroundTasksNameKey.yearInReviewPopulateReportData.rawValue, expirationHandler: {
            UIApplication.shared.endBackgroundTask(self.dataPopulationBackgroundTaskID)
            self.dataPopulationBackgroundTaskID = .invalid
        })
    }

    private func endDataPopulationBackgroundTask() {

        guard dataPopulationBackgroundTaskID != .invalid else {
            return
        }

        // Reset the identifier synchronously, then end the task on the main actor.
        // UIApplication is MainActor-isolated, and this is called from a `defer` in
        // an async context (which cannot `await`), so hop via a Task. The identifier
        // is a Sendable value type, so it is safe to capture.
        let taskID = dataPopulationBackgroundTaskID
        dataPopulationBackgroundTaskID = UIBackgroundTaskIdentifier.invalid
        Task { @MainActor in
            UIApplication.shared.endBackgroundTask(taskID)
        }
    }

    @discardableResult
    public func populateYearInReviewReportData(for year: Int, countryCode: String,  primaryAppLanguageProject: WMFProject?, username: String?, userID: Int?, globalUserID: Int?, savedSlideDataDelegate: SavedArticleSlideDataDelegate, legacyPageViewsDataDelegate: LegacyPageViewsDataDelegate, mainPageIdentifier: WMFMainPageIdentifying? = nil) async throws -> WMFYearInReviewReport? {

        guard shouldPopulateYearInReviewReportData(countryCode: countryCode) else {
            return nil
        }

        await beginDataPopulationBackgroundTask()

        defer {
            endDataPopulationBackgroundTask()
        }

        let backgroundContext = try coreDataStore.newBackgroundContext

        guard let config = self.config else {
            return nil
        }

        let slideFactory = YearInReviewSlideDataControllerFactory(
            year: year,
            config: config,
            username: username,
            userID: userID,
            globalUserID: globalUserID,
            project: primaryAppLanguageProject,
            savedSlideDataDelegate: savedSlideDataDelegate,
            legacyPageViewsDataDelegate: legacyPageViewsDataDelegate,
            mainPageIdentifier: mainPageIdentifier
        )

        // First pull existing report slide IDs from Core Data
        let existingIDs = try await backgroundContext.perform {
            let predicate = NSPredicate(format: "year == %d", year)
            let cdReport = try self.coreDataStore.fetch(
                entityType: CDYearInReviewReport.self,
                predicate: predicate,
                fetchLimit: 1,
                in: backgroundContext
            )?.first
            let cdSlides = cdReport?.slides as? Set<CDYearInReviewSlide> ?? []
            return Set(cdSlides.compactMap { cdSlide -> String? in
                guard let id = cdSlide.id else {
                    return nil
                }
                // A slide in an older format counts as missing. Thus, the report builds it again.
                if let slideID = WMFYearInReviewPersonalizedSlideID(rawValue: id),
                   !slideID.dataController().hasCurrentFormat(cdSlide.data) {
                    return nil
                }
                return id
            })
        }

        // For any slide IDs missing, create associated slide data controllers and populate their data.
        // Each controller sets its own evaluated flag. One that returns early, for example without a
        // user id, stays unevaluated, so its empty data is not stored.
        var slideDataControllers = try await slideFactory.makeSlideDataControllers(missingFrom: existingIDs)
        for index in slideDataControllers.indices {
            do {
                try await slideDataControllers[index].populateSlideData(in: backgroundContext)
            } catch {
                slideDataControllers[index].isEvaluated = false
            }
        }

        // Snapshot the evaluated controllers into a `let` so the @Sendable perform
        // closure below captures an immutable binding rather than the mutable
        // `slideDataControllers` var.
        let evaluatedSlideDataControllers = slideDataControllers.filter { $0.isEvaluated }

        // Create new core data slides from evaluated data controllers, save to core data report and return generic report struct
        let report = try await backgroundContext.perform {
            let predicate = NSPredicate(format: "year == %d", year)
            guard let cdReport = try self.coreDataStore.fetchOrCreate(
                entityType: CDYearInReviewReport.self,
                predicate: predicate,
                in: backgroundContext
            ) else {
                throw WMFCoreDataStoreError.missingEntity
            }

            cdReport.year = Int32(year)

            var finalCDSlides: Set<CDYearInReviewSlide> = []

            // Make the new slides first, so the loop below knows which slides were actually rebuilt.
            var newCDSlides: Set<CDYearInReviewSlide> = []
            for slideDataController in evaluatedSlideDataControllers {
                if let cdSlide = try? slideDataController.makeCDSlide(in: backgroundContext) {
                    newCDSlides.insert(cdSlide)
                }
            }
            let rebuiltSlideIDs = Set(newCDSlides.compactMap(\.id))

            // A rebuilt slide replaces the stored one. A slide that this run did not build again stays,
            // so a failed fetch keeps the last good data. A slide in an older format is deleted, unless
            // its data controller keeps outdated data on a failed rebuild.
            for slide in cdReport.slides as? Set<CDYearInReviewSlide> ?? [] {
                guard !newCDSlides.contains(slide) else {
                    continue
                }
                if let cdSlideID = slide.id,
                   let slideID = WMFYearInReviewPersonalizedSlideID(rawValue: cdSlideID) {
                    let dataController = slideID.dataController()
                    let keepsOldFormat = dataController.keepsOutdatedDataOnFailedRebuild
                    if !rebuiltSlideIDs.contains(cdSlideID) && (dataController.hasCurrentFormat(slide.data) || keepsOldFormat) {
                        finalCDSlides.insert(slide)
                    } else {
                        backgroundContext.delete(slide)
                    }
                }
            }

            finalCDSlides.formUnion(newCDSlides)

            cdReport.slides = Set(finalCDSlides) as NSSet

            try self.coreDataStore.saveIfNeeded(moc: backgroundContext)

            // Convert core data report to plain struct before returning

            let slides = finalCDSlides.compactMap(self.makeSlide(from:))
            return WMFYearInReviewReport(year: year, slides: slides)
        }

        return report
    }

    public func fetchYearInReviewReport(forYear year: Int) throws -> WMFYearInReviewReport? {
        assert(Thread.isMainThread, "This report must be called from the main thread in order to keep it synchronous")

        let viewContext = try coreDataStore.viewContext

        let fetchRequest = NSFetchRequest<CDYearInReviewReport>(entityName: "CDYearInReviewReport")
        fetchRequest.predicate = NSPredicate(format: "year == %d", year)

        let cdReports = try viewContext.fetch(fetchRequest)
        guard let cdReport = cdReports.first else { return nil }

        let slides = (cdReport.slides as? Set<CDYearInReviewSlide>)?.compactMap(makeSlide(from:)) ?? []
        return WMFYearInReviewReport(year: Int(cdReport.year), slides: slides)
    }

    private func makeSlide(from cdSlide: CDYearInReviewSlide) -> WMFYearInReviewSlide? {
        guard let id = self.getSlideId(cdSlide.id) else { return nil }
        return WMFYearInReviewSlide(
            year: Int(cdSlide.year),
            id: id,
            data: cdSlide.data
        )
    }

    private func getSlideId(_ idString: String?) -> WMFYearInReviewPersonalizedSlideID? {
        guard let raw = idString else { return nil }
        return WMFYearInReviewPersonalizedSlideID(rawValue: raw)
    }

    public func deleteAllYearInReviewReports() async throws {
        let backgroundContext = try coreDataStore.newBackgroundContext

        try await backgroundContext.perform {
            let fetchRequest = NSFetchRequest<NSFetchRequestResult>(entityName: "CDYearInReviewReport")
            let batchDeleteRequest = NSBatchDeleteRequest(fetchRequest: fetchRequest)
            batchDeleteRequest.resultType = .resultTypeObjectIDs
            let result = try backgroundContext.execute(batchDeleteRequest) as? NSBatchDeleteResult

            if let objectIDArray = result?.result as? [NSManagedObjectID], !objectIDArray.isEmpty {
                let changes = [NSDeletedObjectsKey: objectIDArray]
                NSManagedObjectContext.mergeChanges(fromRemoteContextSave: changes, into: [backgroundContext])
            }

            try self.coreDataStore.saveIfNeeded(moc: backgroundContext)
        }
    }

    /// Deletes every stored Year in Review slide that is made from `source`, for all years. The
    /// slides are calculated again the next time the report is populated.
    ///
    /// Call this when the user clears the source: `.readingHistory` when they clear reading
    /// history, `.account` on logout, and `.donations` when they delete local donation history.
    public func deletePersonalizedData(for source: WMFYearInReviewPersonalizationSource) async throws {

        let backgroundContext = try coreDataStore.newBackgroundContext

        try await backgroundContext.perform { [weak self] in
            guard let self else { return }

            let cdSlides = try self.coreDataStore.fetch(
                entityType: CDYearInReviewSlide.self,
                predicate: nil,
                fetchLimit: nil,
                in: backgroundContext
            )

            for slide in cdSlides ?? [] {
                guard let slideID = slide.id,
                      let dataController = WMFYearInReviewPersonalizedSlideID(rawValue: slideID)?.dataController() else {
                    continue
                }

                guard dataController.personalizationSources.contains(source) else { continue }

                backgroundContext.delete(slide)
            }

            try self.coreDataStore.saveIfNeeded(moc: backgroundContext)
        }
    }

    /// Deletes all stored Year in Review reports and slides, for all years. Call this when the
    /// user turns Year in Review off. This does not reset the setting or the seen and tapped flags.
    public func deleteAllPersonalizedData() async throws {
        try await deleteAllYearInReviewReports()
    }

    public func shouldHideDonateButton() -> Bool {

        guard let config = self.config else {
            return false
        }

        guard let locale = Locale.current.region?.identifier else {
            return false
        }

        let uppercaseConfigHideDonateCountryCodes = config.hideDonateCountryCodes.map { $0.uppercased() }
        guard uppercaseConfigHideDonateCountryCodes.contains(locale.uppercased()) else {
            return false
        }

        return true
    }

    // MARK: So far these are only called from unit tests
    public func deleteYearInReviewReport(year: Int) async throws {
        let backgroundContext = try coreDataStore.newBackgroundContext

        try await backgroundContext.perform { [weak self] in
            guard let self else { return }

            let reportPredicate = NSPredicate(format: "year == %d", year)
            if let cdReport = try self.coreDataStore.fetch(
                entityType: CDYearInReviewReport.self,
                predicate: reportPredicate,
                fetchLimit: 1,
                in: backgroundContext
            )?.first {
                backgroundContext.delete(cdReport)
                try self.coreDataStore.saveIfNeeded(moc: backgroundContext)
            }
        }
    }

    public func fetchYearInReviewReports() async throws -> [WMFYearInReviewReport] {
        let viewContext = try coreDataStore.viewContext
        let reports: [WMFYearInReviewReport] = try await viewContext.perform {
            let fetchRequest = NSFetchRequest<CDYearInReviewReport>(entityName: "CDYearInReviewReport")
            let cdReports = try viewContext.fetch(fetchRequest)

            return cdReports.compactMap { cdReport in
                guard let cdSlides = cdReport.slides as? Set<CDYearInReviewSlide> else { return nil }
                let slides = cdSlides.compactMap(self.makeSlide(from:))
                return WMFYearInReviewReport(year: Int(cdReport.year), slides: slides)
            }
        }
        return reports
    }

    public func createNewYearInReviewReport(year: Int, slides: [WMFYearInReviewSlide]) async throws {
        let newReport = WMFYearInReviewReport(year: year, slides: slides)

        try await saveYearInReviewReport(newReport)
    }

    public func saveYearInReviewReport(_ report: WMFYearInReviewReport) async throws {
        guard let backgroundContext = try? coreDataStore.newBackgroundContext else { return }

        try? await backgroundContext.perform { [weak self] in
            guard let self else { return }

            let reportPredicate = NSPredicate(format: "year == %d", report.year)
            let cdReport = try self.coreDataStore.fetchOrCreate(
                entityType: CDYearInReviewReport.self,
                predicate: reportPredicate,
                in: backgroundContext
            )

            cdReport?.year = Int32(report.year)
            cdReport?.slides = Set(report.slides.compactMap { self.makeCDSlide(from: $0, in: backgroundContext) }) as NSSet

            try self.coreDataStore.saveIfNeeded(moc: backgroundContext)
        }
    }

    private func makeCDSlide(from slide: WMFYearInReviewSlide, in context: NSManagedObjectContext) -> CDYearInReviewSlide? {
        do {
            // Match on year too, so that saving one year's report does not take over another year's slides.
            let predicate = NSPredicate(format: "id == %@ && year == %d", slide.id.rawValue, slide.year)
            let cdSlide = try self.coreDataStore.fetchOrCreate(
                entityType: CDYearInReviewSlide.self,
                predicate: predicate,
                in: context
            )

            cdSlide?.year = Int32(slide.year)
            cdSlide?.id = slide.id.rawValue
            cdSlide?.data = slide.data

            return cdSlide
        } catch {
            return nil
        }
    }

    // TODO: 2026 — if there is a 2026 app icon, this needs its own key alongside
    // `qualifiesForIcon2025` rather than overwriting last year's value.
    public func updateContributorStatus(isContributor: Bool) {
        try? userDefaultsStore?.save(
            key: WMFUserDefaultsKey.qualifiesForIcon2025.rawValue,
            value: isContributor
        )
    }
}

public struct WMFYearInReviewReadData: Codable {
    /// The user must have read at least this number of articles to see the full total articles slide.
    public static let minimumReadCount = 3

    /// The number of unique articles read. Pages outside the main namespace and main pages are
    /// left out.
    public let readCount: Int
    /// The whole minutes spent reading the articles in `readCount`. See `YearInReviewReadCountSlideDataController.fetchReadData`.
    public let minutesRead: Int

    /// The rules that `minutesRead` uses. Change it when the rules change, so stored reports build the
    /// slide again. `nil` in data from builds before the minutes read slide, which counted all page views.
    /// 1: only articles, and each page view before August 31, 2026 adds at most 30 minutes.
    /// 2: the same, but the limit applies only before the release of the timer fix, August 11, 2026.
    /// 3: the same, and an article with more than 60 minutes from January 1 through August 31, 2026 gets
    ///    no minutes from that period.
    public static let currentMinutesReadFormat = 3
    var minutesReadFormat: Int? = WMFYearInReviewReadData.currentMinutesReadFormat

    /// If false, show the empty state of the total articles slide.
    public var isEligible: Bool {
        readCount >= Self.minimumReadCount
    }
}

/// The data of the niche interest slide: one category that the reader read 2 or more articles in.
/// The data controller picks the category at random when it builds the report. After that, the
/// slide always shows the same category.
public struct WMFYearInReviewNicheCategorySlideData: Codable, Sendable {
    /// The category name with spaces, not underscores. It is nil when no category is a candidate.
    public let categoryName: String?

    public init(categoryName: String?) {
        self.categoryName = categoryName
    }

    /// If false, do not show the niche interest slide. This slide has no empty version.
    public var isEligible: Bool {
        guard let categoryName else {
            return false
        }
        return !categoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Sendable: every stored property is a `let` of a Sendable type, and the class is final.
public final class SavedArticleSlideData: NSObject, Codable, Sendable {

    /// One article on the saved slide.
    public struct Article: Codable, Sendable, Equatable {
        /// The title as shown to the reader.
        public let title: String
        /// The title with spaces, not underscores, that the API reads, for the thumbnail. `nil` when unknown.
        public let pageTitle: String?
        /// The short description of the article. `nil` when the article has none.
        public let articleDescription: String?
        /// The `WMFProject.id` of the wiki the article is on. `nil` when unknown.
        public let projectID: String?

        public init(title: String, pageTitle: String?, articleDescription: String?, projectID: String?) {
            self.title = title
            self.pageTitle = pageTitle
            self.articleDescription = articleDescription
            self.projectID = projectID
        }

        public var project: WMFProject? {
            projectID.flatMap { WMFProject(id: $0) }
        }
    }

    /// The slide shows at most this number of articles.
    public static let maximumArticleCount = 3

    /// The number of articles saved in the data period that are still saved when the slide is built.
    /// Unsaving an article clears its saved date, so an article saved and then unsaved is not counted.
    /// The same fetch gives this count and `articles`, so they always count the same articles.
    public let savedArticlesCount: Int
    /// Up to `maximumArticleCount` saved articles, picked at random. `nil` in data stored by an
    /// older build, which did not store the descriptions or the wikis.
    public let articles: [Article]?
    /// Only in data stored by an older build. Newer data gets the titles from `articles`.
    private let legacyArticleTitles: [String]?

    /// The titles of `articles`, or the stored titles in data from an older build.
    public var articleTitles: [String] {
        articles?.map(\.title) ?? legacyArticleTitles ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case savedArticlesCount
        case articles
        case legacyArticleTitles = "articleTitles"
    }

    public init(savedArticlesCount: Int, articles: [Article]?) {
        self.savedArticlesCount = savedArticlesCount
        self.articles = articles
        self.legacyArticleTitles = nil
    }

    /// If false, show the empty state ("You have 0 articles saved"). A non-empty list means that the
    /// reader saved at least one article in the data period.
    public var isEligible: Bool {
        !(articles ?? []).isEmpty
    }
}

public struct DonateAndEditCounts: Codable {
    public let donateCount: Int?
    public let editCount: Int?
    /// True when the reader consented on the web to be recognized as a recent donor. `nil` when
    /// the status was not read, for a logged-out reader or in a slide stored before the status existed.
    public let isWebDonor: Bool?

    public init(donateCount: Int?, editCount: Int?, isWebDonor: Bool? = nil) {
        self.donateCount = donateCount
        self.editCount = editCount
        self.isWebDonor = isWebDonor
    }
}

public protocol SavedArticleSlideDataDelegate: AnyObject {
    /// `nil` if the saved articles cannot be read. Then the slide stays unevaluated and is built again later.
    func getSavedArticleSlideData(from startDate: Date, to endEnd: Date) async -> SavedArticleSlideData?
}

public protocol LegacyPageViewsDataDelegate: AnyObject {
    func getLegacyPageViews(from startDate: Date, to endDate: Date, needsLatLong: Bool) async throws -> [WMFLegacyPageView]
}

fileprivate extension WMFLanguage {
    var qualifiesForExperiment: Bool {
        return languageCode.lowercased() == "en"
    }
}
