import XCTest
@testable import WMFData
@testable import WMFDataMocks

final class WMFYearInReviewMinAppVersionTests: XCTestCase {

    private final class MockDeveloperSettingsDataController: WMFDeveloperSettingsDataControlling {
        var forceYiREntryPoint2026 = false
        var forceYiRDataState: WMFYearInReviewDataController.YiRDataState?
        var forceYiRSlidesExperience: WMFYearInReviewDataController.YiRForcedSlidesExperience?
        var forceMaxArticleTabsTo5: Bool { false }
        var forceYiR2026Announcement = false
        var yirMinAppVersion: Int?
        func loadFeatureConfig() -> WMFFeatureConfigResponse? {
            WMFFeatureConfigResponse(common: WMFFeatureConfigResponse.Common(yir: [.testConfig]), ios: WMFFeatureConfigResponse.IOS(hCaptcha: nil, yirMinAppVersion: yirMinAppVersion))
        }
    }

    private var store: WMFCoreDataStore!
    private var developerSettings: MockDeveloperSettingsDataController!

    override func setUp() async throws {
        try await super.setUp()
        let temporaryDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = try await WMFCoreDataStore(appContainerURL: temporaryDirectory)
        developerSettings = MockDeveloperSettingsDataController()
    }

    private func dataController(appStoreBuildNumber: Int?) throws -> WMFYearInReviewDataController {
        try WMFYearInReviewDataController(coreDataStore: store, userDefaultsStore: WMFMockKeyValueStore(), developerSettingsDataController: developerSettings, appStoreBuildNumber: appStoreBuildNumber)
    }

    // MARK: - Gate

    func testBuildAtOrAboveMinimumShowsYearInReview() throws {
        developerSettings.yirMinAppVersion = 6220

        XCTAssertNotNil(try dataController(appStoreBuildNumber: 6220).config)
        XCTAssertNotNil(try dataController(appStoreBuildNumber: 6221).config)
        XCTAssertTrue(try dataController(appStoreBuildNumber: 6220).shouldShowYearInReviewEntryPoint(countryCode: "US"))
    }

    func testBuildBelowMinimumHidesYearInReview() throws {
        developerSettings.yirMinAppVersion = 6220
        let dataController = try dataController(appStoreBuildNumber: 6219)

        XCTAssertNil(dataController.config)
        XCTAssertFalse(dataController.shouldShowYearInReviewEntryPoint(countryCode: "US"))
        XCTAssertFalse(dataController.shouldShowYearInReviewSettingsItem(countryCode: "US"))
    }

    func testMissingMinimumHidesYearInReviewInTheAppStoreApp() throws {
        developerSettings.yirMinAppVersion = nil

        XCTAssertNil(try dataController(appStoreBuildNumber: 6220).config)
    }

    func testOtherBuildsIgnoreTheMinimum() throws {
        developerSettings.yirMinAppVersion = 6220
        XCTAssertNotNil(try dataController(appStoreBuildNumber: nil).config)

        developerSettings.yirMinAppVersion = nil
        XCTAssertNotNil(try dataController(appStoreBuildNumber: nil).config)
    }

    func testDeveloperForceFlagSkipsTheMinimum() throws {
        developerSettings.yirMinAppVersion = 6220
        developerSettings.forceYiREntryPoint2026 = true

        XCTAssertNotNil(try dataController(appStoreBuildNumber: 1).config)
    }

    // MARK: - Build number

    private func bundle(identifier: String, build: String) throws -> Bundle {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).bundle")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let info: [String: Any] = ["CFBundleIdentifier": identifier, "CFBundleVersion": build, "CFBundlePackageType": "BNDL"]
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: url.appendingPathComponent("Info.plist"))
        return try XCTUnwrap(Bundle(url: url))
    }

    func testAppStoreBuildNumberReadsOnlyTheAppStoreApp() throws {
        XCTAssertEqual(WMFYearInReviewDataController.appStoreBuildNumber(bundle: try bundle(identifier: "org.wikimedia.wikipedia", build: "6220")), 6220)
        XCTAssertNil(WMFYearInReviewDataController.appStoreBuildNumber(bundle: try bundle(identifier: "org.wikimedia.wikipedia.tfalpha", build: "1970")))
        XCTAssertNil(WMFYearInReviewDataController.appStoreBuildNumber(bundle: try bundle(identifier: "org.wikimedia.wikipedia.tfbeta", build: "6220")))
        XCTAssertNil(WMFYearInReviewDataController.appStoreBuildNumber(bundle: try bundle(identifier: "org.wikimedia.wikipedia", build: "0")))
    }

    // MARK: - Decoding

    func testDecodesMinimumFromIOSConfig() throws {
        let json = #"{"commonv1": {"yirv2": []}, "iosv1": {"yirMinAppVersion": 6194}, "androidv1": {"yirMinAppVersion": 50610}}"#
        let config = try JSONDecoder().decode(WMFFeatureConfigResponse.self, from: Data(json.utf8))
        XCTAssertEqual(config.ios.yirMinAppVersion, 6194)

        let reencoded = try JSONDecoder().decode(WMFFeatureConfigResponse.self, from: JSONEncoder().encode(config))
        XCTAssertEqual(reencoded.ios.yirMinAppVersion, 6194)
    }
}
