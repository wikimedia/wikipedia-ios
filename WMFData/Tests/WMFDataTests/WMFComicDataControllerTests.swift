import Foundation
import Testing
@testable import WMFData
@testable import WMFDataMocks

struct WMFComicDataControllerTests {

    /// Builds the controllers on mock stores. `comicsConfig` is cached as the remote feature config's `wikiComics`.
    /// `serverDate` and `cachedDate` are cached with the config. `deviceDate` is what the device clock says.
    private func makeControllers(comicsConfig: WMFComicsConfig? = nil, serverDate: Date? = nil, cachedDate: Date? = nil, deviceDate: Date = Date()) throws -> (comic: WMFComicDataController, developerSettings: WMFDeveloperSettingsDataController) {
        let sharedCacheStore = WMFMockKeyValueStore()
        let featureConfig = WMFFeatureConfigResponse(common: WMFFeatureConfigResponse.Common(yir: []), ios: WMFFeatureConfigResponse.IOS(hCaptcha: nil, wikiComics: comicsConfig), cachedDate: cachedDate, serverDate: serverDate)
        try sharedCacheStore.save(key: WMFDeveloperSettingsDataController.cacheDirectoryName, WMFDeveloperSettingsDataController.cacheFeatureConfigFileName, value: featureConfig)
        let developerSettings = WMFDeveloperSettingsDataController(service: nil, sharedCacheStore: sharedCacheStore, userDefaultsStore: WMFMockKeyValueStore())
        return (WMFComicDataController(developerSettingsDataController: developerSettings, deviceDate: { deviceDate }), developerSettings)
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

    // MARK: - Released episodes

    private func date(_ string: String) -> Date {
        DateFormatter.mediaWikiAPIDateFormatter.date(from: string)!
    }

    private func series(releaseDates: [String]) -> WMFComicsConfig.Series {
        let episodes = releaseDates.enumerated().map { index, releaseDate in
            WMFComicsConfig.Episode(releaseDate: date(releaseDate), title: "Episode \(index + 1)", description: "D", pages: [WMFComicsConfig.Page(imageURL: URL(string: "https://example.org/p.jpg")!)])
        }
        return WMFComicsConfig.Series(id: "s", title: "S", coverImageURL: URL(string: "https://example.org/c.jpg")!, episodes: episodes)
    }

    private func releasedTitles(releaseDates: [String], serverDate: Date?, cachedDate: Date? = nil, deviceDate: Date, useBundledContent: Bool = false) throws -> [String] {
        let series = series(releaseDates: releaseDates)
        let (comic, developerSettings) = try makeControllers(comicsConfig: WMFComicsConfig(enabled: true, version: 1, series: [series]), serverDate: serverDate, cachedDate: cachedDate, deviceDate: deviceDate)
        developerSettings.enableComic = true
        developerSettings.useLocalComicConfig = useBundledContent
        let comicSeries = useBundledContent ? try #require(comic.comics?.series.first) : series
        return comic.releasedEpisodes(in: comicSeries).map(\.title)
    }

    private let releaseDates: [String] = ["2026-12-01T00:00:00Z", "2026-12-08T00:00:00Z", "2026-12-15T00:00:00Z"]

    @Test
    func episodesAfterTheServerDateAreHidden() throws {
        // The device clock is far ahead, so only the server date can hide the last episode.
        let titles = try releasedTitles(releaseDates: releaseDates, serverDate: date("2026-12-10T00:00:00Z"), deviceDate: date("2027-06-01T00:00:00Z"))

        #expect(titles == ["Episode 1", "Episode 2"])
    }

    @Test
    func episodesBeforeTheServerDateShowEvenWhenTheDeviceClockIsBehind() throws {
        let titles = try releasedTitles(releaseDates: releaseDates, serverDate: date("2026-12-20T00:00:00Z"), deviceDate: date("2026-01-01T00:00:00Z"))

        #expect(titles == ["Episode 1", "Episode 2", "Episode 3"])
    }

    @Test
    func anEpisodeIsReleasedAtItsExactReleaseDate() throws {
        let titles = try releasedTitles(releaseDates: releaseDates, serverDate: date("2026-12-08T00:00:00Z"), deviceDate: date("2026-12-08T00:00:00Z"))

        #expect(titles == ["Episode 1", "Episode 2"])
    }

    @Test
    func timeSinceTheConfigWasFetchedCountsTowardTheServerDate() throws {
        // The config was fetched at server time Dec 14, and a day has passed on the device since.
        let cachedDate = date("2026-12-14T08:00:00Z")
        let deviceDate = cachedDate.addingTimeInterval(86_400 + 3_600)
        let titles = try releasedTitles(releaseDates: releaseDates, serverDate: date("2026-12-14T08:00:00Z"), cachedDate: cachedDate, deviceDate: deviceDate)

        #expect(titles == ["Episode 1", "Episode 2", "Episode 3"])
    }

    @Test
    func noEpisodesAreReleasedWhenTheConfigHasNoServerDate() throws {
        let titles = try releasedTitles(releaseDates: releaseDates, serverDate: nil, deviceDate: date("2026-12-09T00:00:00Z"))

        #expect(titles.isEmpty)
    }

    @Test
    func theDeviceDateIsUsedWithTheBundledContent() throws {
        // The server date says everything is released, but it is ignored for the bundled content.
        let titles = try releasedTitles(releaseDates: [], serverDate: date("2030-01-01T00:00:00Z"), deviceDate: date("2026-11-12T00:00:00Z"), useBundledContent: true)

        #expect(titles == ["Test episode 1", "Test episode 2"])
    }
}
