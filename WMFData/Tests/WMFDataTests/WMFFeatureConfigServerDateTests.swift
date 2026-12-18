import Foundation
import Testing
@testable import WMFData
@testable import WMFDataMocks

struct WMFFeatureConfigServerDateTests {

    private func fetchedServerDate(dateHeader: String?) async -> Date? {
        WMFDataEnvironment.current.appData = WMFAppData(appLanguages: [WMFLanguage(languageCode: "en", languageVariantCode: nil)])
        let headers = dateHeader.map { ["date": $0] } ?? [:]
        let service = WMFMockBasicService(jsonResourceName: "feature-get-config", responseHeaders: headers)
        let developerSettings = WMFDeveloperSettingsDataController(service: service, sharedCacheStore: WMFMockKeyValueStore(), userDefaultsStore: WMFMockKeyValueStore())

        let error: Error? = await withCheckedContinuation { continuation in
            developerSettings.fetchFeatureConfig { continuation.resume(returning: $0) }
        }
        #expect(error == nil)
        return developerSettings.loadFeatureConfig()?.serverDate
    }

    @Test
    func fetchKeepsTheServerDateFromTheDateHeader() async {
        let serverDate = await fetchedServerDate(dateHeader: "Wed, 16 Dec 2026 12:30:00 GMT")

        #expect(serverDate == DateFormatter.mediaWikiAPIDateFormatter.date(from: "2026-12-16T12:30:00Z"))
    }

    @Test
    func fetchHasNoServerDateWithoutADateHeader() async {
        let serverDate = await fetchedServerDate(dateHeader: nil)

        #expect(serverDate == nil)
    }

    @Test
    func fetchHasNoServerDateForAnUnreadableDateHeader() async {
        let serverDate = await fetchedServerDate(dateHeader: "yesterday")

        #expect(serverDate == nil)
    }
}
