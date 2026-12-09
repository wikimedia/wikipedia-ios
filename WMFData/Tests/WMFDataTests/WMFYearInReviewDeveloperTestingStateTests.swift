import Foundation
import Testing
@testable import WMFData
@testable import WMFDataMocks

struct WMFYearInReviewDeveloperTestingStateTests {

    private let seenKeys: [WMFUserDefaultsKey] = [
        .seenYearInReview2026FeatureAnnouncement,
        .seenYearInReview2026IntroSlide,
        .seenYearInReview2026SwipeOnboarding,
        .yearInReview2026SurveyPresented,
        .tappedYIR2026,
        .tappedActivityTabYIR
    ]

    private func saveSeenState(_ store: WMFMockKeyValueStore) throws {
        for key in seenKeys {
            try store.save(key: key.rawValue, value: true)
        }
    }

    private func savedBool(_ store: WMFMockKeyValueStore, _ key: WMFUserDefaultsKey) -> Bool? {
        try? store.load(key: key.rawValue)
    }

    @Test
    func aDeviceWithAForceSettingLosesTheForceSettingsAndTheSeenState() throws {
        let store = WMFMockKeyValueStore()
        try saveSeenState(store)
        try store.save(key: WMFUserDefaultsKey.developerSettingsForceYiREntryPoint2026.rawValue, value: true)
        try store.save(key: WMFUserDefaultsKey.developerSettingsForceYiR2026Announcement.rawValue, value: true)
        try store.save(key: WMFUserDefaultsKey.developerSettingsForceYiRDataState.rawValue, value: "low-data")
        try store.save(key: WMFUserDefaultsKey.developerSettingsForceYiRSlidesExperience.rawValue, value: "collective")
        try store.save(key: WMFUserDefaultsKey.developerSettingsForceYiREndCardsExperimentAssignment.rawValue, value: "groupB")
        try store.save(key: WMFUserDefaultsKey.yearInReviewSettingsIsEnabled.rawValue, value: false)
        try store.save(key: WMFUserDefaultsKey.developerSettingsEnableDeveloperMode.rawValue, value: true)

        WMFYearInReviewDataController.resetDeveloperTestingStateIfNeeded(userDefaultsStore: store)

        for key in seenKeys {
            #expect(savedBool(store, key) == nil, "\(key.rawValue)")
        }
        #expect(savedBool(store, .developerSettingsForceYiREntryPoint2026) == nil)
        #expect(savedBool(store, .developerSettingsForceYiR2026Announcement) == nil)
        let dataState: String? = try? store.load(key: WMFUserDefaultsKey.developerSettingsForceYiRDataState.rawValue)
        let slides: String? = try? store.load(key: WMFUserDefaultsKey.developerSettingsForceYiRSlidesExperience.rawValue)
        let endCards: String? = try? store.load(key: WMFUserDefaultsKey.developerSettingsForceYiREndCardsExperimentAssignment.rawValue)
        #expect(dataState == nil)
        #expect(slides == nil)
        #expect(endCards == nil)

        // The opt-out and developer mode are the user's own choices, so they stay.
        #expect(savedBool(store, .yearInReviewSettingsIsEnabled) == false)
        #expect(savedBool(store, .developerSettingsEnableDeveloperMode) == true)
    }

    /// The key exists after the toggle was changed once, also when it is off now.
    @Test
    func aForceSettingThatIsOffAlsoCounts() throws {
        let store = WMFMockKeyValueStore()
        try saveSeenState(store)
        try store.save(key: WMFUserDefaultsKey.developerSettingsForceYiREntryPoint2026.rawValue, value: false)

        WMFYearInReviewDataController.resetDeveloperTestingStateIfNeeded(userDefaultsStore: store)

        #expect(savedBool(store, .seenYearInReview2026FeatureAnnouncement) == nil)
        #expect(savedBool(store, .tappedActivityTabYIR) == nil)
    }

    @Test
    func aDeviceWithoutAForceSettingKeepsTheSeenState() throws {
        let store = WMFMockKeyValueStore()
        try saveSeenState(store)

        WMFYearInReviewDataController.resetDeveloperTestingStateIfNeeded(userDefaultsStore: store)

        for key in seenKeys {
            #expect(savedBool(store, key) == true, "\(key.rawValue)")
        }
    }

    @Test
    func theResetRunsOnlyOnce() throws {
        let store = WMFMockKeyValueStore()
        try store.save(key: WMFUserDefaultsKey.developerSettingsForceYiREntryPoint2026.rawValue, value: true)
        WMFYearInReviewDataController.resetDeveloperTestingStateIfNeeded(userDefaultsStore: store)

        // Later testing with the force setting is not undone on the next launch.
        try saveSeenState(store)
        try store.save(key: WMFUserDefaultsKey.developerSettingsForceYiREntryPoint2026.rawValue, value: true)
        WMFYearInReviewDataController.resetDeveloperTestingStateIfNeeded(userDefaultsStore: store)

        #expect(savedBool(store, .developerSettingsForceYiREntryPoint2026) == true)
        #expect(savedBool(store, .seenYearInReview2026FeatureAnnouncement) == true)
    }

    @Test
    func theDeveloperSettingsResetClearsOnlyTheSeenState() async throws {
        let temporaryDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let coreDataStore = try await WMFCoreDataStore(appContainerURL: temporaryDirectory)
        let store = WMFMockKeyValueStore()
        try saveSeenState(store)
        try store.save(key: WMFUserDefaultsKey.developerSettingsForceYiREntryPoint2026.rawValue, value: true)
        try store.save(key: WMFUserDefaultsKey.yearInReviewSettingsIsEnabled.rawValue, value: true)
        let dataController = try WMFYearInReviewDataController(coreDataStore: coreDataStore, userDefaultsStore: store)

        try dataController.resetSeenState2026()

        for key in seenKeys {
            #expect(savedBool(store, key) == nil, "\(key.rawValue)")
        }
        #expect(savedBool(store, .developerSettingsForceYiREntryPoint2026) == true)
        #expect(savedBool(store, .yearInReviewSettingsIsEnabled) == true)
    }
}
