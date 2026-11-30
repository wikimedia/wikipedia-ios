import Foundation

public struct WMFDonationReminder: Codable, Equatable, Sendable {

    public enum Trigger: Codable, Equatable, Sendable {
        case articlesRead(count: Int)
        case timeElapsed(days: Int)
    }

    public struct Progress: Codable, Equatable, Sendable {
        public var currentCycleStartDate: Date
        public var timesReminderShown: Int
        public var lastReminderShownDate: Date?
        public var goalReachedCount: Int
        public var isWindowClosed: Bool

        private enum CodingKeys: String, CodingKey {
            case currentCycleStartDate
            case timesReminderShown
            case lastReminderShownDate
            case goalReachedCount
            case isWindowClosed
        }

        public init(currentCycleStartDate: Date, timesReminderShown: Int, lastReminderShownDate: Date? = nil, goalReachedCount: Int = 0, isWindowClosed: Bool = false) {
            self.currentCycleStartDate = currentCycleStartDate
            self.timesReminderShown = timesReminderShown
            self.lastReminderShownDate = lastReminderShownDate
            self.goalReachedCount = goalReachedCount
            self.isWindowClosed = isWindowClosed
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            currentCycleStartDate = try container.decode(Date.self, forKey: .currentCycleStartDate)
            timesReminderShown = try container.decode(Int.self, forKey: .timesReminderShown)
            lastReminderShownDate = try container.decodeIfPresent(Date.self, forKey: .lastReminderShownDate)
            goalReachedCount = try container.decodeIfPresent(Int.self, forKey: .goalReachedCount) ?? 0
            isWindowClosed = try container.decodeIfPresent(Bool.self, forKey: .isWindowClosed) ?? false
        }
    }

    public let trigger: Trigger
    public let amount: Decimal
    public let currencyCode: String
    public let createdDate: Date
    public var isEnabled: Bool
    public var progress: Progress?

    public init(
        trigger: Trigger,
        amount: Decimal,
        currencyCode: String,
        createdDate: Date,
        isEnabled: Bool,
        progress: Progress? = nil
    ) {
        self.trigger = trigger
        self.amount = amount
        self.currencyCode = currencyCode
        self.createdDate = createdDate
        self.isEnabled = isEnabled
        self.progress = progress
    }

    public var currentCycleStartDate: Date {
        progress?.currentCycleStartDate ?? createdDate
    }

    public var timesReminderShown: Int {
        progress?.timesReminderShown ?? 0
    }

    public var lastReminderShownDate: Date? {
        progress?.lastReminderShownDate
    }

    public var goalReachedCount: Int {
        progress?.goalReachedCount ?? 0
    }
}

// Sendable: the only stored property is the immutable `stateLock`. All other state
// is read through the environment stores.
public final class WMFDonationReminderDataController: Sendable {

    public enum ExperimentAssignment: String, Sendable {
        case control
        case groupB
        case groupC
    }

    public enum ExperimentError: Error {
        case missingExperimentStore
        case unexpectedBucketValue
    }

    public static let shared = WMFDonationReminderDataController()

    public static let experimentCampaignID = "US_2026_11"

    /// The name of the current experiment round. Change this value only to start a new round.
    /// A new value removes the reminder state of the previous round at launch.
    /// The campaign ID can change during a round. A change of the campaign ID does not remove the reminder state.
    static let experimentRoundName = "donationReminderV4"

    public static let experimentPresetAmounts: [Decimal] = [1, 3, 5]

    // The reminders outlive the remote campaign end date. The experiment plan sets these fixed dates.
    // Reminders run through February 3. Comparisons use an exclusive upper bound, so this is the day after.
    public static let reminderEndDate: Date = {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: 2027, month: 2, day: 4)) ?? .distantFuture
    }()

    // The wrap-up window runs from February 4 through February 9. Comparisons use an exclusive
    // upper bound, so this is the day after.
    public static let wrapUpEndDate: Date = {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: 2027, month: 2, day: 10)) ?? .distantFuture
    }()

    #if DEBUG
    public static let minimumSecondsForArticleRead = 1
    #else
    public static let minimumSecondsForArticleRead = 5
    #endif

    private static let maximumIgnoredReminderImpressions = 2

    private var userDefaultsStore: WMFKeyValueStore? { WMFDataEnvironment.current.userDefaultsStore }
    private var experimentStore: WMFKeyValueStore? { WMFDataEnvironment.current.sharedCacheStore }

    private static let experimentGroupPercentage = 33

    private let stateLock = NSLock()

    private init() {}

    public func saveReminder(_ reminder: WMFDonationReminder) {
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.donationReminder.rawValue, value: reminder)
    }

    public func loadReminder() -> WMFDonationReminder? {
        return try? userDefaultsStore?.load(key: WMFUserDefaultsKey.donationReminder.rawValue)
    }

    public func clearReminder() {
        try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.donationReminder.rawValue)
    }

    public func isReminderSettingsEntryAvailable(currentDate: Date = Date()) -> Bool {
        switch experimentAssignment {
        case .groupB, .groupC:
            break
        default:
            return false
        }

        return (WMFDeveloperSettingsDataController.shared.fundraisingOverriddenCurrentDate ?? currentDate) < Self.reminderEndDate
    }

    // MARK: - Follow-up Reminder Cycle

    public func articlesReadInCurrentCycle(currentDate: Date = Date()) async throws -> Int {
        guard let reminder = loadReminder() else {
            return 0
        }

        let pageViewsDataController = try WMFPageViewsDataController()
        return try await pageViewsDataController.fetchPageViewsCount(startDate: reminder.currentCycleStartDate, endDate: currentDate, minimumDurationSeconds: Self.minimumSecondsForArticleRead)
    }

    public func shouldShowFollowUpReminder(currentDate: Date = Date()) async throws -> Bool {
        guard let reminder = loadReminder(),
              reminder.isEnabled,
              (WMFDeveloperSettingsDataController.shared.fundraisingOverriddenCurrentDate ?? currentDate) < Self.reminderEndDate,
              case .articlesRead(count: let articlesReadGoal) = reminder.trigger
        else {
            return false
        }

        guard passesDailyLimit(reminder: reminder, currentDate: currentDate) else {
            return false
        }

        if reminder.timesReminderShown == 1 {
            return true
        }

        let articlesRead = try await articlesReadInCurrentCycle(currentDate: currentDate)
        return articlesRead >= articlesReadGoal
    }

    public func claimFollowUpReminderImpression(currentDate: Date = Date()) async throws -> WMFDonationReminder? {
        guard try await shouldShowFollowUpReminder(currentDate: currentDate) else {
            return nil
        }

        return claimValidatedImpression(currentDate: currentDate)
    }

    private func claimValidatedImpression(currentDate: Date) -> WMFDonationReminder? {
        stateLock.lock()
        defer { stateLock.unlock() }

        guard var reminder = loadReminder(),
              reminder.isEnabled,
              passesDailyLimit(reminder: reminder, currentDate: currentDate) else {
            return nil
        }

        applyReminderShown(to: &reminder, currentDate: currentDate)
        saveReminder(reminder)
        return reminder
    }

    public func recordFollowUpReminderShown(currentDate: Date = Date()) {
        stateLock.lock()
        defer { stateLock.unlock() }

        guard var reminder = loadReminder() else {
            return
        }

        applyReminderShown(to: &reminder, currentDate: currentDate)
        saveReminder(reminder)
    }

    private func passesDailyLimit(reminder: WMFDonationReminder, currentDate: Date) -> Bool {
        guard let lastReminderShownDate = reminder.lastReminderShownDate,
              Calendar.current.isDate(lastReminderShownDate, inSameDayAs: currentDate) else {
            return true
        }

        return WMFDeveloperSettingsDataController.shared.bypassDonationReminderDailyLimit
    }

    private func applyReminderShown(to reminder: inout WMFDonationReminder, currentDate: Date) {
        if reminder.timesReminderShown == 1 {
            reminder.progress?.timesReminderShown = 2
            reminder.progress?.lastReminderShownDate = currentDate
        } else {
            reminder.progress = WMFDonationReminder.Progress(currentCycleStartDate: currentDate, timesReminderShown: 1, lastReminderShownDate: currentDate, goalReachedCount: reminder.goalReachedCount + 1)
        }
    }

    public func closeFollowUpReminderWindow() {
        stateLock.lock()
        defer { stateLock.unlock() }

        guard var reminder = loadReminder(),
              var progress = reminder.progress else {
            return
        }

        progress.timesReminderShown = Self.maximumIgnoredReminderImpressions
        progress.isWindowClosed = true
        reminder.progress = progress
        saveReminder(reminder)
    }

    public var isFollowUpReminderWindowClosed: Bool {
        guard let reminder = loadReminder() else { return false }

        return reminder.progress?.isWindowClosed ?? false
    }

    // MARK: - Wrap-up Card

    public enum WrapUpCard: Equatable, Sendable {
        case feedbackSurvey
        case recurringDonorPrompt(pledgeAmount: Decimal, currencyCode: String)
    }

    public private(set) var hasSeenWrapUpCard: Bool {
        get { (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.donationReminderWrapUpCardSeen.rawValue)) ?? false }
        set { try? userDefaultsStore?.save(key: WMFUserDefaultsKey.donationReminderWrapUpCardSeen.rawValue, value: newValue) }
    }

    public func clearWrapUpCardSeen() {
        stateLock.lock()
        defer { stateLock.unlock() }

        try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.donationReminderWrapUpCardSeen.rawValue)
    }

    public func wrapUpCardToShow(currentDate: Date = WMFDeveloperSettingsDataController.shared.fundraisingCurrentDate) -> WrapUpCard? {
        stateLock.lock()
        defer { stateLock.unlock() }

        return availableWrapUpCard(currentDate: currentDate)
    }

    public func claimWrapUpCardImpression(currentDate: Date = WMFDeveloperSettingsDataController.shared.fundraisingCurrentDate) -> WrapUpCard? {
        stateLock.lock()
        defer { stateLock.unlock() }

        guard let wrapUpCard = availableWrapUpCard(currentDate: currentDate) else { return nil }

        hasSeenWrapUpCard = true
        return wrapUpCard
    }

    private func availableWrapUpCard(currentDate: Date) -> WrapUpCard? {
        guard !hasSeenWrapUpCard,
              isWithinWrapUpPeriod(currentDate: currentDate)
        else {
            return nil
        }

        switch experimentAssignment {
        case .groupB:
            return .feedbackSurvey
        case .groupC:
            guard let reminder = loadReminder(), reminder.isEnabled else { return nil }

            return .recurringDonorPrompt(pledgeAmount: reminder.amount, currencyCode: reminder.currencyCode)
        default:
            return nil
        }
    }

    private func isWithinWrapUpPeriod(currentDate: Date) -> Bool {
        return currentDate >= Self.reminderEndDate && currentDate < Self.wrapUpEndDate
    }

    // MARK: - Experiment Round

    /// Removes the reminder state of a previous experiment round. A round is identified by `experimentRoundName`.
    /// The data controller keeps the round name of the last cleanup. When the round name changes, the
    /// reminder, the experiment currency and the wrap-up card state of the old round are removed.
    /// The old experiment bucket is not removed here. The new round uses a different `Experiment` case,
    /// and `WMFExperimentsDataController.pruneRetiredExperiments` removes the files of the old case.
    /// Call this function at launch, before the app shows a fundraising campaign.
    public func clearPreviousExperimentRoundIfNeeded() {
        stateLock.lock()
        defer { stateLock.unlock() }

        let lastRoundName: String? = try? userDefaultsStore?.load(key: WMFUserDefaultsKey.donationReminderExperimentRound.rawValue)
        guard lastRoundName != Self.experimentRoundName else {
            return
        }

        try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.donationReminder.rawValue)
        try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.donationReminderExperimentCurrency.rawValue)
        try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.donationReminderWrapUpCardSeen.rawValue)
        try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.donationReminderGroupAssignedLogged.rawValue)
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.donationReminderExperimentRound.rawValue, value: Self.experimentRoundName)
    }

    // MARK: - Experiment Assignment

    public func clearExperimentAssignment() {
        try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.donationReminderExperimentCurrency.rawValue)
        try? userDefaultsStore?.remove(key: WMFUserDefaultsKey.donationReminderGroupAssignedLogged.rawValue)

        guard let experimentStore else {
            return
        }

        let experimentsDataController = WMFExperimentsDataController(store: experimentStore)
        try? experimentsDataController.resetExperiment(.donationReminderV4)
    }

    @discardableResult
    public func assignExperimentIfNeeded(campaignID: String, campaignCurrencyCode: String) throws -> ExperimentAssignment? {
        guard let experimentStore else {
            throw ExperimentError.missingExperimentStore
        }

        stateLock.lock()
        defer { stateLock.unlock() }

        let forcedAssignment = developerSettingsForcedAssignment
        guard campaignID == Self.experimentCampaignID || forcedAssignment != nil else {
            return nil
        }

        guard forcedAssignment != nil || isExperimentOpenToReader else {
            return nil
        }

        let experimentsDataController = WMFExperimentsDataController(store: experimentStore)
        let bucketValue = try experimentsDataController.determineBucketForExperiment(.donationReminderV4, withPercentage: Self.experimentGroupPercentage)

        guard let assignment = ExperimentAssignment(bucketValue: bucketValue) else {
            throw ExperimentError.unexpectedBucketValue
        }

        let resolvedAssignment = forcedAssignment ?? assignment
        if resolvedAssignment != .control {
            try? userDefaultsStore?.save(key: WMFUserDefaultsKey.donationReminderExperimentCurrency.rawValue, value: campaignCurrencyCode)
        }

        return resolvedAssignment
    }

    public var experimentCurrencyCode: String? {
        try? userDefaultsStore?.load(key: WMFUserDefaultsKey.donationReminderExperimentCurrency.rawValue)
    }

    public var reminderSetupCurrencyCode: String? {
        loadReminder()?.currencyCode ?? experimentCurrencyCode ?? Locale.current.currency?.identifier
    }

    public var experimentAssignment: ExperimentAssignment? {
        if let developerSettingsForcedAssignment {
            return developerSettingsForcedAssignment
        }

        guard isExperimentOpenToReader,
              let experimentStore else {
            return nil
        }

        let experimentsDataController = WMFExperimentsDataController(store: experimentStore)
        guard let bucketValue = experimentsDataController.bucketForExperiment(.donationReminderV4) else {
            return nil
        }

        return ExperimentAssignment(bucketValue: bucketValue)
    }
    
    // True if underlying store is missing an assignment. False if not.
    // Used to prevent excessive assignment logging when banners appear
    public var needsExperimentAssignment: Bool {
        guard let experimentStore else {
            return true
        }

        let experimentsDataController = WMFExperimentsDataController(store: experimentStore)
        guard let bucketValue = experimentsDataController.bucketForExperiment(.donationReminderV4) else {
            return true
        }
        
        return ExperimentAssignment(bucketValue: bucketValue) == nil
    }

    /// The group is assigned when the campaign banner is evaluated, because the banner metrics ID carries the group suffix.
    /// The `group_assigned` event is logged later, on the first Maybe Later tap, once per install and experiment round.
    /// Returns true only the first time it is called, so the caller logs the event once.
    public func markGroupAssignedLoggedIfNeeded() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }

        let isAlreadyLogged: Bool = (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.donationReminderGroupAssignedLogged.rawValue)) ?? false
        guard !isAlreadyLogged else {
            return false
        }

        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.donationReminderGroupAssignedLogged.rawValue, value: true)
        return true
    }

    /// True when the remote feature config lets new readers into the experiment, or when the reader is already in it.
    /// A reader is in the experiment after the first Maybe Later tap on the experiment banner.
    /// A config without `iosv1.donationReminderExperimentEnabled`, or a config older than four hours, keeps new readers out.
    /// A reader with a group but without a Maybe Later tap is not in the experiment. That reader sees the usual campaign banner.
    private var isExperimentOpenToReader: Bool {
        if WMFDeveloperSettingsDataController.shared.loadFeatureConfig()?.ios.donationReminderExperimentEnabled == true {
            return true
        }

        let isGroupAssignedLogged: Bool? = try? userDefaultsStore?.load(key: WMFUserDefaultsKey.donationReminderGroupAssignedLogged.rawValue)
        return isGroupAssignedLogged ?? false
    }

    // Overrides assignment at read time only, so the persisted bucket survives
    // turning the developer setting back off.
    private var developerSettingsForcedAssignment: ExperimentAssignment? {
        WMFDeveloperSettingsDataController.shared.forceDonationReminderExperimentAssignment
    }
}

private extension WMFDonationReminderDataController.ExperimentAssignment {
    init?(bucketValue: WMFExperimentsDataController.BucketValue) {
        switch bucketValue {
        case .donationReminderV4Control:
            self = .control
        case .donationReminderV4GroupE:
            self = .groupB
        case .donationReminderV4GroupF:
            self = .groupC
        default:
            return nil
        }
    }
}
