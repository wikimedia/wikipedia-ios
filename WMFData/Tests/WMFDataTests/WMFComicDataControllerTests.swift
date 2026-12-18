import Foundation
import Testing
@testable import WMFData
@testable import WMFDataMocks

struct WMFComicDataControllerTests {

    /// Builds the controllers on mock stores. `comicsConfig` is cached as the remote feature config's `wikiComics`.
    private func makeControllers(comicsConfig: WMFComicsConfig? = nil) throws -> (comic: WMFComicDataController, developerSettings: WMFDeveloperSettingsDataController) {
        let sharedCacheStore = WMFMockKeyValueStore()
        let featureConfig = WMFFeatureConfigResponse(common: WMFFeatureConfigResponse.Common(yir: []), ios: WMFFeatureConfigResponse.IOS(hCaptcha: nil, wikiComics: comicsConfig))
        try sharedCacheStore.save(key: WMFDeveloperSettingsDataController.cacheDirectoryName, WMFDeveloperSettingsDataController.cacheFeatureConfigFileName, value: featureConfig)
        let developerSettings = WMFDeveloperSettingsDataController(service: nil, sharedCacheStore: sharedCacheStore, userDefaultsStore: WMFMockKeyValueStore())
        return (WMFComicDataController(developerSettingsDataController: developerSettings), developerSettings)
    }

    @Test
    func entryPointIsHiddenByDefault() throws {
        let (comic, _) = try makeControllers()

        #expect(comic.entryPoint == nil)
    }

    @Test
    func entryPointShowsWithoutIndicatorWhenComicIsEnabled() throws {
        let (comic, developerSettings) = try makeControllers()
        developerSettings.enableComic = true

        #expect(comic.entryPoint == WMFComicEntryPoint(showsIndicator: false))
    }

    @Test
    func entryPointShowsIndicatorWhenForced() throws {
        let (comic, developerSettings) = try makeControllers()
        developerSettings.enableComic = true
        developerSettings.forceComicEntryPointIndicator = true

        #expect(comic.entryPoint == WMFComicEntryPoint(showsIndicator: true))
    }

    @Test
    func forcedIndicatorDoesNotShowEntryPointWhenComicIsDisabled() throws {
        let (comic, developerSettings) = try makeControllers()
        developerSettings.forceComicEntryPointIndicator = true

        #expect(comic.entryPoint == nil)
    }

    // MARK: - Content

    private let comicsConfig = WMFComicsConfig(enabled: true, version: 2, series: [
        WMFComicsConfig.Series(id: "remote", title: "Remote", coverImageURL: URL(string: "https://example.org/cover.jpg")!, episodes: [
            WMFComicsConfig.Episode(releaseDate: Date(timeIntervalSince1970: 1_800_000_000), title: "E", description: "D", pages: [WMFComicsConfig.Page(imageURL: URL(string: "https://example.org/p.jpg")!)])
        ])
    ])

    @Test
    func comicsAreNilWithoutRemoteContent() throws {
        let (comic, developerSettings) = try makeControllers(comicsConfig: nil)
        developerSettings.enableComic = true

        #expect(comic.comics == nil)
    }

    @Test
    func comicsComeFromTheFeatureConfig() throws {
        let (comic, developerSettings) = try makeControllers(comicsConfig: comicsConfig)
        developerSettings.enableComic = true

        #expect(comic.comics == comicsConfig)
    }

    @Test
    func comicsAreNilWhenTheRemoteKillSwitchIsOff() throws {
        let disabledConfig = WMFComicsConfig(enabled: false, version: 1, series: comicsConfig.series)
        let (comic, developerSettings) = try makeControllers(comicsConfig: disabledConfig)
        developerSettings.enableComic = true

        #expect(comic.comics == nil)
    }

    @Test
    func comicsComeFromTheBundledJSONWhenLocalConfigIsUsed() throws {
        let (comic, developerSettings) = try makeControllers(comicsConfig: comicsConfig)
        developerSettings.enableComic = true
        developerSettings.useLocalComicConfig = true

        let comics = try #require(comic.comics)
        #expect(comics != comicsConfig)
        #expect(comics.series.first?.id == "revision-history")
        #expect(comics.series.first?.episodes.count == 10)
        #expect(comics.series.first?.episodes.first?.pages.count == 5)
        #expect(comics.series.first?.episodes.first?.releaseDate == DateFormatter.mediaWikiAPIDateFormatter.date(from: "2026-11-04T00:00:00Z"))
    }

    @Test
    func comicsOnlyUseTheRemoteConfigWhenLocalConfigIsOff() throws {
        let (comic, developerSettings) = try makeControllers(comicsConfig: nil)
        developerSettings.enableComic = true

        #expect(comic.comics == nil)
    }

    @Test
    func comicsAreNilWhenComicIsDisabledEvenWithRemoteContent() throws {
        let (comic, _) = try makeControllers(comicsConfig: comicsConfig)

        #expect(comic.comics == nil)
    }

    @Test
    func useLocalComicConfigDoesNothingWhenComicIsDisabled() throws {
        let (comic, developerSettings) = try makeControllers(comicsConfig: nil)
        developerSettings.useLocalComicConfig = true

        #expect(comic.comics == nil)
    }

    @Test
    func featureConfigDecodesWikiComics() throws {
        let json = """
        {"commonv1": {}, "iosv1": {"wikiComics": {"enabled": true, "version": 1, "series": [
          {"id": "s", "title": "T", "coverImageUrl": "https://example.org/c.jpg", "episodes": [
            {"releaseDate": "2026-12-01T00:00:00Z", "title": "E", "description": "D", "pages": [{"imageUrl": "https://example.org/a.jpg"}]}
          ]}
        ]}}}
        """
        let response = try JSONDecoder().decode(WMFFeatureConfigResponse.self, from: Data(json.utf8))

        let series = try #require(response.ios.wikiComics?.series.first)
        #expect(series.coverImageURL == URL(string: "https://example.org/c.jpg"))
        #expect(series.subtitle == nil)
        #expect(series.episodes.first?.releaseDate == DateFormatter.mediaWikiAPIDateFormatter.date(from: "2026-12-01T00:00:00Z"))
        #expect(series.episodes.first?.pages.first?.imageURL == URL(string: "https://example.org/a.jpg"))
        #expect(series.episodes.first?.pages.first?.altText == nil)
    }

    @Test
    func wikiComicsWithoutARequiredFieldIsDropped() throws {
        // The page has no imageUrl.
        let json = """
        {"commonv1": {}, "iosv1": {"wikiComics": {"enabled": true, "version": 1, "series": [
          {"id": "s", "title": "T", "coverImageUrl": "https://example.org/c.jpg", "episodes": [
            {"releaseDate": "2026-12-01T00:00:00Z", "title": "E", "description": "D", "pages": [{"altText": "alt"}]}
          ]}
        ]}}}
        """
        let response = try JSONDecoder().decode(WMFFeatureConfigResponse.self, from: Data(json.utf8))

        #expect(response.ios.wikiComics == nil)
    }

    @Test
    func wikiComicsWithoutEnabledOrVersionIsDropped() throws {
        let series = #"[{"id": "s", "title": "T", "coverImageUrl": "https://example.org/c.jpg", "episodes": [{"releaseDate": "2026-12-01T00:00:00Z", "title": "E", "description": "D", "pages": [{"imageUrl": "https://example.org/a.jpg"}]}]}]"#
        for body in [#"{"version": 1, "series": \#(series)}"#, #"{"enabled": true, "series": \#(series)}"#] {
            let json = #"{"commonv1": {}, "iosv1": {"wikiComics": \#(body)}}"#
            let response = try JSONDecoder().decode(WMFFeatureConfigResponse.self, from: Data(json.utf8))

            #expect(response.ios.wikiComics == nil)
        }
    }

    @Test
    func wikiComicsWithAMissingOrUnreadableReleaseDateIsDropped() throws {
        for episode in [#"{"title": "E", "description": "D", "pages": [{"imageUrl": "https://example.org/a.jpg"}]}"#,
                        #"{"releaseDate": "soon", "title": "E", "description": "D", "pages": [{"imageUrl": "https://example.org/a.jpg"}]}"#,
                        #"{"releaseDate": null, "title": "E", "description": "D", "pages": [{"imageUrl": "https://example.org/a.jpg"}]}"#] {
            let json = #"{"commonv1": {}, "iosv1": {"wikiComics": {"enabled": true, "version": 1, "series": [{"id": "s", "title": "T", "coverImageUrl": "https://example.org/c.jpg", "episodes": [\#(episode)]}]}}}"#
            let response = try JSONDecoder().decode(WMFFeatureConfigResponse.self, from: Data(json.utf8))

            #expect(response.ios.wikiComics == nil)
        }
    }

    @Test
    func malformedWikiComicsDoesNotBreakTheOtherSettings() throws {
        let json = """
        {"commonv1": {}, "iosv1": {"visualEditorEnabled": true, "wikiComics": "nonsense"}}
        """
        let response = try JSONDecoder().decode(WMFFeatureConfigResponse.self, from: Data(json.utf8))

        #expect(response.ios.wikiComics == nil)
        #expect(response.ios.visualEditorEnabled == true)
    }
}
