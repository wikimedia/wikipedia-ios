import Foundation
import Testing
@testable import WMFData
@testable import WMFDataMocks

struct WMFComicDataControllerTests {

    private func makeControllers() -> (comic: WMFComicDataController, developerSettings: WMFDeveloperSettingsDataController) {
        let developerSettings = WMFDeveloperSettingsDataController(service: nil, sharedCacheStore: WMFMockKeyValueStore(), userDefaultsStore: WMFMockKeyValueStore())
        return (WMFComicDataController(developerSettingsDataController: developerSettings), developerSettings)
    }

    @Test
    func entryPointIsHiddenByDefault() {
        let (comic, _) = makeControllers()

        #expect(comic.entryPoint == nil)
    }

    @Test
    func entryPointShowsWithoutIndicatorWhenComicIsEnabled() {
        let (comic, developerSettings) = makeControllers()
        developerSettings.enableComic = true

        #expect(comic.entryPoint == WMFComicEntryPoint(showsIndicator: false))
    }

    @Test
    func entryPointShowsIndicatorWhenForced() {
        let (comic, developerSettings) = makeControllers()
        developerSettings.enableComic = true
        developerSettings.forceComicEntryPointIndicator = true

        #expect(comic.entryPoint == WMFComicEntryPoint(showsIndicator: true))
    }

    @Test
    func forcedIndicatorDoesNotShowEntryPointWhenComicIsDisabled() {
        let (comic, developerSettings) = makeControllers()
        developerSettings.forceComicEntryPointIndicator = true

        #expect(comic.entryPoint == nil)
    }
}
