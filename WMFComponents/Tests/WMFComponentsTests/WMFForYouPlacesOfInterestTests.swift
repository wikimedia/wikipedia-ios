import XCTest
@testable import WMFComponents
@testable import WMFData
import WMFDataMocks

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

    func testPlaceCardsCarryTheirDistanceTheReasonAndTheModule() throws {
        let viewModel = makeViewModel(places: .places([place("Burnaby", meters: 1_000), place("Deer Lake", meters: 2_500)]))

        let page = try XCTUnwrap(viewModel.pages.first { $0.module == .placesOfInterest })
        XCTAssertEqual(page.articleViewModels.map { $0.title }, ["Burnaby", "Deer Lake"])
        for card in page.articleViewModels {
            XCTAssertEqual(card.headerLabel.symbol, .mappinAndEllipse)
            XCTAssertEqual(card.headerLabel.format, WMFForYouViewModel.placesReasonFormat)
            XCTAssertEqual(card.module.loggingId, "PlacesOfInterestCard")
        }
        // Each card shows its own distance. The formatting itself is tested below, with fixed locales.
        let distances = page.articleViewModels.compactMap { $0.headerLabel.highlight }
        XCTAssertEqual(distances.count, 2)
        XCTAssertNotEqual(distances[0], distances[1])
    }

    /// The distance goes into the reason, as in the design: "1 km • Based on your location in
    /// Places". Built from the format, so the test passes in every simulator language.
    func testThePlacesHeaderPutsTheDistanceInTheReason() {
        let label = WMFForYouViewModel.placesHeaderLabel(distanceMeters: 1_000, locale: Locale(identifier: "en_CA"))

        XCTAssertEqual(label.highlight, "1 km")
        XCTAssertTrue(WMFForYouViewModel.placesReasonFormat.contains("%1$@"))
        XCTAssertTrue(label.accessibilityText.contains("1 km"))
    }

    // MARK: - Distance

    func testMetricDistancesUseMetersUnderAKilometer() {
        let locale = Locale(identifier: "en_CA")
        XCTAssertEqual(MeasurementFormatter.wmfShortDistance(meters: 80, locale: locale), "80 m")
        XCTAssertEqual(MeasurementFormatter.wmfShortDistance(meters: 350.4, locale: locale), "350 m")
        XCTAssertEqual(MeasurementFormatter.wmfShortDistance(meters: 950, locale: locale), "950 m", "Not 1 km")
        XCTAssertEqual(MeasurementFormatter.wmfShortDistance(meters: 999.7, locale: locale), "1 km", "Not 1,000 m")
        XCTAssertEqual(MeasurementFormatter.wmfShortDistance(meters: 1_234, locale: locale), "1.2 km")
        XCTAssertEqual(MeasurementFormatter.wmfShortDistance(meters: 9_999, locale: locale), "10 km")
    }

    func testDistancesUseMilesWhereTheLocaleDoes() {
        let locale = Locale(identifier: "en_US")
        XCTAssertEqual(MeasurementFormatter.wmfShortDistance(meters: 80, locale: locale), "262 ft")
        XCTAssertEqual(MeasurementFormatter.wmfShortDistance(meters: 100, locale: locale), "328 ft", "Feet up to a tenth of a mile")
        XCTAssertEqual(MeasurementFormatter.wmfShortDistance(meters: 161, locale: locale), "0.1 mi")
        XCTAssertEqual(MeasurementFormatter.wmfShortDistance(meters: 1_234, locale: locale), "0.8 mi")
        XCTAssertEqual(MeasurementFormatter.wmfShortDistance(meters: 4_567, locale: locale), "2.8 mi")
    }

    func testDistancesFollowTheLocaleDecimalSeparator() {
        XCTAssertEqual(MeasurementFormatter.wmfShortDistance(meters: 1_234, locale: Locale(identifier: "de_DE")), "1,2 km")
    }

    func testAPlaceThatAnotherModuleShowsIsLeftOut() throws {
        let viewModel = makeViewModel(places: .places([place("C1"), place("Burnaby")]))

        let page = try XCTUnwrap(viewModel.pages.first { $0.module == .placesOfInterest })
        XCTAssertEqual(page.articleViewModels.map { $0.title }, ["Burnaby"])
    }

    /// The places come in today's order. One that another module shows gives its place to the next
    /// one, so the module still shows four cards, nearest first.
    func testTheNextPlaceTakesThePlaceOfOneThatAnotherModuleShows() throws {
        let viewModel = makeViewModel(places: .places([
            place("North", meters: 4_000),
            place("C1", meters: 100),
            place("South", meters: 3_000),
            place("East", meters: 2_000),
            place("West", meters: 5_000),
            place("Far", meters: 50)
        ]))

        let page = try XCTUnwrap(viewModel.pages.first { $0.module == .placesOfInterest })
        XCTAssertEqual(page.articleViewModels.map { $0.title }, ["East", "South", "North", "West"], "The first four that no other module shows, nearest first")
    }

    /// Continue reading titles come from Core Data with underscores, place titles from the search
    /// API with spaces. The same article must still be left out.
    func testAPlaceIsLeftOutWhenContinueReadingSpellsItsTitleWithUnderscores() throws {
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: WMFForYouContinueReading(continueReadingArticle: article("Burnaby_Village_Museum"), fromReadingListArticles: [])
        )
        let viewModel = makeViewModel(response: response, places: .places([place("Burnaby Village Museum"), place("Deer Lake")]))

        let page = try XCTUnwrap(viewModel.pages.first { $0.module == .placesOfInterest })
        XCTAssertEqual(page.articleViewModels.map { $0.title }, ["Deer Lake"])
    }

    /// A Places card the reader hid gives its place to the next nearby article.
    func testAHiddenPlaceGivesItsPlaceToTheNextOne() throws {
        let places: [WMFForYouPlace] = ["One", "Two", "Three", "Four", "Five"].enumerated().map { index, title in
            place(title, meters: Double(index + 1) * 1_000)
        }
        let hiddenKey = WMFForYouArticleCardViewModel(article: article("Two"), headerLabel: WMFForYouViewModel.placesHeaderLabel(distanceMeters: 2_000), module: .placesOfInterest).cardUniqueKey
        let viewModel = WMFForYouViewModel(response: fullResponse, placesOfInterest: .places(places), hiddenCardKeys: [hiddenKey], summaryDataController: MockArticleSummaryDataController())

        let page = try XCTUnwrap(viewModel.pages.first { $0.module == .placesOfInterest })
        XCTAssertEqual(page.articleViewModels.map { $0.title }, ["One", "Three", "Four", "Five"])
    }

    /// Places leaves out only what the feed shows. An article in a module that is off can show
    /// in Places, and it leaves when the module is turned back on.
    func testAPlaceFollowsWhetherTheOtherModuleIsShown() throws {
        let viewModel = makeViewModel(places: .places([place("C1"), place("Burnaby")]))
        XCTAssertEqual(viewModel.pages.first { $0.module == .placesOfInterest }?.articleViewModels.map { $0.title }, ["Burnaby"])

        viewModel.moduleVisibility.continueReading = false
        XCTAssertEqual(Set(viewModel.pages.first { $0.module == .placesOfInterest }?.articleViewModels.map { $0.title } ?? []), ["C1", "Burnaby"])

        viewModel.moduleVisibility.continueReading = true
        XCTAssertEqual(viewModel.pages.first { $0.module == .placesOfInterest }?.articleViewModels.map { $0.title }, ["Burnaby"])
    }

    /// A hidden card's key names the article, not the module, so an article the reader hid in
    /// another module stays out of Places too, and the next nearby article takes its place.
    func testAnArticleHiddenInAnotherModuleStaysOutOfPlaces() throws {
        let viewModel = makeViewModel(places: .places([place("C1"), place("Burnaby"), place("Deer Lake")]))
        let continueReadingCard = try XCTUnwrap(viewModel.pages.first { $0.module == .continueReading }?.articleViewModels.first)

        viewModel.hiddenCardKeys = [continueReadingCard.cardUniqueKey]

        XCTAssertEqual(Set(viewModel.pages.first { $0.module == .placesOfInterest }?.articleViewModels.map { $0.title } ?? []), ["Burnaby", "Deer Lake"])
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

    /// The feed finds the reader's module by its page id. A reload that swaps the prompt for cards,
    /// or gives new cards, must leave the reader on the module they were on.
    func testThePlacesPageKeepsItsIdentityAcrossReloads() throws {
        let viewModel = makeViewModel(places: .needsLocation)
        let promptPage = try XCTUnwrap(viewModel.pages.first { $0.module == .placesOfInterest })
        viewModel.rememberViewedModule(promptPage.id)

        viewModel.setPlacesOfInterest(.places([place("Burnaby")]))
        let cardsPage = try XCTUnwrap(viewModel.pages.first { $0.module == .placesOfInterest })
        XCTAssertNotNil(cardsPage.articleViewModels.first)
        XCTAssertEqual(cardsPage.id, promptPage.id)
        XCTAssertEqual(viewModel.lastViewedModuleID, cardsPage.id)

        viewModel.setPlacesOfInterest(.places([place("Deer Lake")]))
        XCTAssertEqual(viewModel.pages.first { $0.module == .placesOfInterest }?.id, promptPage.id)
    }

    // MARK: - Preloading

    /// The Places page keeps its id when its cards change. The new cards still preload for a
    /// reader on the module before it.
    func testNewPlacesCardsPreloadAfterALocationChange() async throws {
        let summaryController = MockArticleSummaryDataController()
        let viewModel = WMFForYouViewModel(response: fullResponse, placesOfInterest: .needsLocation, summaryDataController: summaryController)
        let placesIndex = try XCTUnwrap(viewModel.pages.firstIndex { $0.module == .placesOfInterest })
        viewModel.rememberViewedModule(viewModel.pages[placesIndex - 1].id)

        viewModel.setPlacesOfInterest(.places([place("Burnaby")]))
        viewModel.setPlacesOfInterest(.places([place("Deer Lake")]))
        await viewModel.waitForPreloads()

        let requested = await summaryController.requestedTitles
        XCTAssertTrue(requested.contains("Burnaby"))
        XCTAssertTrue(requested.contains("Deer Lake"))
    }

    /// A reader on the Places page gets its new cards preloaded, not only the module after it.
    func testNewPlacesCardsPreloadForAReaderOnThePlacesPage() async throws {
        let summaryController = MockArticleSummaryDataController()
        let viewModel = WMFForYouViewModel(response: fullResponse, placesOfInterest: .places([place("Burnaby")]), summaryDataController: summaryController)
        let placesPage = try XCTUnwrap(viewModel.pages.first { $0.module == .placesOfInterest })
        viewModel.rememberViewedModule(placesPage.id)

        viewModel.setPlacesOfInterest(.places([place("Deer Lake")]))
        await viewModel.waitForPreloads()

        let requested = await summaryController.requestedTitles
        XCTAssertTrue(requested.contains("Deer Lake"))
    }

    /// A feed that replaces this one, such as when the random article arrives, puts the reader back
    /// on the prompt. The prompt has no card to find it by.
    func testANewFeedPutsTheReaderBackOnThePrompt() throws {
        let previous = makeViewModel(places: .needsLocation)
        let previousPrompt = try XCTUnwrap(previous.pages.first { $0.locationPrompt != nil })
        previous.rememberViewedModule(previousPrompt.id)

        let next = makeViewModel(places: .needsLocation)
        next.restorePosition(from: previous)

        XCTAssertEqual(next.lastViewedModuleID, next.pages.first { $0.locationPrompt != nil }?.id)
    }

    /// A reload that still needs a location keeps the prompt, so its impression is not logged again.
    func testAReloadThatStillNeedsALocationKeepsThePrompt() throws {
        let viewModel = makeViewModel(places: .needsLocation)
        let prompt = try XCTUnwrap(viewModel.pages.compactMap(\.locationPrompt).first)

        viewModel.setPlacesOfInterest(.needsLocation)

        XCTAssertTrue(viewModel.pages.compactMap(\.locationPrompt).first === prompt)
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

    private func makeHomeDataController(newForYouModulesAreEnabled: Bool) -> WMFHomeDataController {
        WMFHomeDataController(userDefaultsStore: WMFMockKeyValueStore(), newForYouModulesAreEnabled: { newForYouModulesAreEnabled })
    }

    func testWhatsDrivingYourFeedListsYourLocationSecond() {
        var tapped = false
        let viewModel = WMFHomeFeedWhatsDrivingSettingsViewModel(homeDataController: makeHomeDataController(newForYouModulesAreEnabled: true), didTapYourLocation: { tapped = true })

        let items = viewModel.sections.flatMap { $0.items }
        XCTAssertEqual(items.count, 4)
        XCTAssertEqual(items[1].accessibilityIdentifier, AccessibilityIdentifiers.HomeFeedSettings.yourLocationRow)

        items[1].action?()
        XCTAssertTrue(tapped)
    }

    /// Without the developer setting there is no Places of interest module, so no location row.
    func testWhatsDrivingYourFeedHasNoLocationRowWithoutTheModule() {
        let viewModel = WMFHomeFeedWhatsDrivingSettingsViewModel(homeDataController: makeHomeDataController(newForYouModulesAreEnabled: false))

        let identifiers = viewModel.sections.flatMap { $0.items }.map(\.accessibilityIdentifier)
        XCTAssertEqual(identifiers.count, 3)
        XCTAssertFalse(identifiers.contains(AccessibilityIdentifiers.HomeFeedSettings.yourLocationRow))
    }
}
