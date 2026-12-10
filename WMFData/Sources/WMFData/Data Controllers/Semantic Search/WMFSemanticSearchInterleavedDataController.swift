import Foundation
import WMFTestKitchen

// Sendable: the only stored property is the immutable `stateLock`. All other state
// is read through the environment stores.
public final class WMFSemanticSearchInterleavedDataController: Sendable {

    public enum ExperimentAssignment: String, Sendable {
        case control
        case treatment
    }

    public enum ExperimentError: Error {
        case missingExperimentStore
        case missingUserDefaultsStore
        case unexpectedBucketValue
    }

    /// What the two retrievers do for a treatment reader, forced from developer settings so QA can
    /// reach every US-4 state. The `interleave_state` each one ends in is in the comment.
    public enum ForcedRetrievalScenario: String, Sendable, CaseIterable {
        /// `lexical_only_timeout`: semantic does not answer within the timeout.
        case semanticTimesOut
        /// `lexical_only_error`: semantic fails or the backend is unavailable.
        case semanticFails
        /// `lexical_only_rate_limited`: semantic is rate limited.
        case semanticRateLimited
        /// `lexical_only`: semantic returns nothing and lexical has results.
        case semanticReturnsNothing
        /// `semantic_only`: lexical returns nothing and semantic has results.
        case lexicalReturnsNothing
        /// `semantic_only_error`: lexical fails and semantic answers.
        case lexicalFails
        /// `none`: both return nothing and the existing empty state shows.
        case bothReturnNothing
        /// Both fail and the existing error state shows.
        case bothFail
    }

    public static let shared = WMFSemanticSearchInterleavedDataController()

    // MARK: - Remote config
    //
    // The remote feature config (`iosv1.semanticSearchv3`) gives:
    // - the on/off switch (the kill switch). Off returns every reader to lexical search and keeps
    //   their arm, so turning it back on restores the same readers.
    // - the target languages.
    // - the enrollment percentage: the share of installs in the experiment.
    // - the numbers of the treatment arm. See `configuration`.
    //
    // Enrollment. Each install gets one random enrollment value, which stays. An install is in the
    // experiment when its value is below the enrollment percentage. Then it gets an arm, 50/50. An install
    // that has an arm keeps it. The percentage only goes up, so an install never leaves the experiment and
    // the two arms stay the same size.
    //
    // Developer settings. The local flag also turns the experiment on, for every install. With no remote
    // languages, the flag gives fr, ar and ja.
    //
    // Dive. This experiment stays off while Dive (`isSemanticSearchEnabled`) is on. The Dive remote flag
    // is already off, so this only matters if both flags get turned on.

    public static let experimentName = "semantic-search-phase-2-interleave"
    private static let treatmentPercentage = 50
    private static let controlPercentage = 100 - treatmentPercentage
    public static let developerSettingsTargetLanguageCodes = ["fr", "ar", "ja"]
    /// The wikis whose results show the date of the last update as the second figure of the attribution row. Every
    /// other wiki shows the reference count. A list never mixes the two, so the figure depends on the wiki, not on
    /// the article. TODO: Move to the remote feature config with the other experiment settings above.
    public static let lastUpdatedInPlaceOfReferencesLanguageCodes = ["ar"]

    private var experimentStore: WMFKeyValueStore? { WMFDataEnvironment.current.sharedCacheStore }
    private var userDefaultsStore: WMFKeyValueStore? { WMFDataEnvironment.current.userDefaultsStore }

    private let stateLock = NSLock()

    private init() {}

    // MARK: - Availability

    private var remoteConfiguration: WMFFeatureConfigResponse.IOS.SemanticSearchInterleaved? {
        WMFDeveloperSettingsDataController.shared.loadFeatureConfig()?.ios.semanticSearchInterleaved
    }

    private var isEnabledInDeveloperSettings: Bool {
        WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved
    }

    public var isEnabled: Bool {
        guard !WMFDeveloperSettingsDataController.shared.isSemanticSearchEnabled else { return false }
        return isEnabledInDeveloperSettings || (remoteConfiguration?.enabled ?? false)
    }

    public var targetLanguageCodes: [String] {
        guard isEnabled else { return [] }
        var languageCodes = remoteConfiguration?.languages ?? []
        if languageCodes.isEmpty, isEnabledInDeveloperSettings {
            languageCodes = Self.developerSettingsTargetLanguageCodes
        }
        if let added = WMFDeveloperSettingsDataController.shared.addSemanticSearchInterleavedTargetLanguageCode {
            languageCodes.append(added)
        }
        return languageCodes
    }

    /// The numbers of the treatment arm, from the remote feature config. The defaults apply when the config
    /// has none.
    public var configuration: WMFSemanticSearchInterleavedConfiguration {
        guard let remoteConfiguration else { return .default }
        return WMFSemanticSearchInterleavedConfiguration(remote: remoteConfiguration)
    }

    /// How long a search on this wiki waits after the last keystroke. Nil for a search that does not
    /// interleave, which keeps the wait of the regular search.
    public func searchDebounceMilliseconds(languageCode: String) -> Int? {
        guard shouldInterleave(languageCode: languageCode) else { return nil }
        return configuration.debounceMilliseconds
    }

    public func isTargetLanguage(languageCode: String) -> Bool {
        targetLanguageCodes.contains(languageCode)
    }

    public func isEligible(languageCode: String) -> Bool {
        isEnabled && isTargetLanguage(languageCode: languageCode)
    }

    public func showsLastUpdatedInPlaceOfReferences(languageCode: String?) -> Bool {
        guard let languageCode else { return false }

        return Self.lastUpdatedInPlaceOfReferencesLanguageCodes.contains(languageCode)
    }

    public func shouldInterleave(languageCode: String) -> Bool {
        isEligible(languageCode: languageCode) && experimentAssignment == .treatment && !isTurnedOffInSettings
    }

    public func forcedRetrievalScenario(languageCode: String) -> ForcedRetrievalScenario? {
        guard shouldInterleave(languageCode: languageCode) else { return nil }
        return WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedRetrievalScenario
    }

    // MARK: - Settings

    /// True when Settings shows the toggle that turns the interleaved list off: the reader is in the treatment arm
    /// while the experiment is on. The search language has no effect.
    public var isSettingsEntryAvailable: Bool {
        isEnabled && experimentAssignment == .treatment
    }

    /// True after the reader turns the interleaved list off in Settings. Search is lexical again, and the reader
    /// stays in the treatment arm.
    public var isTurnedOffInSettings: Bool {
        (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.semanticSearchInterleavedTurnedOff.rawValue)) ?? false
    }

    public func setTurnedOffInSettings(_ isTurnedOff: Bool) throws {
        guard let userDefaultsStore else {
            throw ExperimentError.missingUserDefaultsStore
        }

        try userDefaultsStore.save(key: WMFUserDefaultsKey.semanticSearchInterleavedTurnedOff.rawValue, value: isTurnedOff)
    }

    // MARK: - Experiment Assignment

    /// True when the experiment is on for one of the app languages.
    public var hasEligibleAppLanguage: Bool {
        WMFDataEnvironment.current.appData.appLanguages.contains { isEligible(languageCode: $0.languageCode) }
    }

    @discardableResult
    public func enrollIfNeeded() throws -> ExperimentAssignment? {
        try enroll(isEligible: hasEligibleAppLanguage)
    }

    @discardableResult
    public func enrollIfNeeded(languageCode: String) throws -> ExperimentAssignment? {
        try enroll(isEligible: isEligible(languageCode: languageCode))
    }

    private func enroll(isEligible: Bool) throws -> ExperimentAssignment? {
        stateLock.lock()
        defer { stateLock.unlock() }

        guard isEligible else {
            return nil
        }

        guard let experimentStore else {
            throw ExperimentError.missingExperimentStore
        }

        let experimentsDataController = WMFExperimentsDataController(store: experimentStore)
        if experimentsDataController.bucketForExperiment(.semanticSearchInterleaved) == nil {
            guard try isInEnrollmentShare() else {
                return nil
            }
        }

        let bucketValue = try experimentsDataController.determineBucketForExperiment(.semanticSearchInterleaved, withPercentage: Self.controlPercentage)

        guard let assignment = ExperimentAssignment(bucketValue: bucketValue) else {
            throw ExperimentError.unexpectedBucketValue
        }

        return developerSettingsForcedAssignment ?? assignment
    }

    /// True when this install can get an arm. The developer flag lets every install in.
    private func isInEnrollmentShare() throws -> Bool {
        if isEnabledInDeveloperSettings {
            return true
        }

        let enrollmentPercentage = remoteConfiguration?.enrollmentPercentage ?? 0
        guard (0...1).contains(enrollmentPercentage) else {
            return false
        }

        return try enrollmentValue() < enrollmentPercentage
    }

    /// The random value of this install, from 0 up to but not including 1. The first call makes it.
    private func enrollmentValue() throws -> Double {
        guard let userDefaultsStore else {
            throw ExperimentError.missingUserDefaultsStore
        }

        let key = WMFUserDefaultsKey.semanticSearchInterleavedEnrollmentValue.rawValue
        if let value: Double = try? userDefaultsStore.load(key: key) {
            return value
        }

        let value = Double.random(in: 0..<1)
        try userDefaultsStore.save(key: key, value: value)
        return value
    }

    public var experimentAssignment: ExperimentAssignment? {
        if let developerSettingsForcedAssignment {
            return developerSettingsForcedAssignment
        }

        guard let experimentStore else {
            return nil
        }

        let experimentsDataController = WMFExperimentsDataController(store: experimentStore)
        guard let bucketValue = experimentsDataController.bucketForExperiment(.semanticSearchInterleaved) else {
            return nil
        }

        return ExperimentAssignment(bucketValue: bucketValue)
    }

    public var experimentData: ExperimentData? {
        guard let experimentAssignment else { return nil }

        let coordinator = developerSettingsForcedAssignment == nil ? ExperimentData.coordinatorCustom : ExperimentData.coordinatorForced
        return ExperimentData(
            enrolled: Self.experimentName,
            assigned: experimentAssignment.rawValue,
            coordinator: coordinator,
            subjectId: WMFDataEnvironment.current.appInstallIDUtility?()
        )
    }

    /// The experiment that the events of the search funnel carry. Nil when no app language is a wiki of the
    /// experiment. Android has the same rule.
    public var searchEventsExperimentData: ExperimentData? {
        guard hasEligibleAppLanguage else { return nil }
        return experimentData
    }

    public func clearExperimentAssignment() throws {
        guard let experimentStore else {
            throw ExperimentError.missingExperimentStore
        }

        let experimentsDataController = WMFExperimentsDataController(store: experimentStore)
        try experimentsDataController.resetExperiment(.semanticSearchInterleaved)
        try setExposureSentCount(0)
    }

    private var developerSettingsForcedAssignment: ExperimentAssignment? {
        WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment
    }

    // MARK: - Exposure

    /// An install sends the exposure event this many times at most. Android uses the same number.
    public static let maximumExposureCount = 3

    /// True when a search on this wiki sends the exposure event. Both arms send it. An install with no arm,
    /// a reader who turned the list off in Settings, and an install at the maximum do not.
    public func shouldSendExposure(languageCode: String) -> Bool {
        isEligible(languageCode: languageCode) && experimentAssignment != nil && !isTurnedOffInSettings && exposureSentCount < Self.maximumExposureCount
    }

    public func markExposureSent() throws {
        try setExposureSentCount(exposureSentCount + 1)
    }

    private var exposureSentCount: Int {
        (try? userDefaultsStore?.load(key: WMFUserDefaultsKey.semanticSearchInterleavedExposureSentCount.rawValue)) ?? 0
    }

    private func setExposureSentCount(_ count: Int) throws {
        guard let userDefaultsStore else {
            throw ExperimentError.missingUserDefaultsStore
        }

        try userDefaultsStore.save(key: WMFUserDefaultsKey.semanticSearchInterleavedExposureSentCount.rawValue, value: count)
    }
}

private extension WMFSemanticSearchInterleavedDataController.ExperimentAssignment {
    init?(bucketValue: WMFExperimentsDataController.BucketValue) {
        switch bucketValue {
        case .semanticSearchInterleavedControl:
            self = .control
        case .semanticSearchInterleavedGroupB:
            self = .treatment
        default:
            return nil
        }
    }
}
