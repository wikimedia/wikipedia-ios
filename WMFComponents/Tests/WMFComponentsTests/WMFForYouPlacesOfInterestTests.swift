import XCTest
@testable import WMFComponents
@testable import WMFData

/// Covers the Places of interest module of the For You feed: where it sits, the location prompt,
/// and how it changes when the location in Places changes.
@MainActor
final class WMFForYouPlacesOfInterestTests: XCTestCase {

    private let project = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))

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
        WMFForYouViewModel(response: response ?? fullResponse, placesOfInterest: places, summaryDataController: MockArticleSummaryDataController())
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

    func testAPageIsEitherCardsOrThePrompt() {
        let prompt = WMFForYouPageViewModel(locationPrompt: WMFForYouPlacesPromptViewModel())
        XCTAssertNotNil(prompt.locationPrompt)
        XCTAssertTrue(prompt.articleViewModels.isEmpty)
        XCTAssertEqual(prompt.module, .placesOfInterest)

        let cards = WMFForYouPageViewModel(module: .continueReading, headerLabel: WMFForYouHeaderLabel(format: "%1$@", highlight: ""), articles: [article("C1")])
        XCTAssertNil(cards.locationPrompt)
        XCTAssertEqual(cards.articleViewModels.map { $0.title }, ["C1"])
        XCTAssertEqual(cards.articleViewModels.first?.cardIndex, 0)
    }

    func testWithoutALocationTheModuleIsTheLocationPrompt() throws {
        let viewModel = makeViewModel(places: .needsLocation)

        let page = try XCTUnwrap(viewModel.pages.first { $0.module == .placesOfInterest })
        XCTAssertNotNil(page.locationPrompt)
        XCTAssertTrue(page.articleViewModels.isEmpty)
        XCTAssertTrue(viewModel.visibleArticlesByPage.contains { $0.page.id == page.id }, "The prompt has no cards, and must still show")
    }

    func testTheLocationPromptHidesWithItsModule() {
        let viewModel = makeViewModel(places: .needsLocation)
        viewModel.moduleVisibility = WMFForYouModuleVisibility(basedOnInterests: true, becauseYouRead: true, continueReading: true, placesOfInterest: false, random: true)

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
        XCTAssertEqual(collage.tiles.compactMap(\.uiImage).count, 4, "The photos ship with the app")
        XCTAssertTrue(collage.tiles.allSatisfy { $0.imageURL == nil }, "Nothing loads from the network")
    }

    // MARK: - Cards

    func testPlaceCardsCarryThePlacesOfInterestLabelAndTheModule() throws {
        let viewModel = makeViewModel(places: .places([place("Burnaby", meters: 1_000), place("Deer Lake", meters: 2_500)]))

        let page = try XCTUnwrap(viewModel.pages.first { $0.module == .placesOfInterest })
        XCTAssertEqual(page.articleViewModels.map { $0.title }, ["Burnaby", "Deer Lake"])
        for card in page.articleViewModels {
            XCTAssertEqual(card.headerLabel.symbol, .mappinAndEllipse)
            XCTAssertEqual(card.headerLabel.format, WMFForYouViewModel.placesReasonLabel)
            XCTAssertEqual(card.headerLabel.accessibilityText, WMFForYouViewModel.placesReasonLabel, "No distance in the label")
            XCTAssertEqual(card.module.loggingId, "PlacesOfInterestCard")
        }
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
