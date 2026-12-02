import Foundation
import Testing
import WMFDataTestSupport
@testable import WMFData
@testable import WMFDataMocks

@Suite(.serialized)
final class WMFDeveloperSettingsDataControllerTests {

    private let fixture = WMFDataTestFixture()

    @Test
    func fetchFeatureConfigAndLoad() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            let controller = WMFDeveloperSettingsDataController()

            try await controller.fetchFeatureConfig()

            let config = try #require(controller.loadFeatureConfig())
            let yirConfig = try #require(config.common.yir(year: 2025))

            #expect(yirConfig.year == 2025)
            #expect(yirConfig.activeStartDateString == "2025-12-01T00:00:00Z")
            #expect(yirConfig.activeEndDateString == "2026-02-01T00:00:00Z")
            #expect(yirConfig.dataStartDateString == "2025-01-01T00:00:00Z")
            #expect(yirConfig.dataEndDateString == "2025-12-01T00:00:00Z")
            #expect(yirConfig.languages == 300)
            #expect(yirConfig.articles == 10000000)
            #expect(yirConfig.savedArticlesApps == 37574993)
            // The mock config has no volunteer editors value, the same as the 2025 config.
            #expect(yirConfig.volunteerEditors == nil)
            #expect(yirConfig.viewsApps == 1000000000)
            #expect(yirConfig.editsApps == 124356)
            #expect(yirConfig.editsPerMinute == 342)
            #expect(yirConfig.averageArticlesReadPerYear == 335)
            #expect(yirConfig.edits == 81987181)
            #expect(yirConfig.editsEN == 31000000)
            #expect(yirConfig.bytesAddedEN == 1000000000)
            #expect(yirConfig.hoursReadEN == 2423171000)
            #expect(yirConfig.yearsReadEN == 275000)
            #expect(yirConfig.topReadEN.count == 5)
            #expect(yirConfig.topReadPercentages.count == 8)
            #expect(yirConfig.hideCountryCodes.count == 22)
            #expect(yirConfig.hideDonateCountryCodes.count == 30)
            #expect(config.ios.visualEditorEnabled == true)
            #expect(controller.isVisualEditorEnabled)
        }
    }

    @Test
    func visualEditorIsDisabledWithoutAFeatureConfig() async {
        await fixture.withConfiguredEnvironment(configure: configureRequestRecordingEnvironment) {
            let controller = WMFDeveloperSettingsDataController()

            #expect(controller.loadFeatureConfig() == nil)
            #expect(controller.isVisualEditorEnabled == false)
        }
    }

    /// Older apps read `yir` or `yirv2`. This app reads only `yirv3`, so entries in the older keys do not count.
    @Test
    func yearInReviewEntriesComeOnlyFromYirV3() throws {
        let entry = #"{"year": 2026, "activeStartDate": "2026-12-02T18:00:00Z", "activeEndDate": "2027-02-01T00:00:00Z", "dataStartDate": "2026-01-01T00:00:00Z", "dataEndDate": "2026-12-01T00:00:00Z", "languages": 300, "articles": 1, "savedArticlesApps": 1, "viewsApps": 1, "editsApps": 1, "editsPerMinute": 1, "averageArticlesReadPerYear": 1, "edits": 1, "editsEN": 1, "hoursReadEN": 1, "yearsReadEN": 1, "topReadEN": [], "topReadPercentages": [], "bytesAddedEN": 1, "hideCountryCodes": [], "hideDonateCountryCodes": []}"#

        let v3 = try JSONDecoder().decode(WMFFeatureConfigResponse.self, from: Data(#"{"commonv1": {"yir": [], "yirv2": [], "yirv3": [\#(entry)]}, "iosv1": {}}"#.utf8))
        let v2Only = try JSONDecoder().decode(WMFFeatureConfigResponse.self, from: Data(#"{"commonv1": {"yir": [], "yirv2": [\#(entry)]}, "iosv1": {}}"#.utf8))
        let v1Only = try JSONDecoder().decode(WMFFeatureConfigResponse.self, from: Data(#"{"commonv1": {"yir": [\#(entry)]}, "iosv1": {}}"#.utf8))

        #expect(v3.common.yir(year: 2026)?.languages == 300)
        #expect(v2Only.common.yir.isEmpty)
        // The test wiki config has only `yir`. The other features still get their settings.
        #expect(v1Only.common.yir.isEmpty)
    }

    @Test
    func visualEditorIsDisabledWhenTheFeatureConfigOmitsTheKey() throws {
        let json = Data("""
        {"commonv1": {"yir": []}, "iosv1": {}}
        """.utf8)

        let config = try JSONDecoder().decode(WMFFeatureConfigResponse.self, from: json)

        #expect(config.ios.visualEditorEnabled == nil)
        #expect(config.ios.hCaptcha == nil)
    }

    @Test
    func useTestWikiDonateConfigsSwitchesTheDonateConfigsEnvironment() async {
        await fixture.withConfiguredEnvironment(configure: configureRequestRecordingEnvironment) {
            let controller = WMFDeveloperSettingsDataController.shared

            #expect(controller.donateConfigsServiceEnvironment == WMFDataEnvironment.current.serviceEnvironment)

            controller.useTestWikiDonateConfigs = true

            #expect(controller.donateConfigsServiceEnvironment == .staging)
            #expect(URL.donateConfigURL(environment: controller.donateConfigsServiceEnvironment)?.host == "test.wikipedia.org")
            #expect(URL.fundraisingCampaignConfigURL(environment: controller.donateConfigsServiceEnvironment)?.host == "test.wikipedia.org")
        }
    }

    @Test
    func useTestWikiDonateConfigsRoutesTheConfigFetches() async {
        await fixture.withConfiguredEnvironment(configure: configureRequestRecordingEnvironment) {
            WMFDeveloperSettingsDataController.shared.useTestWikiDonateConfigs = true
            requestRecordingService.requestedURLs = []

            WMFFundraisingCampaignDataController.shared.fetchConfig(countryCode: "NL", currentDate: Date()) { _ in }
            WMFDonateDataController.shared.fetchConfigs(for: "NL") { _ in }

            let hosts = requestRecordingService.requestedURLs.compactMap { $0.host }
            #expect(hosts.contains("test.wikipedia.org"))
            #expect(hosts.filter { $0 == "test.wikipedia.org" }.count == 2)
            #expect(hosts.contains("payments.wikimedia.org"))
            #expect(hosts.contains("donate.wikimedia.org") == false)

            WMFDeveloperSettingsDataController.shared.useTestWikiDonateConfigs = false
            requestRecordingService.requestedURLs = []

            WMFFundraisingCampaignDataController.shared.fetchConfig(countryCode: "NL", currentDate: Date()) { _ in }
            WMFDonateDataController.shared.fetchConfigs(for: "NL") { _ in }

            let productionHosts = requestRecordingService.requestedURLs.compactMap { $0.host }
            #expect(productionHosts.filter { $0 == "donate.wikimedia.org" }.count == 2)
            #expect(productionHosts.contains("test.wikipedia.org") == false)
        }
    }

    @Test
    func togglingUseTestWikiDonateConfigsRefetchesTheCampaignConfig() async {
        await fixture.withConfiguredEnvironment(configure: configureRequestRecordingEnvironment) {
            WMFDeveloperSettingsDataController.shared.useTestWikiDonateConfigs = true

            let campaignConfigURLs = requestRecordingService.requestedURLs.filter { $0.path == "/wiki/MediaWiki:AppsCampaignConfig.json" }
            #expect(campaignConfigURLs.count == 1)
            #expect(campaignConfigURLs.first?.host == "test.wikipedia.org")

            requestRecordingService.requestedURLs = []
            WMFDeveloperSettingsDataController.shared.useTestWikiDonateConfigs = false

            let productionCampaignConfigURLs = requestRecordingService.requestedURLs.filter { $0.path == "/wiki/MediaWiki:AppsCampaignConfig.json" }
            #expect(productionCampaignConfigURLs.count == 1)
            #expect(productionCampaignConfigURLs.first?.host == "donate.wikimedia.org")
        }
    }

    @Test
    func togglingUseTestWikiDonateConfigsClearsTheCachedConfigs() async {
        await fixture.withConfiguredEnvironment(configure: configureRequestRecordingEnvironment) {
            let sharedCacheStore = WMFDataEnvironment.current.sharedCacheStore
            try? sharedCacheStore?.save(key: "Donor Experience", "AppsCampaignConfig", value: "cached")
            try? sharedCacheStore?.save(key: "Donor Experience", "AppsDonationConfig", value: "cached")
            try? sharedCacheStore?.save(key: "Donor Experience", "PaymentMethods", value: "cached")

            WMFDeveloperSettingsDataController.shared.useTestWikiDonateConfigs = true

            let campaignConfig: String? = try? sharedCacheStore?.load(key: "Donor Experience", "AppsCampaignConfig")
            let donateConfig: String? = try? sharedCacheStore?.load(key: "Donor Experience", "AppsDonationConfig")
            let paymentMethods: String? = try? sharedCacheStore?.load(key: "Donor Experience", "PaymentMethods")
            #expect(campaignConfig == nil)
            #expect(donateConfig == nil)
            #expect(paymentMethods == nil)
        }
    }

    @Test
    func forceYiREntryPoint2026SkipsOnlyTheStartDate() async {
        await fixture.withConfiguredEnvironment(configure: configureRequestRecordingEnvironment) {
            let dateFormatter = DateFormatter.mediaWikiAPIDateFormatter
            let common = WMFFeatureConfigResponse.Common.YearInReview.testConfig
            let config = WMFFeatureConfigResponse.Common.YearInReview(year: 2026, activeStartDateString: "2026-12-02T20:00:00Z", activeEndDateString: "2027-02-01T00:00:00Z", dataStartDateString: common.dataStartDateString, dataEndDateString: common.dataEndDateString, languages: common.languages, articles: common.articles, savedArticlesApps: common.savedArticlesApps, volunteerEditors: common.volunteerEditors, viewsApps: common.viewsApps, editsApps: common.editsApps, editsPerMinute: common.editsPerMinute, averageArticlesReadPerYear: common.averageArticlesReadPerYear, edits: common.edits, editsEN: common.editsEN, hoursReadEN: common.hoursReadEN, yearsReadEN: common.yearsReadEN, topReadEN: common.topReadEN, topReadPercentages: common.topReadPercentages, bytesAddedEN: common.bytesAddedEN, hideCountryCodes: common.hideCountryCodes, hideDonateCountryCodes: common.hideDonateCountryCodes)
            let beforeStart = dateFormatter.date(from: "2026-10-01T00:00:00Z")!
            let afterEnd = dateFormatter.date(from: "2027-02-01T00:00:01Z")!

            WMFDeveloperSettingsDataController.shared.developerSettingsEnableDeveloperMode = true
            WMFDeveloperSettingsDataController.shared.forceYiREntryPoint2026 = false
            #expect(config.isActive(for: beforeStart) == false)

            WMFDeveloperSettingsDataController.shared.forceYiREntryPoint2026 = true
            #expect(config.isActive(for: beforeStart))
            #expect(config.isActive(for: afterEnd) == false)
        }
    }

    /// Like Android, the last fetched config does not expire. The app fetches a new one when its
    /// version changes.
    @Test
    func aFeatureConfigCachedLongAgoIsStillUsed() async {
        await fixture.withConfiguredEnvironment(configure: configureRequestRecordingEnvironment) {
            let ios = WMFFeatureConfigResponse.IOS(hCaptcha: nil, visualEditorEnabled: true)
            let cachedDate = Date(timeIntervalSinceNow: -30 * 24 * 60 * 60)
            let config = WMFFeatureConfigResponse(common: WMFFeatureConfigResponse.Common(yir: []), ios: ios, cachedDate: cachedDate)
            try? WMFDataEnvironment.current.sharedCacheStore?.save(key: "Developer Settings", "AppsFeatureConfig", value: config)

            let controller = WMFDeveloperSettingsDataController()

            #expect(controller.loadFeatureConfig() != nil)
            #expect(controller.isVisualEditorEnabled)
        }
    }

    @Test
    func yearInReviewForceSettingsWorkOnlyInDeveloperMode() async {
        await fixture.withConfiguredEnvironment(configure: configureRequestRecordingEnvironment) {
            let controller = WMFDeveloperSettingsDataController()
            controller.forceYiREntryPoint2026 = true
            controller.forceYiR2026Announcement = true
            controller.forceYiRDataState = .lowData
            controller.forceYiRSlidesExperience = .collective
            controller.forceYiREndCardsExperimentAssignment = .groupB

            controller.developerSettingsEnableDeveloperMode = false

            #expect(controller.forceYiREntryPoint2026 == false)
            #expect(controller.forceYiR2026Announcement == false)
            #expect(controller.forceYiRDataState == nil)
            #expect(controller.forceYiRSlidesExperience == nil)
            #expect(controller.forceYiREndCardsExperimentAssignment == nil)

            // The saved values stay, so they work again in developer mode.
            controller.developerSettingsEnableDeveloperMode = true

            #expect(controller.forceYiREntryPoint2026)
            #expect(controller.forceYiR2026Announcement)
            #expect(controller.forceYiRDataState == .lowData)
            #expect(controller.forceYiRSlidesExperience == .collective)
            #expect(controller.forceYiREndCardsExperimentAssignment == .groupB)
        }
    }

    /// The Activity tab card, the badge and the Settings row update when developer mode changes,
    /// because the Year in Review force settings depend on it.
    @Test
    func changingDeveloperModeUpdatesTheYearInReviewEntryPoints() async {
        await fixture.withConfiguredEnvironment(configure: configureRequestRecordingEnvironment) {
            let controller = WMFDeveloperSettingsDataController()
            let receivedNames = WMFLockIsolated<[Notification.Name]>([])
            let names = [WMFNSNotification.yearInReviewEntryPointNeedsUpdate, WMFNSNotification.yearInReviewActivityTabBadgeNeedsUpdate]
            let observers = names.map { name in
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { notification in
                    receivedNames.withLock { $0.append(notification.name) }
                }
            }
            defer { observers.forEach { NotificationCenter.default.removeObserver($0) } }

            controller.developerSettingsEnableDeveloperMode = true
            let afterTurningOn = receivedNames.value
            receivedNames.withLock { $0 = [] }
            controller.developerSettingsEnableDeveloperMode = false
            let afterTurningOff = receivedNames.value

            for name in names {
                #expect(afterTurningOn.contains(name), "\(name.rawValue)")
                #expect(afterTurningOff.contains(name), "\(name.rawValue)")
            }
        }
    }

    private let requestRecordingService = WMFRequestRecordingMockService()

    private func configureRequestRecordingEnvironment() async {
        WMFDataEnvironment.current.userDefaultsStore = WMFMockKeyValueStore()
        WMFDataEnvironment.current.sharedCacheStore = WMFMockKeyValueStore()
        WMFDataEnvironment.current.basicService = requestRecordingService
        WMFDataEnvironment.current.appData = WMFAppData(appLanguages: [WMFLanguage(languageCode: "en", languageVariantCode: nil)])
        WMFDataEnvironment.current.serviceEnvironment = .production
    }

    private func configureEnvironment() async {
        WMFDataEnvironment.current.basicService = WMFFeatureConfigRequestMockService()
        WMFDataEnvironment.current.userDefaultsStore = WMFMockKeyValueStore()
        WMFDataEnvironment.current.sharedCacheStore = WMFMockKeyValueStore()
        WMFDataEnvironment.current.serviceEnvironment = .production
        WMFDataEnvironment.current.appData = WMFAppData(appLanguages: [WMFLanguage(languageCode: "en", languageVariantCode: nil)])
    }
}

private final class WMFFeatureConfigRequestMockService: WMFService {
    func perform<R: WMFServiceRequest>(request: R, completion: @escaping (Result<Data, Error>) -> Void) {
        completion(.failure(WMFServiceError.unexpectedResponse))
    }

    func perform<R: WMFServiceRequest>(request: R, completion: @escaping (Result<[String: Any]?, Error>) -> Void) {
        completion(.failure(WMFServiceError.unexpectedResponse))
    }

    func performDecodableGET<R: WMFServiceRequest, T: Decodable>(request: R, completion: @escaping (Result<T, Error>) -> Void) {
        guard isFeatureConfigRequest(request) else {
            completion(.failure(WMFServiceError.unexpectedResponse))
            return
        }

        WMFMockBasicService(jsonResourceName: "feature-get-config").performDecodableGET(request: request, completion: completion)
    }

    func performDecodablePOST<R: WMFServiceRequest, T: Decodable>(request: R, completion: @escaping (Result<T, Error>) -> Void) {
        completion(.failure(WMFServiceError.unexpectedResponse))
    }

    func clearCachedData() {}

    private func isFeatureConfigRequest(_ request: WMFServiceRequest) -> Bool {
        request.method == .GET &&
            (isProductionFeatureConfigRequest(request) || isStagingFeatureConfigRequest(request))
    }

    private func isProductionFeatureConfigRequest(_ request: WMFServiceRequest) -> Bool {
        request.url?.host == "en.wikipedia.org" &&
            request.url?.path == "/api/rest_v1/feed/configuration"
    }

    private func isStagingFeatureConfigRequest(_ request: WMFServiceRequest) -> Bool {
        guard let url = request.url,
              url.host == "test.wikipedia.org",
              url.path == "/wiki/MediaWiki:AppsFeatureConfig.json",
              let queryItems = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            return false
        }

        return queryItems.contains(URLQueryItem(name: "action", value: "raw"))
    }
}

private extension WMFDeveloperSettingsDataController {
    func fetchFeatureConfig() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            fetchFeatureConfig { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }
}

private final class WMFRequestRecordingMockService: WMFService {

    private enum RecordingError: Error {
        case stubbedFailure
    }

    var requestedURLs: [URL] = []

    func perform<R: WMFServiceRequest>(request: R, completion: @escaping (Result<Data, Error>) -> Void) {
        record(request)
        completion(.failure(RecordingError.stubbedFailure))
    }

    func perform<R: WMFServiceRequest>(request: R, completion: @escaping (Result<[String: Any]?, Error>) -> Void) {
        record(request)
        completion(.failure(RecordingError.stubbedFailure))
    }

    func performDecodableGET<R: WMFServiceRequest, T: Decodable>(request: R, completion: @escaping (Result<T, Error>) -> Void) {
        record(request)
        completion(.failure(RecordingError.stubbedFailure))
    }

    func performDecodablePOST<R: WMFServiceRequest, T: Decodable>(request: R, completion: @escaping (Result<T, Error>) -> Void) {
        record(request)
        completion(.failure(RecordingError.stubbedFailure))
    }

    func clearCachedData() {}

    private func record<R: WMFServiceRequest>(_ request: R) {
        if let url = request.url {
            requestedURLs.append(url)
        }
    }
}
