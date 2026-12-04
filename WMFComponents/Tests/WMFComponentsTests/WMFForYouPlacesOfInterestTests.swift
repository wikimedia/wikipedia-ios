import XCTest
@testable import WMFComponents
@testable import WMFData

/// Covers the Places of interest module of the For You feed: where it sits, the location prompt,
/// and how it changes when the location in Places changes.
@MainActor
final class WMFForYouPlacesOfInterestTests: XCTestCase {

    private let project = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))
    private let canada = Locale(identifier: "en_CA")

    private func article(_ title: String) -> WMFForYouArticle {
        WMFForYouArticle(title: title, project: project)
    }

    private func place(_ title: String, meters: Double = 1_000) -> WMFForYouPlace {
        WMFForYouPlace(article: article(title), distanceMeters: meters)
    }

    /// Five interest topics, Because you read and Continue reading.
    private var fullResponse: WMFForYouResponse {
        WMFForYouResponse(
            interestTopicRandomArticles: [
                WMFForYouInterestTopicRandomArticles(topic: .architecture, articles: [article("A1")]),
                WMFForYouInterestTopicRandomArticles(topic: .biography, articles: [article("A2")]),
                WMFForYouInterestTopicRandomArticles(topic: .biology, articles: [article("A3")]),
                WMFForYouInterestTopicRandomArticles(topic: .history, articles: [article("A4")])
            ],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: WMFForYouBecauseYouReadArticles(recentlyRead: article("Read"), articles: [article("B1")]),
            continueReadingArticles: WMFForYouContinueReading(continueReadingArticle: article("C1"), fromReadingListArticles: [])
        )
    }

    private var emptyResponse: WMFForYouResponse {
        WMFForYouResponse(interestTopicRandomArticles: [], interestPageRelatedArticles: [], becauseYouReadArticles: nil, continueReadingArticles: nil)
    }

    private func makeViewModel(response: WMFForYouResponse? = nil, places: WMFForYouPlacesOfInterest?) -> WMFForYouViewModel {
        WMFForYouViewModel(response: response ?? fullResponse, placesOfInterest: places, summaryDataController: MockArticleSummaryDataController(), locale: canada)
    }

    // MARK: - Position

    func testPlacesOfInterestComesAfterContinueReading() {
        let viewModel = makeViewModel(places: .places([place("Burnaby")]))

        XCTAssertEqual(viewModel.pages.map { $0.module }, [
            .basedOnInterests, .basedOnInterests, .basedOnInterests,
            .becauseYouRead,
            .continueReading,
            .placesOfInterest,
            .basedOnInterests
        ])
    }

    func testWithoutPlacesTheModuleIsLeftOut() {
        let viewModel = makeViewModel(places: nil)
        XCTAssertFalse(viewModel.pages.contains { $0.module == .placesOfInterest })
    }

    // MARK: - Location prompt

    func testWithoutALocationTheModuleIsTheLocationPrompt() throws {
        let viewModel = makeViewModel(places: .needsLocation)

        let page = try XCTUnwrap(viewModel.pages.first { $0.module == .placesOfInterest })
        XCTAssertNotNil(page.locationPrompt)
        XCTAssertTrue(page.articleViewModels.isEmpty)
        XCTAssertTrue(viewModel.visibleArticlesByPage.contains { $0.page.id == page.id }, "The prompt has no cards, and must still show")
    }

    func testTheLocationPromptHidesWithItsModule() {
        let viewModel = makeViewModel(places: .needsLocation)
        viewModel.moduleVisibility = WMFForYouModuleVisibility(basedOnInterests: true, becauseYouRead: true, continueReading: true, placesOfInterest: false)

        XCTAssertFalse(viewModel.visibleArticlesByPage.contains { $0.page.module == .placesOfInterest })
    }

    func testAFeedWithOnlyTheLocationPromptIsNotEmpty() {
        let viewModel = makeViewModel(response: emptyResponse, places: .needsLocation)

        XCTAssertFalse(viewModel.isFeedEmpty)
        XCTAssertEqual(viewModel.endOfFeedViewModel.variant, .endOfFeed)
    }

    func testThePromptImpressionIsReportedOnce() {
        let prompt = WMFForYouPlacesPromptViewModel()
        var shown = 0

        prompt.reportShownIfNeeded { shown += 1 }
        prompt.reportShownIfNeeded { shown += 1 }

        XCTAssertEqual(shown, 1)
    }

    func testThePromptShowsItsFourPhotosInTheStaggeredCollage() {
        let collage = WMFForYouPlacesPromptViewModel().collageViewModel

        XCTAssertEqual(collage.layout, .staggered)
        XCTAssertEqual(collage.tiles.compactMap(\.imageURL).count, 4)
    }

    // MARK: - Cards

    func testPlaceCardsCarryTheDistanceAndTheModule() throws {
        let viewModel = makeViewModel(places: .places([place("Burnaby", meters: 1_000), place("Deer Lake", meters: 2_500)]))

        let page = try XCTUnwrap(viewModel.pages.first { $0.module == .placesOfInterest })
        XCTAssertEqual(page.articleViewModels.map { $0.title }, ["Burnaby", "Deer Lake"])
        XCTAssertEqual(page.articleViewModels.map { $0.headerLabel.highlight }, ["1 km", "2.5 km"])
        XCTAssertEqual(page.articleViewModels.first?.headerLabel.symbol, .mappinAndEllipse)
        XCTAssertEqual(page.articleViewModels.first?.headerLabel.accessibilityText, "1 km • Based on your location in Places")
        XCTAssertEqual(page.articleViewModels.first?.module.loggingId, "PlacesOfInterestCard")
    }

    func testAPlaceThatAnotherModuleShowsIsLeftOut() throws {
        let viewModel = makeViewModel(places: .places([place("C1"), place("Burnaby")]))

        let page = try XCTUnwrap(viewModel.pages.first { $0.module == .placesOfInterest })
        XCTAssertEqual(page.articleViewModels.map { $0.title }, ["Burnaby"])
    }

    func testPlacesThatOtherModulesAllShowLeaveTheModuleOut() {
        let viewModel = makeViewModel(places: .places([place("C1")]))
        XCTAssertFalse(viewModel.pages.contains { $0.module == .placesOfInterest })
    }

    // MARK: - Location changes

    func testANewLocationReplacesThePromptWithCards() throws {
        let viewModel = makeViewModel(places: .needsLocation)
        let otherPageIDs = viewModel.pages.filter { $0.module != .placesOfInterest }.map(\.id)

        viewModel.setPlacesOfInterest(.places([place("Burnaby")]))

        let page = try XCTUnwrap(viewModel.pages.first { $0.module == .placesOfInterest })
        XCTAssertNil(page.locationPrompt)
        XCTAssertEqual(page.articleViewModels.map { $0.title }, ["Burnaby"])
        XCTAssertEqual(viewModel.pages.filter { $0.module != .placesOfInterest }.map(\.id), otherPageIDs, "The rest of the feed stays as it was")
        XCTAssertEqual(viewModel.pages.firstIndex { $0.module == .placesOfInterest }, 5)
    }

    func testALocationWithNothingNearRemovesTheModule() {
        let viewModel = makeViewModel(places: .places([place("Burnaby")]))

        viewModel.setPlacesOfInterest(nil)

        XCTAssertFalse(viewModel.pages.contains { $0.module == .placesOfInterest })
        XCTAssertEqual(viewModel.pages.count, 6)
    }

    func testRemovingTheOnlyModuleShowsTheEmptyFeedCard() {
        let viewModel = makeViewModel(response: emptyResponse, places: .places([place("Burnaby")]))
        XCTAssertEqual(viewModel.endOfFeedViewModel.variant, .endOfFeed)

        viewModel.setPlacesOfInterest(nil)

        XCTAssertTrue(viewModel.pages.isEmpty)
        XCTAssertEqual(viewModel.endOfFeedViewModel.variant, .emptyFeed)
    }

    // MARK: - Distance

    func testDistanceUsesKilometresOrMilesByRegion() {
        XCTAssertEqual(MeasurementFormatter.wmfDistanceString(meters: 1_234, locale: Locale(identifier: "en_CA")), "1.2 km")
        XCTAssertEqual(MeasurementFormatter.wmfDistanceString(meters: 1_609.344, locale: Locale(identifier: "en_US")), "1 mi")
        XCTAssertEqual(MeasurementFormatter.wmfDistanceString(meters: 1_609.344, locale: Locale(identifier: "en_GB")), "1 mi")
    }

    func testShortDistancesUseMetresOrFeetAndNeverZero() {
        XCTAssertEqual(MeasurementFormatter.wmfDistanceString(meters: 40, locale: canada), "40 m")
        XCTAssertEqual(MeasurementFormatter.wmfDistanceString(meters: 0, locale: canada), "10 m")
        XCTAssertEqual(MeasurementFormatter.wmfDistanceString(meters: 999, locale: canada), "1 km", "Rounding up to 1,000 m shows kilometres")
        XCTAssertEqual(MeasurementFormatter.wmfDistanceString(meters: 40, locale: Locale(identifier: "en_US")), "130 ft")
        XCTAssertEqual(MeasurementFormatter.wmfDistanceString(meters: 1_000, locale: Locale(identifier: "en_US")), "0.6 mi")
    }

    // MARK: - Settings

    func testWhatsDrivingYourFeedListsYourLocationSecond() {
        var tapped = false
        let viewModel = WMFHomeFeedWhatsDrivingSettingsViewModel(didTapYourLocation: { tapped = true })

        let items = viewModel.sections.flatMap { $0.items }
        XCTAssertEqual(items.count, 4)
        XCTAssertEqual(items[1].accessibilityIdentifier, AccessibilityIdentifiers.HomeFeedSettings.yourLocationRow)

        items[1].action?()
        XCTAssertTrue(tapped)
    }
}
