import Foundation
import Testing
@testable import WMFComponents
@testable import WMFData
@testable import WMFDataMocks

/// The Year in Review row depends on the remote config. After an update, the config can arrive after
/// Settings built its rows.
@MainActor
@Suite(.enabled(if: Locale.current.region != nil, "The Settings row needs a device region"))
struct WMFSettingsViewModelYearInReviewTests {

    private final class ConfigSource: WMFDeveloperSettingsDataControlling, @unchecked Sendable {
        // Unchecked: the test sets the config before it posts the notification.
        var featureConfig: WMFFeatureConfigResponse?
        var forceMaxArticleTabsTo5: Bool { false }
        var forceYiREntryPoint2026: Bool { false }
        var forceYiRDataState: WMFYearInReviewDataController.YiRDataState? { nil }
        var forceYiRSlidesExperience: WMFYearInReviewDataController.YiRForcedSlidesExperience? { nil }
        var forceYiR2026Announcement: Bool { false }
        func loadFeatureConfig() -> WMFFeatureConfigResponse? { featureConfig }
    }

    private static let yirRowTitle = "Year in Review row"

    private static func featureConfig() throws -> WMFFeatureConfigResponse {
        let json = #"{"commonv1": {"yirv3": [{"year": 2026, "activeStartDate": "2026-12-01T12:05:00Z", "activeEndDate": "2027-02-01T00:00:00Z", "dataStartDate": "2026-01-01T00:00:00Z", "dataEndDate": "2026-12-01T00:00:00Z", "languages": 300, "articles": 1, "savedArticlesApps": 1, "viewsApps": 1, "editsApps": 1, "editsPerMinute": 1, "averageArticlesReadPerYear": 1, "edits": 1, "editsEN": 1, "hoursReadEN": 1, "yearsReadEN": 1, "topReadEN": [], "topReadPercentages": [], "bytesAddedEN": 1, "hideCountryCodes": [], "hideDonateCountryCodes": []}]}, "iosv1": {}}"#
        return try JSONDecoder().decode(WMFFeatureConfigResponse.self, from: Data(json.utf8))
    }

    private static let strings = WMFSettingsViewModel.LocalizedStrings(settingTitle: "", doneButtonTitle: "", cancelButtonTitle: "", accountTitle: "", logInTitle: "", myLanguagesTitle: "", searchTitle: "", exploreFeedTitle: "", homeFeedTitle: "", onTitle: "", offTitle: "", yirTitle: yirRowTitle, pushNotificationsTitle: "", readingpreferences: "", articleSyncing: "", databasePopulation: "", clearCacheTitle: "", privacyHeader: "", privacyPolicyTitle: "", termsOfUseTitle: "", rateTheAppTitle: "", helpTitle: "", aboutTitle: "", safetyTitle: "")

    private func makeViewModel(configSource: ConfigSource) async throws -> WMFSettingsViewModel {
        let temporaryDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let coreDataStore = try await WMFCoreDataStore(appContainerURL: temporaryDirectory)
        let yirDataController = try WMFYearInReviewDataController(coreDataStore: coreDataStore, userDefaultsStore: WMFMockKeyValueStore(), developerSettingsDataController: configSource, experimentStore: nil, appStoreBuildNumber: nil)
        let dataController = WMFSettingsDataController(yirDataController: yirDataController, donationDataController: nil)
        return await WMFSettingsViewModel(localizedStrings: Self.strings, username: nil, tempUsername: nil, isTempAccount: false, primaryLanguage: "English", readingPreferenceTheme: "Light", dataController: dataController)
    }

    private func hasYearInReviewRow(_ viewModel: WMFSettingsViewModel) -> Bool {
        viewModel.sections.contains { section in
            section.items.contains { $0.title == Self.yirRowTitle }
        }
    }

    private func waitForYearInReviewRow(_ viewModel: WMFSettingsViewModel) async throws -> Bool {
        for _ in 0..<100 {
            if hasYearInReviewRow(viewModel) {
                return true
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    @Test
    func theRowAppearsWhenTheConfigArrivesLater() async throws {
        let configSource = ConfigSource()
        let viewModel = try await makeViewModel(configSource: configSource)
        #expect(hasYearInReviewRow(viewModel) == false)

        configSource.featureConfig = try Self.featureConfig()
        NotificationCenter.default.post(name: WMFNSNotification.yearInReviewEntryPointNeedsUpdate, object: nil)

        #expect(try await waitForYearInReviewRow(viewModel))
    }

    @Test
    func theRowShowsWhenTheConfigIsAlreadyThere() async throws {
        let configSource = ConfigSource()
        configSource.featureConfig = try Self.featureConfig()

        let viewModel = try await makeViewModel(configSource: configSource)

        #expect(hasYearInReviewRow(viewModel))
    }
}
