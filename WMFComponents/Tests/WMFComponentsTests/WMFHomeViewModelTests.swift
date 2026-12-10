import XCTest
import UIKit
import WMFDataTestSupport
@testable import WMFComponents
@testable import WMFData
import WMFDataMocks

@MainActor
final class WMFHomeViewModelTests: XCTestCase {

    private let fixture = WMFDataTestFixture()

    /// Takes the Core Data store away, so that a fetch stops immediately. Thus a test that must not
    /// use the network gets an exact time.
    private func removeCoreDataStore() async {
        WMFDataEnvironment.current.coreDataStore = nil
    }

    private func makeViewModel() -> (WMFHomeViewModel, WMFHomeDataController) {
        let controller = WMFHomeDataController(userDefaultsStore: WMFMockKeyValueStore(), newForYouModulesAreEnabled: { true })
        let vm = WMFHomeViewModel(dataController: controller)
        return (vm, controller)
    }

    /// A data controller that reads the given feed. On this day fails at once, as if offline, so a
    /// Community load never waits for the live API.
    private func makeDataController(feed: any WMFFeedDataControlling) -> WMFHomeDataController {
        WMFHomeDataController(
            feedDataController: feed,
            userDefaultsStore: WMFMockKeyValueStore(),
            onThisDayDataController: WMFOnThisDayDataController(basicService: WMFMockServiceNoInternetConnection())
        )
    }

    private func makeForYouCardViewModel() -> WMFForYouArticleCardViewModel {
        let article = WMFForYouArticle(title: "Octopus", project: .wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil)))
        let header = WMFForYouHeaderLabel(format: "Test %1$@", highlight: "")
        return WMFForYouArticleCardViewModel(article: article, headerLabel: header, module: .continueReading)
    }

    // MARK: - Header language

    /// zh-Hant-TW must get the Traditional strings. A bare "zh" gets Simplified on a device without a
    /// Chinese locale.
    func testTheHeaderOfATaiwanFeedIsInTraditionalChinese() {
        let (_, controller) = makeViewModel()
        let vm = WMFHomeViewModel(dataController: controller, selectedLanguage: WMFLanguage(languageCode: "zh", languageVariantCode: "zh-Hant-TW"))

        XCTAssertEqual(vm.feedLanguageCode, "zh-tw")
        XCTAssertEqual(vm.forYouTabTitle, "為您推薦")
    }

    func testTheHeaderOfAMainlandChinaFeedIsInSimplifiedChinese() {
        let (_, controller) = makeViewModel()
        let vm = WMFHomeViewModel(dataController: controller, selectedLanguage: WMFLanguage(languageCode: "zh", languageVariantCode: "zh-Hans-CN"))

        XCTAssertEqual(vm.forYouTabTitle, "推荐给你")
    }

    func testTheHeaderOfAWikiWithoutVariantsUsesItsLanguageCode() {
        let (_, controller) = makeViewModel()
        let vm = WMFHomeViewModel(dataController: controller, selectedLanguage: WMFLanguage(languageCode: "de", languageVariantCode: nil))

        XCTAssertEqual(vm.feedLanguageCode, "de")
    }

    // MARK: - Hide Community Module

    func testHideCommunityFeaturedArticle() {
        let (vm, controller) = makeViewModel()
        vm.hideModule(.featuredArticle)
        XCTAssertFalse(vm.communityModuleVisibility.featuredArticle)
        XCTAssertFalse(controller.communityFeaturedArticleIsOn())
        XCTAssertTrue(vm.communityModuleVisibility.topRead)
        XCTAssertTrue(vm.communityModuleVisibility.inTheNews)
        XCTAssertTrue(vm.communityModuleVisibility.onThisDay)
        XCTAssertTrue(vm.communityModuleVisibility.pictureOfDay)
    }

    func testHideCommunityTopRead() {
        let (vm, controller) = makeViewModel()
        vm.hideModule(.topRead)
        XCTAssertFalse(vm.communityModuleVisibility.topRead)
        XCTAssertFalse(controller.communityTopReadIsOn())
        XCTAssertTrue(vm.communityModuleVisibility.featuredArticle)
    }

    func testHideCommunityInTheNews() {
        let (vm, controller) = makeViewModel()
        vm.hideModule(.inTheNews)
        XCTAssertFalse(vm.communityModuleVisibility.inTheNews)
        XCTAssertFalse(controller.communityInTheNewsIsOn())
    }

    func testHideCommunityOnThisDay() {
        let (vm, controller) = makeViewModel()
        vm.hideModule(.onThisDay)
        XCTAssertFalse(vm.communityModuleVisibility.onThisDay)
        XCTAssertFalse(controller.communityOnThisDayIsOn())
    }

    func testHideCommunityPictureOfDay() {
        let (vm, controller) = makeViewModel()
        vm.hideModule(.pictureOfDay)
        XCTAssertFalse(vm.communityModuleVisibility.pictureOfDay)
        XCTAssertFalse(controller.communityPictureOfTheDayIsOn())
    }

    // MARK: - Hide For You Module

    func testHideForYouBasedOnInterests() {
        let (vm, controller) = makeViewModel()
        vm.hideForYouModule(.basedOnInterests)
        XCTAssertFalse(controller.forYouBasedOnInterestsIsOn())
        XCTAssertTrue(controller.forYouBecauseYouReadIsOn())
        XCTAssertTrue(controller.forYouContinueReadingIsOn())
    }

    func testHideForYouBecauseYouRead() {
        let (vm, controller) = makeViewModel()
        vm.hideForYouModule(.becauseYouRead)
        XCTAssertFalse(controller.forYouBecauseYouReadIsOn())
        XCTAssertTrue(controller.forYouBasedOnInterestsIsOn())
        XCTAssertTrue(controller.forYouContinueReadingIsOn())
    }

    func testHideForYouContinueReading() {
        let (vm, controller) = makeViewModel()
        vm.hideForYouModule(.continueReading)
        XCTAssertFalse(controller.forYouContinueReadingIsOn())
    }

    /// The random card's "Hide module" hides the module for today only: the setting stays on, so
    /// the module comes back with tomorrow's article.
    func testHideForYouRandomHidesItForTodayOnly() {
        let (vm, controller) = makeViewModel()
        vm.forYouViewModel = WMFForYouViewModel(response: WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        ))

        vm.hideForYouModule(.random)

        XCTAssertTrue(controller.forYouRandomIsOn())
        XCTAssertFalse(controller.isForYouRandomVisible())
        XCTAssertFalse(vm.forYouViewModel?.moduleVisibility.random ?? true)
        XCTAssertTrue(vm.forYouViewModel?.moduleVisibility.continueReading ?? false)
    }

    private func randomFeed(_ title: String) -> WMFForYouViewModel {
        WMFForYouViewModel(
            response: WMFForYouResponse(
                interestTopicRandomArticles: [],
                interestPageRelatedArticles: [],
                becauseYouReadArticles: nil,
                continueReadingArticles: nil,
                randomArticle: WMFForYouArticle(title: title, project: .wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil)))
            ),
            summaryDataController: MockArticleSummaryDataController()
        )
    }

    /// "Hide this card" on the random card hides that article at once. The module stays on, and
    /// the next random article, after a pull to refresh or on the next day, shows again.
    func testHidingTheRandomCardHidesOnlyThatArticle() throws {
        let (vm, controller) = makeViewModel()
        vm.forYouViewModel = randomFeed("Octopus")
        let card = try XCTUnwrap(vm.forYouViewModel?.pages.first { $0.module == .random }?.articleViewModels.first)

        vm.forYouViewModel?.onHideCard?(card)

        XCTAssertEqual(vm.forYouViewModel?.visibleArticlesByPage.isEmpty, true)
        XCTAssertTrue(controller.forYouRandomIsOn())
        XCTAssertTrue(controller.isForYouRandomVisible())

        vm.forYouViewModel = randomFeed("Giant squid")

        XCTAssertEqual(vm.forYouViewModel?.visibleArticlesByPage.map { $0.page.module }, [.random])
    }

    func testTheShuffleButtonReachesTheCoordinator() {
        let (vm, _) = makeViewModel()
        vm.forYouViewModel = WMFForYouViewModel(response: WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        ))
        let shuffledTitles = ShuffleRecorder()
        let loggedModules = ShuffleRecorder()
        vm.didTapForYouShuffle = { shuffledTitles.values.append($0.title) }
        vm.logCardDidTapShuffle = { loggedModules.values.append($0) }

        let card = WMFForYouArticleCardViewModel(
            article: WMFForYouArticle(title: "Octopus", project: .wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))),
            headerLabel: WMFForYouHeaderLabel(format: "Random article", highlight: ""),
            module: .random
        )
        vm.forYouViewModel?.onShuffle?(card)

        XCTAssertEqual(shuffledTitles.values, ["Octopus"])
        XCTAssertEqual(loggedModules.values, ["RandomCard"])
    }

    func testHideForYouModuleUpdatesForYouViewModelVisibility() {
        let (vm, _) = makeViewModel()
        vm.forYouViewModel = WMFForYouViewModel(response: WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        ))
        vm.hideForYouModule(.basedOnInterests)
        XCTAssertFalse(vm.forYouViewModel?.moduleVisibility.basedOnInterests ?? true)
    }

    /// Without the developer setting the feed never shows the Random module, even with it on in
    /// settings.
    func testThereIsNoRandomModuleWithoutTheDeveloperSetting() {
        let controller = WMFHomeDataController(userDefaultsStore: WMFMockKeyValueStore(), newForYouModulesAreEnabled: { false })
        let vm = WMFHomeViewModel(dataController: controller)
        vm.forYouViewModel = WMFForYouViewModel(
            response: WMFForYouResponse(interestTopicRandomArticles: [], interestPageRelatedArticles: [], becauseYouReadArticles: nil, continueReadingArticles: nil),
            moduleVisibility: WMFForYouModuleVisibility(basedOnInterests: true, becauseYouRead: true, continueReading: true, placesOfInterest: true, random: true),
            summaryDataController: MockArticleSummaryDataController()
        )

        vm.refreshForYouModuleVisibility()

        XCTAssertTrue(controller.forYouRandomIsOn())
        XCTAssertFalse(vm.forYouViewModel?.moduleVisibility.random ?? true)
    }

    /// The random module was off, so the feed has no random article. Turning it on loads the feed
    /// again to get one.
    func testTurningTheRandomModuleOnReloadsAFeedWithoutARandomArticle() {
        let (vm, controller) = makeViewModel()
        controller.setForYouRandomIsOn(false)
        let feedWithoutRandom = WMFForYouViewModel(
            response: WMFForYouResponse(interestTopicRandomArticles: [], interestPageRelatedArticles: [], becauseYouReadArticles: nil, continueReadingArticles: nil),
            summaryDataController: MockArticleSummaryDataController()
        )
        vm.forYouViewModel = feedWithoutRandom

        controller.setForYouRandomIsOn(true)

        XCTAssertFalse(vm.forYouViewModel === feedWithoutRandom)
    }

    // MARK: - Hide Card (Community)

    func testHideCardAppendsToHiddenKeys() {
        let (vm, _) = makeViewModel()
        vm.hideCard(key: "featured_article_Octopus")
        XCTAssertTrue(vm.hiddenCardKeys.contains("featured_article_Octopus"))
    }

    func testHideCardPersistsViaDataController() {
        let (vm, controller) = makeViewModel()
        vm.hideCard(key: "featured_article_Octopus")
        XCTAssertTrue(controller.isCardHidden(key: "featured_article_Octopus"))
    }

    func testHideMultipleCardsAccumulates() {
        let (vm, _) = makeViewModel()
        vm.hideCard(key: "card_a")
        vm.hideCard(key: "card_b")
        XCTAssertTrue(vm.hiddenCardKeys.contains("card_a"))
        XCTAssertTrue(vm.hiddenCardKeys.contains("card_b"))
        XCTAssertEqual(vm.hiddenCardKeys.count, 2)
    }

    // MARK: - Hide Card (For You)

    func testHideForYouCardAppendsKey() {
        let (vm, controller) = makeViewModel()
        let cardVM = makeForYouCardViewModel()
        vm.hideForYouCard(cardVM)
        XCTAssertTrue(vm.hiddenCardKeys.contains(cardVM.cardUniqueKey))
        XCTAssertTrue(controller.isCardHidden(key: cardVM.cardUniqueKey))
    }

    func testForYouHideKeyFormat() {
        let language = WMFLanguage(languageCode: "en", languageVariantCode: nil)
        let project = WMFProject.wikipedia(language)
        let article = WMFForYouArticle(title: "Octopus", project: project)
        let header = WMFForYouHeaderLabel(format: "Test %1$@", highlight: "")
        let cardVM = WMFForYouArticleCardViewModel(article: article, headerLabel: header, module: .basedOnInterests)
        XCTAssertEqual(cardVM.cardUniqueKey, "for_you_\(project.id)_Octopus")
    }

    func testHidingACardReachesTheForYouFeed() {
        let (vm, _) = makeViewModel()
        vm.forYouViewModel = WMFForYouViewModel(response: WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        ))

        vm.hideCard(key: "featured_article_Octopus")

        XCTAssertTrue(vm.forYouViewModel?.hiddenCardKeys.contains("featured_article_Octopus") ?? false,
                      "The For You view model mirrors the hidden keys, and its view reads from that mirror")
    }

    func testAForYouFeedAttachedLaterStartsFromTheHiddenKeysAlreadySet() {
        let (vm, _) = makeViewModel()
        vm.hideCard(key: "card_hidden_before_the_feed_loaded")

        vm.forYouViewModel = WMFForYouViewModel(response: WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        ))

        XCTAssertTrue(vm.forYouViewModel?.hiddenCardKeys.contains("card_hidden_before_the_feed_loaded") ?? false,
                      "A feed that loads after a card was hidden must not show it again")
    }

    // MARK: - Embedded Community Content

    func testEmbeddedCommunityViewControllerSkipsCommunityFeedLoad() {
        let (vm, _) = makeViewModel()
        vm.makeEmbeddedCommunityViewController = { UIViewController() }
        vm.selectedLanguage = WMFLanguage(languageCode: "en", languageVariantCode: nil)

        vm.loadCommunityFeedIfNeeded()

        XCTAssertFalse(vm.isLoadingCommunity)
        XCTAssertTrue(vm.communityPages.isEmpty)
    }

    // MARK: - Language Picker Visibility

    func testLanguagePickerHiddenOnCommunityTabWithEmbeddedContent() {
        let (vm, _) = makeViewModel()
        vm.makeEmbeddedCommunityViewController = { UIViewController() }
        vm.selectedTab = .community
        XCTAssertFalse(vm.shouldShowLanguagePicker)
    }

    func testLanguagePickerShownOnForYouTabWithEmbeddedContent() {
        let (vm, _) = makeViewModel()
        vm.makeEmbeddedCommunityViewController = { UIViewController() }
        vm.selectedTab = .forYou
        XCTAssertTrue(vm.shouldShowLanguagePicker)
    }

    func testLanguagePickerShownOnCommunityTabWithoutEmbeddedContent() {
        let (vm, _) = makeViewModel()
        vm.selectedTab = .community
        XCTAssertTrue(vm.shouldShowLanguagePicker)
    }

    // MARK: - Places of interest

    /// A load of the feed shows it first, then adds the module, so a slow nearby search never
    /// holds back the rest of the feed. With no saved location in Places no request is made.
    func testPlacesOfInterestJoinsTheFeedOnScreen() async {
        let searchService = WMFMockJSONService(json: "{}")
        let dataController = WMFHomeDataController(
            userDefaultsStore: WMFMockKeyValueStore(),
            articleSearchDataController: WMFArticleSearchDataController(basicService: searchService),
            placesLocationDataController: WMFPlacesLocationDataController(userDefaultsStore: WMFMockKeyValueStore()),
            newForYouModulesAreEnabled: { true }
        )
        // Set in the initializer: a change of language afterwards would start a load of the feed.
        let vm = WMFHomeViewModel(dataController: dataController, selectedLanguage: WMFLanguage(languageCode: "en", languageVariantCode: nil))
        vm.forYouViewModel = WMFForYouViewModel(response: WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        ), summaryDataController: MockArticleSummaryDataController())
        XCTAssertFalse(vm.forYouViewModel?.pages.contains { $0.module == .placesOfInterest } ?? true)

        vm.reloadPlacesOfInterest()

        let promptShows = await waitUntil { vm.forYouViewModel?.pages.first?.locationPrompt != nil }
        XCTAssertTrue(promptShows)
        XCTAssertTrue(searchService.requestedURLs.isEmpty, "No nearby search without a saved location")

        // A feed built after this, such as by a refresh, starts with the module.
        guard case .needsLocation = vm.placesOfInterestForNewFeed() else {
            return XCTFail("A new feed must start with the last module")
        }
        vm.selectedLanguage = WMFLanguage(languageCode: "es", languageVariantCode: nil)
        XCTAssertNil(vm.placesOfInterestForNewFeed(), "Not in a feed of another language")
    }

    /// A module the reader turned off runs no nearby search. It loads again when it is turned back on.
    func testPlacesOfInterestLoadsNothingWhileItIsOff() async {
        let searchService = WMFMockJSONService(json: "{}")
        let dataController = WMFHomeDataController(
            userDefaultsStore: WMFMockKeyValueStore(),
            articleSearchDataController: WMFArticleSearchDataController(basicService: searchService),
            placesLocationDataController: WMFPlacesLocationDataController(userDefaultsStore: WMFMockKeyValueStore()),
            newForYouModulesAreEnabled: { true }
        )
        let vm = WMFHomeViewModel(dataController: dataController, selectedLanguage: WMFLanguage(languageCode: "en", languageVariantCode: nil))
        vm.forYouViewModel = WMFForYouViewModel(
            response: WMFForYouResponse(interestTopicRandomArticles: [], interestPageRelatedArticles: [], becauseYouReadArticles: nil, continueReadingArticles: nil),
            placesOfInterest: .needsLocation,
            summaryDataController: MockArticleSummaryDataController()
        )
        dataController.setForYouPlacesOfInterestIsOn(false)

        vm.reloadPlacesOfInterest()

        XCTAssertFalse(vm.forYouViewModel?.pages.contains { $0.module == .placesOfInterest } ?? true, "The old module does not stay")
        XCTAssertTrue(searchService.requestedURLs.isEmpty)

        // Posts the visibility notification, which the view model follows.
        dataController.setForYouPlacesOfInterestIsOn(true)

        let promptShows = await waitUntil { vm.forYouViewModel?.pages.first?.locationPrompt != nil }
        XCTAssertTrue(promptShows)
    }

    /// As on Android, a saved location in Places shows cards only with location access. When the
    /// reader allows it, the module loads again the next time the feed comes back on screen.
    func testPlacesOfInterestShowsCardsOnlyWithLocationPermission() async {
        let burnaby = WMFLocationCoordinate(latitude: 49.2488, longitude: -122.9805)
        let locationController = WMFPlacesLocationDataController(userDefaultsStore: WMFMockKeyValueStore())
        await locationController.saveLastLocation(burnaby)
        let json = "{\"batchcomplete\": true, \"query\": {\"pages\": [{\"pageid\": 1, \"ns\": 0, \"title\": \"Burnaby\", \"coordinates\": [{\"lat\": 49.25, \"lon\": -122.98, \"dist\": 0}]}]}}"
        let dataController = WMFHomeDataController(
            userDefaultsStore: WMFMockKeyValueStore(),
            articleSearchDataController: WMFArticleSearchDataController(basicService: WMFMockJSONService(json: json)),
            placesLocationDataController: locationController,
            newForYouModulesAreEnabled: { true }
        )
        let vm = WMFHomeViewModel(dataController: dataController, selectedLanguage: WMFLanguage(languageCode: "en", languageVariantCode: nil))
        let permission = LocationPermissionStub()
        vm.hasLocationPermission = { permission.isAllowed }
        vm.forYouViewModel = WMFForYouViewModel(response: WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        ), summaryDataController: MockArticleSummaryDataController())

        vm.reloadPlacesOfInterest()
        let promptShows = await waitUntil { vm.forYouViewModel?.pages.first?.locationPrompt != nil }
        XCTAssertTrue(promptShows, "A saved location is not enough without location access")

        // Nothing changed: the module stays as it is.
        vm.reloadPlacesOfInterestIfNeeded()
        XCTAssertNotNil(vm.forYouViewModel?.pages.first?.locationPrompt)

        permission.isAllowed = true
        vm.reloadPlacesOfInterestIfNeeded()
        let cardsShow = await waitUntil { vm.forYouViewModel?.pages.first?.articleViewModels.map(\.title) == ["Burnaby"] }
        XCTAssertTrue(cardsShow)
    }

    /// Places saves its location on most moves of its map. The module does not search for each
    /// one: it loads the new location when the feed comes back on screen.
    func testANewLocationInPlacesLoadsWhenTheFeedComesBack() async {
        let locationController = WMFPlacesLocationDataController(userDefaultsStore: WMFMockKeyValueStore())
        let json = "{\"batchcomplete\": true, \"query\": {\"pages\": [{\"pageid\": 1, \"ns\": 0, \"title\": \"Burnaby\", \"coordinates\": [{\"lat\": 49.25, \"lon\": -122.98, \"dist\": 0}]}]}}"
        let searchService = WMFMockJSONService(json: json)
        let dataController = WMFHomeDataController(
            userDefaultsStore: WMFMockKeyValueStore(),
            articleSearchDataController: WMFArticleSearchDataController(basicService: searchService),
            placesLocationDataController: locationController,
            newForYouModulesAreEnabled: { true }
        )
        let vm = WMFHomeViewModel(dataController: dataController, selectedLanguage: WMFLanguage(languageCode: "en", languageVariantCode: nil))
        vm.hasLocationPermission = { true }
        vm.forYouViewModel = WMFForYouViewModel(response: WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        ), summaryDataController: MockArticleSummaryDataController())
        vm.reloadPlacesOfInterest()
        let promptShows = await waitUntil { vm.forYouViewModel?.pages.first?.locationPrompt != nil }
        XCTAssertTrue(promptShows)

        // Posts the location notification.
        await locationController.saveLastLocation(WMFLocationCoordinate(latitude: 49.2488, longitude: -122.9805))
        await Task.yield()
        XCTAssertNotNil(vm.forYouViewModel?.pages.first?.locationPrompt)
        XCTAssertTrue(searchService.requestedURLs.isEmpty, "No search while the feed is away")

        vm.reloadPlacesOfInterestIfNeeded()
        let cardsShow = await waitUntil { vm.forYouViewModel?.pages.first?.articleViewModels.map(\.title) == ["Burnaby"] }
        XCTAssertTrue(cardsShow)
        XCTAssertEqual(searchService.requestedURLs.count, 1, "One search, when the feed came back")
    }

    /// A failed nearby search hides the module, as on Android. It is not the final answer: the
    /// module loads again when the feed comes back on screen, for example back online.
    func testAFailedNearbySearchLoadsAgainWhenTheFeedComesBack() async {
        let locationController = WMFPlacesLocationDataController(userDefaultsStore: WMFMockKeyValueStore())
        await locationController.saveLastLocation(WMFLocationCoordinate(latitude: 49.2488, longitude: -122.9805))
        let searchService = WMFMockJSONService(json: "not json")
        let dataController = WMFHomeDataController(
            userDefaultsStore: WMFMockKeyValueStore(),
            articleSearchDataController: WMFArticleSearchDataController(basicService: searchService),
            placesLocationDataController: locationController,
            newForYouModulesAreEnabled: { true }
        )
        let vm = WMFHomeViewModel(dataController: dataController, selectedLanguage: WMFLanguage(languageCode: "en", languageVariantCode: nil))
        vm.hasLocationPermission = { true }
        vm.forYouViewModel = WMFForYouViewModel(
            response: WMFForYouResponse(interestTopicRandomArticles: [], interestPageRelatedArticles: [], becauseYouReadArticles: nil, continueReadingArticles: nil),
            placesOfInterest: .needsLocation,
            summaryDataController: MockArticleSummaryDataController()
        )

        vm.reloadPlacesOfInterest()
        let moduleHides = await waitUntil { !(vm.forYouViewModel?.pages.contains { $0.module == .placesOfInterest } ?? true) }
        XCTAssertTrue(moduleHides, "A failure hides the module")

        searchService.respond(with: "{\"batchcomplete\": true, \"query\": {\"pages\": [{\"pageid\": 1, \"ns\": 0, \"title\": \"Burnaby\", \"coordinates\": [{\"lat\": 49.25, \"lon\": -122.98, \"dist\": 0}]}]}}")
        vm.reloadPlacesOfInterestIfNeeded()

        let cardsShow = await waitUntil { vm.forYouViewModel?.pages.first?.articleViewModels.map(\.title) == ["Burnaby"] }
        XCTAssertTrue(cardsShow, "The feed coming back retries the failed search")
        XCTAssertEqual(searchService.requestedURLs.count, 2)

        // A search that worked is the answer until something changes.
        vm.reloadPlacesOfInterestIfNeeded()
        await Task.yield()
        XCTAssertEqual(searchService.requestedURLs.count, 2)
    }

    /// Hiding a card makes the feed build its Places page again. A saved Places card stays saved,
    /// and a card that takes a freed slot gets its saved state too.
    func testPlacesCardsKeepTheirSavedStateWhenACardIsHidden() throws {
        let (vm, _) = makeViewModel()
        let savedTitles: Set<String> = ["Burnaby", "Deer Lake Park"]
        vm.isArticleSaved = { savedTitles.contains($0.title) }
        let project = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))
        // In today's order. The module shows the first four, nearest first.
        let places = ["Burnaby", "Deer Lake", "Metrotown", "Central Park", "Deer Lake Park"].enumerated().map { index, title in
            WMFForYouPlace(article: WMFForYouArticle(title: title, project: project, description: nil, thumbnailURL: nil), distanceMeters: Double(index * 100))
        }
        vm.forYouViewModel = WMFForYouViewModel(
            response: WMFForYouResponse(interestTopicRandomArticles: [], interestPageRelatedArticles: [], becauseYouReadArticles: nil, continueReadingArticles: nil),
            placesOfInterest: .places(places),
            summaryDataController: MockArticleSummaryDataController()
        )
        vm.refreshSavedStates()
        let placesCards = { vm.forYouViewModel?.pages.first { $0.module == .placesOfInterest }?.articleViewModels ?? [] }
        XCTAssertEqual(placesCards().map(\.title), ["Burnaby", "Deer Lake", "Metrotown", "Central Park"])
        let burnaby = placesCards()[0]
        XCTAssertTrue(burnaby.isSaved)

        vm.hideCard(key: placesCards()[2].cardUniqueKey)

        let cards = placesCards()
        XCTAssertEqual(cards.map(\.title), ["Burnaby", "Deer Lake", "Central Park", "Deer Lake Park"])
        XCTAssertTrue(cards[0] === burnaby, "A rebuild keeps the card, with its saved state and its image")
        XCTAssertTrue(cards[0].isSaved)
        XCTAssertFalse(cards[1].isSaved)
        XCTAssertTrue(cards[3].isSaved, "The card that takes the freed slot knows it is saved")
    }

    /// Another module saves the hidden-card key with the title from Core Data, which has
    /// underscores. The nearby search gives the same title with spaces.
    func testPlacesLeavesOutAnArticleHiddenWithAnUnderscoreTitle() {
        let project = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))
        let places = ["Burnaby", "Deer Lake", "Metrotown"].enumerated().map { index, title in
            WMFForYouPlace(article: WMFForYouArticle(title: title, project: project, description: nil, thumbnailURL: nil), distanceMeters: Double(index * 100))
        }
        let vm = WMFForYouViewModel(
            response: WMFForYouResponse(interestTopicRandomArticles: [], interestPageRelatedArticles: [], becauseYouReadArticles: nil, continueReadingArticles: nil),
            placesOfInterest: .places(places),
            hiddenCardKeys: ["for_you_\(project.id)_Deer_Lake"],
            summaryDataController: MockArticleSummaryDataController()
        )

        let titles = vm.pages.first { $0.module == .placesOfInterest }?.articleViewModels.map(\.title)
        XCTAssertEqual(titles, ["Burnaby", "Metrotown"])
    }

    /// The card design and the impression log use `cardIndex`, so a rebuild must not change it.
    func testPlacesCardsKeepTheirIndexWhenACardIsHidden() {
        let (vm, _) = makeViewModel()
        let project = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))
        let places = ["Burnaby", "Deer Lake", "Metrotown", "Central Park", "Deer Lake Park"].enumerated().map { index, title in
            WMFForYouPlace(article: WMFForYouArticle(title: title, project: project, description: nil, thumbnailURL: nil), distanceMeters: Double(index * 100))
        }
        vm.forYouViewModel = WMFForYouViewModel(
            response: WMFForYouResponse(interestTopicRandomArticles: [], interestPageRelatedArticles: [], becauseYouReadArticles: nil, continueReadingArticles: nil),
            placesOfInterest: .places(places),
            summaryDataController: MockArticleSummaryDataController()
        )
        let placesCards = { vm.forYouViewModel?.pages.first { $0.module == .placesOfInterest }?.articleViewModels ?? [] }
        XCTAssertEqual(placesCards().map(\.cardIndex), [0, 1, 2, 3])

        vm.hideCard(key: placesCards()[2].cardUniqueKey)

        let cards = placesCards()
        XCTAssertEqual(cards.map(\.title), ["Burnaby", "Deer Lake", "Central Park", "Deer Lake Park"])
        XCTAssertEqual(cards.map(\.cardIndex), [0, 1, 3, 2], "Kept cards keep their index, and the new card takes the freed one")
    }

    /// Without the developer setting for the new modules there is no module and no nearby search.
    func testPlacesOfInterestNeedsTheDeveloperSetting() async {
        let searchService = WMFMockJSONService(json: "{}")
        let dataController = WMFHomeDataController(
            userDefaultsStore: WMFMockKeyValueStore(),
            articleSearchDataController: WMFArticleSearchDataController(basicService: searchService),
            placesLocationDataController: WMFPlacesLocationDataController(userDefaultsStore: WMFMockKeyValueStore()),
            newForYouModulesAreEnabled: { false }
        )
        let vm = WMFHomeViewModel(dataController: dataController, selectedLanguage: WMFLanguage(languageCode: "en", languageVariantCode: nil))
        vm.forYouViewModel = WMFForYouViewModel(
            response: WMFForYouResponse(interestTopicRandomArticles: [], interestPageRelatedArticles: [], becauseYouReadArticles: nil, continueReadingArticles: nil),
            placesOfInterest: .needsLocation,
            summaryDataController: MockArticleSummaryDataController()
        )

        vm.reloadPlacesOfInterest()

        XCTAssertFalse(vm.forYouViewModel?.moduleVisibility.placesOfInterest ?? true)
        XCTAssertFalse(vm.forYouViewModel?.pages.contains { $0.module == .placesOfInterest } ?? true)
        XCTAssertTrue(searchService.requestedURLs.isEmpty)
    }

    // MARK: - Selected Language Clears Feeds

    func testChangingLanguageResetsTheForYouFeed() {
        let (vm, _) = makeViewModel()
        let english = WMFLanguage(languageCode: "en", languageVariantCode: nil)
        let spanish = WMFLanguage(languageCode: "es", languageVariantCode: nil)

        vm.selectedLanguage = english
        vm.forYouViewModel = WMFForYouViewModel(response: WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        ))
        vm.forYouFeedError = URLError(.notConnectedToInternet)
        XCTAssertNotNil(vm.forYouViewModel)

        vm.selectedLanguage = spanish

        XCTAssertNil(vm.forYouViewModel)
        XCTAssertNil(vm.forYouFeedError, "The error described the previous language's fetch, so it must not stay on screen while the new one is loaded")
        XCTAssertTrue(vm.communityPages.isEmpty)
    }

    func testChangingLanguageClearsCommunityFeed() {
        let (vm, _) = makeViewModel()
        let english = WMFLanguage(languageCode: "en", languageVariantCode: nil)
        let spanish = WMFLanguage(languageCode: "es", languageVariantCode: nil)

        vm.selectedLanguage = english
        vm.selectedLanguage = spanish

        XCTAssertTrue(vm.communityPages.isEmpty)
    }

    /// Waits on the main actor until `condition` holds. Gives up after about two seconds, so a
    /// broken test fails instead of hanging the suite.
    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<200 {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return condition()
    }

    private let emptyFeed = WMFFeedAPIResponse(todaysFeaturedArticle: nil, mostRead: nil, image: nil, news: nil)

    /// The English load is still in flight when the reader picks Spanish, and it finishes after the
    /// Spanish feed is on screen. It belongs to the old language, so it must not replace that feed.
    func testACommunityLoadFinishingAfterALanguageChangeIsDropped() async {
        let english = WMFLanguage(languageCode: "en", languageVariantCode: nil)
        let spanish = WMFLanguage(languageCode: "es", languageVariantCode: nil)
        let englishProjectID = WMFProject.wikipedia(english).id
        // A day with content, so that the feed does not go back to earlier days by itself.
        let withContent = try? JSONDecoder().decode(WMFFeedAPIResponse.self, from: Data(#"{ "tfa": { "title": "Black_hole" } }"#.utf8))
        let feed = WMFMockGatedFeedDataController(response: withContent ?? emptyFeed) { project, _ in
            project.id == englishProjectID
        }
        let vm = WMFHomeViewModel(dataController: makeDataController(feed: feed))
        vm.selectedTab = .community

        vm.selectedLanguage = english
        let englishIsHeld = await feed.waitUntilHeld()
        XCTAssertTrue(englishIsHeld)

        vm.selectedLanguage = spanish
        let spanishLoaded = await waitUntil { !vm.communityPages.isEmpty }
        XCTAssertTrue(spanishLoaded)

        await feed.releaseHeld()
        // Give the English task the time to finish and, without its cancellation checks, write.
        try? await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertEqual(vm.communityPages.map(\.project.id), [WMFProject.wikipedia(spanish).id])
        XCTAssertFalse(vm.isLoadingCommunity)
        XCTAssertNil(vm.communityFeedError)
    }

    // MARK: - Community empty feed and errors

    func testCommunityFeedIsEmptyWhenEveryModuleIsOff() async {
        let feed = WMFMockGatedFeedDataController(response: emptyFeed, holdCount: 0) { _, _ in false }
        let controller = makeDataController(feed: feed)
        controller.setCommunityFeaturedArticleIsOn(false)
        controller.setCommunityTopReadIsOn(false)
        controller.setCommunityInTheNewsIsOn(false)
        controller.setCommunityOnThisDayIsOn(false)
        controller.setCommunityPictureOfTheDayIsOn(false)
        let vm = WMFHomeViewModel(dataController: controller)
        vm.selectedTab = .community
        vm.selectedLanguage = WMFLanguage(languageCode: "en", languageVariantCode: nil)
        let loaded = await waitUntil { !vm.communityPages.isEmpty }
        XCTAssertTrue(loaded)

        XCTAssertTrue(vm.isCommunityFeedEmpty)
    }

    /// Hiding every card of today from the menu must not trap the reader in the empty state: its
    /// button opens settings, which cannot unhide cards, and the feed's "See past" would be gone.
    func testHidingEveryCardKeepsTheFeed() async {
        let tfa = try? JSONDecoder().decode(WMFFeedAPIResponse.self, from: Data(#"{ "tfa": { "title": "Black_hole" } }"#.utf8))
        let feed = WMFMockGatedFeedDataController(response: tfa ?? emptyFeed, holdCount: 0) { _, _ in false }
        let vm = WMFHomeViewModel(dataController: makeDataController(feed: feed))
        vm.selectedTab = .community
        vm.selectedLanguage = WMFLanguage(languageCode: "en", languageVariantCode: nil)
        let loaded = await waitUntil { !vm.communityPages.isEmpty }
        XCTAssertTrue(loaded)

        for page in vm.communityPages {
            for module in WMFCommunityModule.allCases {
                if let key = page.hideKey(for: module) { vm.hideCard(key: key) }
            }
        }

        XCTAssertFalse(vm.isCommunityFeedEmpty)
    }

    // MARK: - Community days without content

    /// Makes a view model whose feed has content only on the days `daysWithContent` (0 is today,
    /// 1 yesterday). On this day is off, so its own endpoint is never asked.
    private func makeCommunityViewModel(daysWithContent: Set<Int>) -> (WMFHomeViewModel, WMFDatedFeedDataController) {
        let withContent = try? JSONDecoder().decode(WMFFeedAPIResponse.self, from: Data(#"{ "tfa": { "title": "Black_hole" } }"#.utf8))
        let feed = WMFDatedFeedDataController(withContent: withContent ?? emptyFeed, empty: emptyFeed, daysWithContent: daysWithContent)
        let controller = makeDataController(feed: feed)
        controller.setCommunityOnThisDayIsOn(false)
        let vm = WMFHomeViewModel(dataController: controller)
        vm.selectedTab = .community
        return (vm, feed)
    }

    /// A small wiki often has nothing yet for today. The feed goes back to yesterday by itself.
    func testAnEmptyTodayLoadsTheDayBefore() async {
        let (vm, _) = makeCommunityViewModel(daysWithContent: [1])
        vm.selectedLanguage = WMFLanguage(languageCode: "sco", languageVariantCode: nil)

        let loaded = await waitUntil { vm.communityPages.count == 2 && !vm.isLoadingCommunityPreviousPage }
        XCTAssertTrue(loaded)
        XCTAssertFalse(vm.hasCommunityContent(vm.communityPages[0]))
        XCTAssertTrue(vm.hasCommunityContent(vm.communityPages[1]))
    }

    /// Yesterday is fetched together with today, so an empty today costs no second wait and
    /// no second request.
    func testAnEmptyTodayShowsYesterdayFromTheParallelFetch() async {
        let (vm, feed) = makeCommunityViewModel(daysWithContent: [1])
        vm.selectedLanguage = WMFLanguage(languageCode: "sco", languageVariantCode: nil)

        let loaded = await waitUntil { vm.communityPages.count == 2 && !vm.isLoadingCommunityPreviousPage && !vm.isLoadingCommunity }
        XCTAssertTrue(loaded)
        let calls = await feed.callCount
        XCTAssertEqual(calls, 2)
    }

    /// "See past" skips days with nothing to show, so a tap always adds a day the reader can see.
    func testSeePastSkipsDaysWithNothingToShow() async {
        let (vm, feed) = makeCommunityViewModel(daysWithContent: [0, 3])
        vm.selectedLanguage = WMFLanguage(languageCode: "yo", languageVariantCode: nil)
        let loaded = await waitUntil { vm.communityPages.count == 1 }
        XCTAssertTrue(loaded)

        vm.loadCommunityPreviousPage()
        let skipped = await waitUntil { !vm.isLoadingCommunityPreviousPage && vm.communityPages.count == 4 }
        XCTAssertTrue(skipped)
        XCTAssertTrue(vm.hasCommunityContent(vm.communityPages[3]))
        let calls = await feed.callCount
        XCTAssertEqual(calls, 4)
    }

    // MARK: - Community refresh and "See past"

    private func makeGatedCommunityViewModel() async -> (WMFHomeViewModel, WMFDayGatedFeedDataController) {
        let withContent = try? JSONDecoder().decode(WMFFeedAPIResponse.self, from: Data(#"{ "tfa": { "title": "Black_hole" } }"#.utf8))
        let feed = WMFDayGatedFeedDataController(response: withContent ?? emptyFeed)
        let vm = WMFHomeViewModel(dataController: makeDataController(feed: feed))
        vm.selectedTab = .community
        vm.selectedLanguage = WMFLanguage(languageCode: "en", languageVariantCode: nil)
        let loaded = await waitUntil { vm.communityPages.count == 1 }
        XCTAssertTrue(loaded)
        return (vm, feed)
    }

    private func daysAgo(_ vm: WMFHomeViewModel) -> [Int] {
        vm.communityPages.map { WMFDayGatedFeedDataController.daysAgo($0.feedDate) }
    }

    /// Brings the feed to today and yesterday. Yesterday comes from the parallel fetch of the
    /// first load, so the first "See past" tap needs no request.
    private func loadYesterday(_ vm: WMFHomeViewModel) async {
        vm.loadCommunityPreviousPage()
        let loaded = await waitUntil { vm.communityPages.count == 2 && !vm.isLoadingCommunityPreviousPage }
        XCTAssertTrue(loaded)
        XCTAssertEqual(daysAgo(vm), [0, 1])
    }

    /// The reader taps "See past" while a pull to refresh runs, and the refresh finishes first. The
    /// day belongs to the feed the refresh replaced, so it is dropped, and the next tap loads
    /// yesterday.
    func testSeePastStartedDuringARefreshIsDroppedWhenTheRefreshFinishesFirst() async {
        let (vm, feed) = await makeGatedCommunityViewModel()
        await loadYesterday(vm)

        await feed.hold(day: 0)
        let refresh = Task { await vm.refreshCommunityFeed() }
        let refreshIsHeld = await feed.waitUntilHeld(day: 0)
        XCTAssertTrue(refreshIsHeld)

        await feed.hold(day: 2)
        vm.loadCommunityPreviousPage()
        let seePastIsHeld = await feed.waitUntilHeld(day: 2)
        XCTAssertTrue(seePastIsHeld)

        await feed.release(day: 0)
        await refresh.value
        await feed.release(day: 2)
        try? await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertEqual(daysAgo(vm), [0])
        XCTAssertFalse(vm.isLoadingCommunityPreviousPage)

        vm.loadCommunityPreviousPage()
        let loaded = await waitUntil { vm.communityPages.count == 2 && !vm.isLoadingCommunityPreviousPage }
        XCTAssertTrue(loaded)
        XCTAssertEqual(daysAgo(vm), [0, 1])
    }

    /// The reader taps "See past", then pulls to refresh, and the refresh fails. The feed on screen
    /// stays, so the day it asked for still arrives, and the next tap continues from it.
    func testSeePastFinishesWhenTheRefreshFails() async {
        let (vm, feed) = await makeGatedCommunityViewModel()
        await loadYesterday(vm)

        await feed.hold(day: 2)
        vm.loadCommunityPreviousPage()
        let seePastIsHeld = await feed.waitUntilHeld(day: 2)
        XCTAssertTrue(seePastIsHeld)

        await feed.fail(day: 0)
        await vm.refreshCommunityFeed()
        await feed.release(day: 2)

        let loaded = await waitUntil { vm.communityPages.count == 3 && !vm.isLoadingCommunityPreviousPage }
        XCTAssertTrue(loaded)
        XCTAssertEqual(daysAgo(vm), [0, 1, 2])
        XCTAssertNil(vm.communityFeedError)
        XCTAssertNil(vm.communityTodayError, "Today is on screen, so a failed refresh needs no note")

        vm.loadCommunityPreviousPage()
        let loadedMore = await waitUntil { vm.communityPages.count == 4 && !vm.isLoadingCommunityPreviousPage }
        XCTAssertTrue(loadedMore)
        XCTAssertEqual(daysAgo(vm), [0, 1, 2, 3])
    }

    /// A day that does not follow the oldest day of the feed is never appended, whatever its
    /// timing. Here a refresh replaced the feed while "See past" waited for day 2.
    func testOnlyTheDayBeforeTheOldestDayIsAppended() async {
        let (vm, feed) = await makeGatedCommunityViewModel()
        await loadYesterday(vm)

        await feed.hold(day: 2)
        vm.loadCommunityPreviousPage()
        let seePastIsHeld = await feed.waitUntilHeld(day: 2)
        XCTAssertTrue(seePastIsHeld)

        await vm.refreshCommunityFeed()
        XCTAssertEqual(daysAgo(vm), [0])
        await feed.release(day: 2)
        try? await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertEqual(daysAgo(vm), [0], "Day 2 would leave a gap where yesterday belongs")
    }

    // MARK: - Community stored page and day change

    private let english = WMFLanguage(languageCode: "en", languageVariantCode: nil)

    private var feedWithContent: WMFFeedAPIResponse {
        (try? JSONDecoder().decode(WMFFeedAPIResponse.self, from: Data(#"{ "tfa": { "title": "Black_hole" } }"#.utf8))) ?? emptyFeed
    }

    /// Puts yesterday's page on disk, as a launch on an earlier day leaves it.
    private func storeYesterday(project: WMFProject) throws {
        let yesterday = WMFFeedDay.today().adding(days: -1)
        let response = WMFCommunityResponse(date: yesterday.date, feedResponse: feedWithContent, onThisDay: nil)
        let entry = WMFHomeCommunityFirstPageCacheEntry(date: yesterday.date, response: response)
        try WMFDataEnvironment.current.sharedCacheStore?.save(key: WMFHomeDataController.communityCacheKey(for: project), value: entry)
    }

    private func configureCacheStore() async {
        WMFDataEnvironment.current.sharedCacheStore = WMFMockKeyValueStore()
    }

    /// The first open of a day shows the page stored on an earlier day before any answer from
    /// the network, with its own date. Today then replaces it.
    func testAStoredEarlierDayShowsWhileTodayLoads() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureCacheStore) {
            let project = WMFProject.wikipedia(english)
            try storeYesterday(project: project)
            let feed = WMFDayGatedFeedDataController(response: feedWithContent)
            await feed.hold(day: 0)
            let vm = WMFHomeViewModel(dataController: makeDataController(feed: feed), selectedLanguage: english)
            vm.selectedTab = .community
            vm.loadCommunityFeedIfNeeded()

            let storedShows = await waitUntil { vm.communityPages.count == 1 }
            XCTAssertTrue(storedShows)
            XCTAssertEqual(vm.communityPages.first?.day, WMFFeedDay.today().adding(days: -1))
            XCTAssertEqual(vm.communityPages.first?.isToday, false)
            XCTAssertTrue(vm.isLoadingCommunity)

            await feed.release(day: 0)
            let todayShows = await waitUntil { vm.communityPages.first?.day == WMFFeedDay.today() && !vm.isLoadingCommunity }
            XCTAssertTrue(todayShows)
            XCTAssertEqual(vm.communityPages.first?.isToday, true)
            XCTAssertNil(vm.communityTodayError)
        }
    }

    /// Today has content, so the load ends without a wait for the parallel fetch of yesterday.
    func testTheLoadDoesNotWaitForYesterdayWhenTodayHasContent() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureCacheStore) {
            let feed = WMFDayGatedFeedDataController(response: feedWithContent)
            await feed.hold(day: 1)
            let vm = WMFHomeViewModel(dataController: makeDataController(feed: feed), selectedLanguage: english)
            vm.selectedTab = .community
            vm.loadCommunityFeedIfNeeded()

            let loaded = await waitUntil { vm.communityPages.first?.day == WMFFeedDay.today() && !vm.isLoadingCommunity }
            XCTAssertTrue(loaded)
            let yesterdayIsHeld = await feed.waitUntilHeld(day: 1)
            XCTAssertTrue(yesterdayIsHeld, "Yesterday is still in flight")
            await feed.release(day: 1)
        }
    }

    /// Offline on the first open of a day: the stored earlier day stays on screen with a note,
    /// not the full-screen error.
    func testOfflineFirstOpenOfADayKeepsTheStoredDay() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureCacheStore) {
            let project = WMFProject.wikipedia(english)
            try storeYesterday(project: project)
            let feed = WMFDayGatedFeedDataController(response: feedWithContent)
            await feed.fail(day: 0)
            let vm = WMFHomeViewModel(dataController: makeDataController(feed: feed), selectedLanguage: english)
            vm.selectedTab = .community
            vm.loadCommunityFeedIfNeeded()

            let done = await waitUntil { !vm.isLoadingCommunity && !vm.communityPages.isEmpty }
            XCTAssertTrue(done)
            XCTAssertEqual(vm.communityPages.first?.day, WMFFeedDay.today().adding(days: -1))
            XCTAssertNil(vm.communityFeedError)
            XCTAssertNotNil(vm.communityTodayError)
        }
    }

    /// A second tap on Retry while the first retry runs starts no second request.
    func testRetryOfTodayRunsOnceAtATime() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureCacheStore) {
            let project = WMFProject.wikipedia(english)
            try storeYesterday(project: project)
            let feed = WMFDayGatedFeedDataController(response: feedWithContent)
            await feed.fail(day: 0)
            let vm = WMFHomeViewModel(dataController: makeDataController(feed: feed), selectedLanguage: english)
            vm.selectedTab = .community
            vm.loadCommunityFeedIfNeeded()
            let noteShows = await waitUntil { !vm.isLoadingCommunity && vm.communityTodayError != nil }
            XCTAssertTrue(noteShows)

            await feed.hold(day: 0)
            vm.retryCommunityToday()
            vm.retryCommunityToday()
            XCTAssertTrue(vm.isRetryingCommunityToday)
            let retryIsHeld = await feed.waitUntilHeld(day: 0)
            XCTAssertTrue(retryIsHeld)
            try? await Task.sleep(nanoseconds: 100_000_000)
            let heldRequests = await feed.heldCount(day: 0)
            XCTAssertEqual(heldRequests, 1)

            await feed.release(day: 0)
            let retryEnded = await waitUntil { !vm.isRetryingCommunityToday }
            XCTAssertTrue(retryEnded)
            XCTAssertNotNil(vm.communityTodayError, "Today still fails, so the note stays")
        }
    }

    /// The feed opens late on one day, and the reader loads an earlier day after midnight. The
    /// append must not count as a load of the new day, so the day change still opens today.
    func testAnEarlierDayAppendedAfterMidnightDoesNotHideTheDayChange() async throws {
        let feed = WMFDayGatedFeedDataController(response: feedWithContent)
        let vm = WMFHomeViewModel(dataController: makeDataController(feed: feed), selectedLanguage: english)
        vm.selectedTab = .community
        let lateYesterday = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -1, to: Date()))
        vm.loadCommunityFeedIfNeeded(now: lateYesterday)
        let opened = await waitUntil { vm.communityPages.count == 1 && !vm.isLoadingCommunity }
        XCTAssertTrue(opened)

        vm.loadCommunityPreviousPage()
        let appended = await waitUntil { vm.communityPages.count == 2 && !vm.isLoadingCommunityPreviousPage }
        XCTAssertTrue(appended)

        vm.refreshFeedsIfDayChanged()
        let reopened = await waitUntil { vm.communityPages.first?.day == WMFFeedDay.today() && !vm.isLoadingCommunity }
        XCTAssertTrue(reopened)
        XCTAssertEqual(vm.communityPages.first?.isToday, true)
    }

    /// A wiki without feed content must not start an endless run of requests.
    func testSkippingEmptyDaysStopsAtTheLimit() async {
        let (vm, feed) = makeCommunityViewModel(daysWithContent: [0])
        vm.selectedLanguage = WMFLanguage(languageCode: "ast", languageVariantCode: nil)
        let loaded = await waitUntil { vm.communityPages.count == 1 }
        XCTAssertTrue(loaded)

        vm.loadCommunityPreviousPage()
        let stopped = await waitUntil { !vm.isLoadingCommunityPreviousPage && vm.communityPages.count > 1 }
        XCTAssertTrue(stopped)
        try? await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertEqual(vm.communityPages.count, 1 + 1 + WMFHomeViewModel.maxEmptyCommunityDaysSkipped)
        let calls = await feed.callCount
        XCTAssertEqual(calls, 1 + 1 + WMFHomeViewModel.maxEmptyCommunityDaysSkipped)
    }

    /// With every module off the empty state shows. It must not set off a search for content.
    func testAnEmptyTodayWithEveryModuleOffLoadsNothingMore() async {
        let (vm, feed) = makeCommunityViewModel(daysWithContent: [1])
        let controller = vm.dataController
        controller.setCommunityFeaturedArticleIsOn(false)
        controller.setCommunityTopReadIsOn(false)
        controller.setCommunityInTheNewsIsOn(false)
        controller.setCommunityPictureOfTheDayIsOn(false)
        vm.selectedLanguage = WMFLanguage(languageCode: "simple", languageVariantCode: nil)
        let loaded = await waitUntil { vm.communityPages.count == 1 }
        XCTAssertTrue(loaded)
        try? await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertEqual(vm.communityPages.count, 1)
        // Today and the parallel fetch of yesterday, and nothing after them.
        let calls = await feed.callCount
        XCTAssertEqual(calls, 2)
    }

    func testTappingACommunityArticleReachesTheCoordinatorWithItsModuleAndAction() {
        let (vm, _) = makeViewModel()
        let project = WMFProject.wikipedia(WMFLanguage(languageCode: "ar", languageVariantCode: nil))
        var opened: (String, String, WMFCommunityModule, WMFCommunityArticleAction)?
        vm.didTapCommunityArticle = { title, project, module, action in opened = (title, project.id, module, action) }

        vm.performCommunityArticleAction(.openInBackgroundTab, title: "Black_hole", project: project, module: .topRead)

        XCTAssertEqual(opened?.0, "Black_hole")
        XCTAssertEqual(opened?.1, project.id)
        XCTAssertEqual(opened?.2, .topRead)
        XCTAssertEqual(opened?.3, .openInBackgroundTab)
    }

    /// The Save button turns into "Saved for later" at once, before the saved list reports back.
    func testSavingACommunityArticleMarksItSaved() {
        let (vm, _) = makeViewModel()
        let project = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))
        vm.didTapCommunityArticle = { _, _, _, _ in }

        vm.performCommunityArticleAction(.save, title: "Black_hole", project: project, module: .featuredArticle)
        XCTAssertTrue(vm.isCommunityArticleSaved(title: "Black_hole", project: project))

        vm.performCommunityArticleAction(.unsave, title: "Black_hole", project: project, module: .featuredArticle)
        XCTAssertFalse(vm.isCommunityArticleSaved(title: "Black_hole", project: project))
    }

    func testSavedStatesComeFromTheCoordinatorForLoadedArticles() async {
        let tfa = try? JSONDecoder().decode(WMFFeedAPIResponse.self, from: Data(#"{ "tfa": { "title": "Black_hole" }, "mostread": { "articles": [ { "title": "Octopus" } ] } }"#.utf8))
        let feed = WMFMockGatedFeedDataController(response: tfa ?? emptyFeed, holdCount: 0) { _, _ in false }
        let vm = WMFHomeViewModel(dataController: makeDataController(feed: feed))
        vm.isCommunityArticleSaved = { title, _ in title == "Octopus" }
        vm.selectedTab = .community
        vm.selectedLanguage = WMFLanguage(languageCode: "en", languageVariantCode: nil)
        let loaded = await waitUntil { !vm.communityPages.isEmpty }
        XCTAssertTrue(loaded)

        let project = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))
        XCTAssertTrue(vm.isCommunityArticleSaved(title: "Octopus", project: project))
        XCTAssertFalse(vm.isCommunityArticleSaved(title: "Black_hole", project: project))
    }

    /// A save or an unsave elsewhere changes one article. Only that article is asked about again.
    func testAChangeToOneArticleAsksOnlyAboutThatArticle() async {
        let tfa = try? JSONDecoder().decode(WMFFeedAPIResponse.self, from: Data(#"{ "tfa": { "title": "Black_hole" }, "mostread": { "articles": [ { "title": "Octopus" }, { "title": "Dog" } ] } }"#.utf8))
        let feed = WMFMockGatedFeedDataController(response: tfa ?? emptyFeed, holdCount: 0) { _, _ in false }
        let vm = WMFHomeViewModel(dataController: makeDataController(feed: feed))
        let savedList = WMFSavedTitlesSpy(savedTitles: ["Octopus"])
        vm.isCommunityArticleSaved = { title, _ in
            savedList.askedTitles.append(title)
            return savedList.savedTitles.contains(title)
        }
        vm.selectedTab = .community
        vm.selectedLanguage = WMFLanguage(languageCode: "en", languageVariantCode: nil)
        let loaded = await waitUntil { !vm.communityPages.isEmpty && !vm.isLoadingCommunity }
        XCTAssertTrue(loaded)
        let project = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))

        savedList.savedTitles = ["Dog"]
        savedList.askedTitles = []
        vm.refreshCommunitySavedStates { title, _ in title == "Dog" }

        XCTAssertEqual(savedList.askedTitles, ["Dog"])
        XCTAssertTrue(vm.isCommunityArticleSaved(title: "Dog", project: project))
        XCTAssertTrue(vm.isCommunityArticleSaved(title: "Octopus", project: project), "Octopus was not asked about, so it keeps its state")

        vm.refreshCommunitySavedStates()
        XCTAssertFalse(vm.isCommunityArticleSaved(title: "Octopus", project: project), "A full refresh asks about every article again")
    }

    func testMoreTopReadReachesTheCoordinatorWithEveryTitle() throws {
        let (vm, _) = makeViewModel()
        let project = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))
        let feedResponse = try JSONDecoder().decode(WMFFeedAPIResponse.self, from: Data(#"{ "mostread": { "articles": [ { "title": "A" }, { "title": "B" }, { "title": "C" }, { "title": "D" }, { "title": "E" }, { "title": "F" } ] } }"#.utf8))
        let page = WMFHomeCommunityViewModel(response: WMFCommunityResponse(date: Date(), feedResponse: feedResponse, onThisDay: nil), project: project)
        var opened: [String]?
        vm.didTapCommunityTopReadList = { titles, _, _ in opened = titles }

        vm.openCommunityTopReadList(for: page)

        XCTAssertEqual(opened, ["A", "B", "C", "D", "E", "F"])
    }

    func testTappingAnOnThisDayEventReachesTheCoordinatorWithThatEvent() throws {
        let (vm, _) = makeViewModel()
        let project = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))
        let feedResponse = try JSONDecoder().decode(WMFFeedAPIResponse.self, from: Data(#"{ "onthisday": [ { "text": "Nuremberg trials begin", "year": 1945, "pages": [] } ] }"#.utf8))
        let page = WMFHomeCommunityViewModel(response: WMFCommunityResponse(date: Date(), feedResponse: feedResponse, onThisDay: nil), project: project)
        var opened: (year: Int, text: String)?
        var didOpen = false
        vm.didTapCommunityOnThisDay = { _, _, event in
            didOpen = true
            opened = event
        }

        vm.openCommunityOnThisDay(for: page, event: page.onThisDayItems?.first)
        XCTAssertEqual(opened?.year, 1945)
        XCTAssertEqual(opened?.text, "Nuremberg trials begin")

        vm.openCommunityOnThisDay(for: page, event: nil)
        XCTAssertTrue(didOpen)
        XCTAssertNil(opened, "More on this day opens the list at its top")
    }

    func testTappingANewsStoryReachesTheCoordinatorWithTheWholeStory() throws {
        let (vm, _) = makeViewModel()
        let story = try JSONDecoder().decode(WMFFeedNewsItem.self, from: Data(#"{ "story": "A story", "links": [ { "title": "A" }, { "title": "B" } ] }"#.utf8))
        var opened: WMFFeedNewsItem?
        vm.didTapCommunityNewsStory = { story, _ in opened = story }

        vm.openCommunityNewsStory(story, project: .wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil)))

        XCTAssertEqual(opened?.links?.compactMap(\.title), ["A", "B"])
    }

    func testTappingThePictureOfTheDayReachesTheCoordinatorWithItsDate() {
        let (vm, _) = makeViewModel()
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        var opened: Date?
        vm.didTapCommunityPictureOfTheDay = { opened = $0 }

        vm.openCommunityPictureOfTheDay(date: date)

        XCTAssertEqual(opened, date)
    }

    func testCommunityFeedIsNotEmptyBeforeItLoads() {
        let (vm, _) = makeViewModel()
        XCTAssertFalse(vm.isCommunityFeedEmpty, "Loading and error states have their own views")
    }

    func testOfflineErrorsGetTheOfflineCopy() {
        let (vm, _) = makeViewModel()
        let offline = URLError(.notConnectedToInternet)
        XCTAssertEqual(vm.communityErrorTitle(for: offline), vm.forYouErrorTitle)
        XCTAssertEqual(vm.communityErrorSubtitle(for: offline), vm.forYouErrorSubtitle)
    }

    func testAWrappedOfflineErrorGetsTheOfflineCopy() {
        let (vm, _) = makeViewModel()
        let wrapped = NSError(domain: "WMFService", code: 1, userInfo: [NSUnderlyingErrorKey: URLError(.networkConnectionLost) as NSError])
        XCTAssertEqual(vm.communityErrorTitle(for: wrapped), vm.forYouErrorTitle)
    }

    func testOtherErrorsDoNotTellAnOnlineReaderToConnect() {
        let (vm, _) = makeViewModel()
        let serverError = URLError(.badServerResponse)
        XCTAssertEqual(vm.communityErrorTitle(for: serverError), vm.communityLoadErrorTitle)
        XCTAssertNotEqual(vm.communityErrorTitle(for: serverError), vm.forYouErrorTitle)
        XCTAssertEqual(vm.communityErrorTitle(for: DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: ""))), vm.communityLoadErrorTitle)
    }

    func testChangingLanguageStopsTheForYouLoadInFlight() {
        let (vm, _) = makeViewModel()
        vm.selectedTab = .forYou
        vm.selectedLanguage = WMFLanguage(languageCode: "en", languageVariantCode: nil)
        vm.loadForYouFeedIfNeeded()
        XCTAssertTrue(vm.isLoadingForYou)

        vm.selectedLanguage = WMFLanguage(languageCode: "es", languageVariantCode: nil)

        XCTAssertTrue(vm.isLoadingForYou)
        XCTAssertNil(vm.forYouViewModel)
    }

    func testPreviousPageNeedsAFirstPage() {
        let (vm, _) = makeViewModel()
        vm.selectedLanguage = WMFLanguage(languageCode: "en", languageVariantCode: nil)

        vm.loadCommunityPreviousPage()

        XCTAssertFalse(vm.isLoadingCommunityPreviousPage)
        XCTAssertNil(vm.communityPreviousPageError)
    }

    func testSettingSameLanguageDoesNotClearForYouFeed() {
        let (vm, _) = makeViewModel()
        let english = WMFLanguage(languageCode: "en", languageVariantCode: nil)
        vm.selectedLanguage = english
        vm.forYouViewModel = WMFForYouViewModel(response: WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        ))

        vm.selectedLanguage = english

        XCTAssertNotNil(vm.forYouViewModel)
    }

    // MARK: - Daily refresh

    private func makeForYouViewModel() -> WMFForYouViewModel {
        WMFForYouViewModel(response: WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        ))
    }

    /// Noon of today, which is always in the same calendar day as the moment a feed loads in a test.
    private var laterToday: Date {
        Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 60 * 60)
    }

    private var tomorrow: Date {
        Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
    }

    func testFeedIsDiscardedWhenTheDayChanges() {
        let (vm, _) = makeViewModel()
        vm.forYouViewModel = makeForYouViewModel()

        vm.refreshFeedsIfDayChanged(now: tomorrow)

        XCTAssertNil(vm.forYouViewModel)
    }

    func testFeedIsKeptWithinTheSameDay() {
        let (vm, _) = makeViewModel()
        vm.forYouViewModel = makeForYouViewModel()

        vm.refreshFeedsIfDayChanged(now: laterToday)

        XCTAssertNotNil(vm.forYouViewModel)
    }

    func testDayChangeDoesNothingWhenNoFeedIsLoaded() {
        let (vm, _) = makeViewModel()

        vm.refreshFeedsIfDayChanged(now: tomorrow)

        XCTAssertNil(vm.forYouViewModel)
        XCTAssertFalse(vm.isLoadingForYou)
        XCTAssertFalse(vm.isLoadingCommunity)
    }

    // MARK: - Refresh indicator

    func testRefreshIndicatorStartsOff() {
        let (vm, _) = makeViewModel()

        XCTAssertFalse(vm.isRefreshingForYou)
    }

    /// The indicator must still be on when the refresh returns, and must go off after the minimum
    /// time. A refresh replaces the For You view model, which removes the view that started the
    /// refresh, so the indicator must not depend on the task of that view.
    ///
    /// With no Core Data store the fetch fails immediately, which makes the timing exact and keeps
    /// the test off the network. The fixture holds the global state and puts the environment back,
    /// so this change cannot reach the other tests.
    func testRefreshIndicatorStaysOnAfterTheRefreshReturns() async {
        await fixture.withConfiguredEnvironment(configure: removeCoreDataStore) {
            let (vm, _) = makeViewModel()
            vm.selectedLanguage = WMFLanguage(languageCode: "en", languageVariantCode: nil)

            let start = Date()
            await vm.refreshForYouFeed(policy: .hardRefresh, minimumIndicatorDuration: 0.2)

            XCTAssertTrue(vm.isRefreshingForYou)

            await vm.refreshIndicatorTask?.value

            XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(start), 0.2)
            XCTAssertFalse(vm.isRefreshingForYou)
        }
    }

    /// With no language there is nothing to fetch, so the indicator must not appear at all.
    func testRefreshWithNoLanguageDoesNotShowTheIndicator() async {
        let (vm, _) = makeViewModel()
        vm.selectedLanguage = nil

        await vm.refreshForYouFeed(policy: .hardRefresh, minimumIndicatorDuration: 0.2)

        XCTAssertFalse(vm.isRefreshingForYou)
    }

    // MARK: - For You latency (T437479)

    private func configureForYouEnvironment() async throws {
        WMFDataEnvironment.current.coreDataStore = try await fixture.makeTemporaryCoreDataStore()
        WMFDataEnvironment.current.sharedCacheStore = WMFMockKeyValueStore()
    }

    /// A data controller whose For You fetch answers from mocked services, never the network.
    private func makeForYouDataController() -> WMFHomeDataController {
        let controller = WMFHomeDataController(
            feedDataController: WMFMockFeedDataController(response: emptyFeed),
            basicService: WMFMockBasicService(jsonResourceName: "random-articles-get"),
            userDefaultsStore: WMFMockKeyValueStore(),
            relatedPagesDataController: WMFRelatedPagesDataController(basicService: WMFMockBasicService(jsonResourceName: "related-pages-get"))
        )
        controller.setInterestTopics([.biology])
        return controller
    }

    /// The first load of the day fetches the feed, and its latency is logged once the feed shows.
    /// A second view model reads today's cache: that load never waited, so it logs nothing.
    func testTheLatencyIsLoggedForANetworkLoadButNotForACachedOne() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureForYouEnvironment) {
            let controller = makeForYouDataController()
            let english = WMFLanguage(languageCode: "en", languageVariantCode: nil)

            var logged: [Int] = []
            let vm = WMFHomeViewModel(dataController: controller, selectedLanguage: english)
            vm.logForYouLatency = { logged.append($0) }
            vm.selectedTab = .forYou
            vm.loadForYouFeedIfNeeded()

            let loaded = await waitUntil { vm.forYouViewModel != nil }
            XCTAssertTrue(loaded)
            XCTAssertEqual(logged.count, 1)
            XCTAssertGreaterThanOrEqual(logged.first ?? -1, 0)

            var loggedFromCache: [Int] = []
            let cachedVM = WMFHomeViewModel(dataController: controller, selectedLanguage: english)
            cachedVM.logForYouLatency = { loggedFromCache.append($0) }
            cachedVM.selectedTab = .forYou
            cachedVM.loadForYouFeedIfNeeded()

            let cachedLoaded = await waitUntil { cachedVM.forYouViewModel != nil }
            XCTAssertTrue(cachedLoaded)
            XCTAssertTrue(loggedFromCache.isEmpty)
        }
    }

    /// Pull to refresh always fetches, so each refresh logs its latency.
    func testEachRefreshLogsItsLatency() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureForYouEnvironment) {
            var logged: [Int] = []
            let vm = WMFHomeViewModel(dataController: makeForYouDataController(), selectedLanguage: WMFLanguage(languageCode: "en", languageVariantCode: nil))
            vm.logForYouLatency = { logged.append($0) }

            await vm.refreshForYouFeed(policy: .hardRefresh, minimumIndicatorDuration: 0)
            await vm.refreshForYouFeed(policy: .hardRefresh, minimumIndicatorDuration: 0)

            XCTAssertEqual(logged.count, 2)
        }
    }

    /// The reader changes the language during a pull to refresh. The feed that arrives belongs to
    /// the old language: it must not show, and its latency must not be logged.
    func testARefreshFinishingAfterALanguageChangeIsDropped() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureForYouEnvironment) {
            var logged: [Int] = []
            let vm = WMFHomeViewModel(dataController: makeForYouDataController(), selectedLanguage: WMFLanguage(languageCode: "en", languageVariantCode: nil))
            vm.logForYouLatency = { logged.append($0) }
            // On Community, the language change itself starts no For You load.
            vm.selectedTab = .community

            let refresh = Task { await vm.refreshForYouFeed(policy: .hardRefresh, minimumIndicatorDuration: 0) }
            while !vm.isRefreshingForYou {
                await Task.yield()
            }
            vm.selectedLanguage = WMFLanguage(languageCode: "es", languageVariantCode: nil)
            await refresh.value

            XCTAssertNil(vm.forYouViewModel)
            XCTAssertNil(vm.forYouFeedError)
            XCTAssertTrue(logged.isEmpty)
            let stopped = await waitUntil { !vm.isRefreshingForYou }
            XCTAssertTrue(stopped)
        }
    }

    /// A failed fetch shows no feed, so there is no latency to log.
    func testAFailedLoadLogsNoLatency() async {
        await fixture.withConfiguredEnvironment(configure: removeCoreDataStore) {
            var logged: [Int] = []
            let (vm, _) = makeViewModel()
            vm.selectedLanguage = WMFLanguage(languageCode: "en", languageVariantCode: nil)
            vm.logForYouLatency = { logged.append($0) }

            await vm.refreshForYouFeed(policy: .hardRefresh, minimumIndicatorDuration: 0)

            XCTAssertNotNil(vm.forYouFeedError)
            XCTAssertTrue(logged.isEmpty)
        }
    }

    /// A view model with a loaded For You feed. `logged` has one latency, from that first load.
    private func makeLoadedForYouViewModel(logged: @escaping (Int) -> Void) async -> WMFHomeViewModel {
        let vm = WMFHomeViewModel(dataController: makeForYouDataController(), selectedLanguage: WMFLanguage(languageCode: "en", languageVariantCode: nil))
        vm.logForYouLatency = logged
        vm.selectedTab = .forYou
        vm.isOnScreen = true
        vm.loadForYouFeedIfNeeded()
        let loaded = await waitUntil { vm.forYouViewModel != nil }
        XCTAssertTrue(loaded)
        return vm
    }

    /// Interests changed from Settings: nobody waits for the feed, so nothing is fetched or
    /// logged until the reader comes back to Home.
    func testAnInterestsChangeWhileHomeIsOffScreenFetchesOnlyWhenTheReaderComesBack() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureForYouEnvironment) {
            var logged: [Int] = []
            let vm = await makeLoadedForYouViewModel { logged.append($0) }
            vm.isOnScreen = false

            NotificationCenter.default.post(name: WMFNSNotification.forYouInterestsDidChange, object: nil)

            XCTAssertNil(vm.forYouViewModel)
            XCTAssertFalse(vm.isLoadingForYou)
            try? await Task.sleep(for: .milliseconds(200))
            XCTAssertNil(vm.forYouViewModel)
            XCTAssertEqual(logged.count, 1)

            // What the view controller does in viewWillAppear.
            vm.isOnScreen = true
            vm.loadCurrentTabFeedIfNeeded()

            let reloaded = await waitUntil { vm.forYouViewModel != nil }
            XCTAssertTrue(reloaded)
            // The stored feed was removed, so this load fetched and logged.
            XCTAssertEqual(logged.count, 2)
        }
    }

    func testAnInterestsChangeWhileForYouIsOnScreenFetchesOnce() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureForYouEnvironment) {
            var logged: [Int] = []
            let vm = await makeLoadedForYouViewModel { logged.append($0) }

            NotificationCenter.default.post(name: WMFNSNotification.forYouInterestsDidChange, object: nil)
            XCTAssertTrue(vm.isLoadingForYou)
            // A second trigger during the load (a tab switch, for example) starts no second fetch.
            vm.loadCurrentTabFeedIfNeeded()

            let reloaded = await waitUntil { vm.forYouViewModel != nil }
            XCTAssertTrue(reloaded)
            try? await Task.sleep(for: .milliseconds(200))
            XCTAssertEqual(logged.count, 2)
        }
    }

    func testAnInterestsChangeWhileCommunityIsSelectedFetchesNothing() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureForYouEnvironment) {
            var logged: [Int] = []
            let vm = await makeLoadedForYouViewModel { logged.append($0) }
            vm.selectedTab = .community

            NotificationCenter.default.post(name: WMFNSNotification.forYouInterestsDidChange, object: nil)

            XCTAssertFalse(vm.isLoadingForYou)
            try? await Task.sleep(for: .milliseconds(200))
            XCTAssertNil(vm.forYouViewModel)
            XCTAssertEqual(logged.count, 1)
        }
    }

    func testTheLatencyIsLoggedInWholeMilliseconds() {
        XCTAssertEqual(WMFHomeViewModel.milliseconds(of: .milliseconds(2140)), 2140)
        XCTAssertEqual(WMFHomeViewModel.milliseconds(of: .seconds(3) + .microseconds(999)), 3000)
        XCTAssertEqual(WMFHomeViewModel.milliseconds(of: .zero), 0)
    }

    func testDayChangeClearsAnEarlierError() {
        let (vm, _) = makeViewModel()
        vm.forYouViewModel = makeForYouViewModel()
        vm.forYouFeedError = NSError(domain: "test", code: 1)

        vm.refreshFeedsIfDayChanged(now: tomorrow)

        XCTAssertNil(vm.forYouFeedError)
    }

    // MARK: - Logging helpers

    private func makeCard(title: String, module: WMFForYouModule) -> WMFForYouArticleCardViewModel {
        let article = WMFForYouArticle(title: title, project: .wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil)))
        let header = WMFForYouHeaderLabel(format: "Test %1$@", highlight: "")
        return WMFForYouArticleCardViewModel(article: article, headerLabel: header, module: module)
    }

    // MARK: - Impression deduplication

    func testCardImpressionFiresOnFirstShow() {
        let (vm, _) = makeViewModel()
        var impressions: [(String, Int)] = []
        vm.logCardImpression = { impressions.append(($0, $1)) }
        vm.forYouViewModel = makeForYouViewModel()

        let card = makeCard(title: "Octopus", module: .becauseYouRead)
        vm.forYouViewModel?.onShowCard?(card)

        XCTAssertEqual(impressions.count, 1)
        XCTAssertEqual(impressions.first?.0, "BecauseYouReadCard")
        XCTAssertEqual(impressions.first?.1, card.cardIndex)
    }

    func testCardImpressionDeduplicatesRepeatedShows() {
        let (vm, _) = makeViewModel()
        var impressionCount = 0
        vm.logCardImpression = { _, _ in impressionCount += 1 }
        vm.forYouViewModel = makeForYouViewModel()

        let card = makeCard(title: "Octopus", module: .becauseYouRead)
        vm.forYouViewModel?.onShowCard?(card)
        vm.forYouViewModel?.onShowCard?(card)
        vm.forYouViewModel?.onShowCard?(card)

        XCTAssertEqual(impressionCount, 1, "The same card appearing multiple times must log only one impression")
    }

    func testCardImpressionFiresAgainForDifferentCard() {
        let (vm, _) = makeViewModel()
        var impressionCount = 0
        vm.logCardImpression = { _, _ in impressionCount += 1 }
        vm.forYouViewModel = makeForYouViewModel()

        let card1 = makeCard(title: "Octopus", module: .becauseYouRead)
        let card2 = makeCard(title: "Squid", module: .becauseYouRead)
        vm.forYouViewModel?.onShowCard?(card1)
        vm.forYouViewModel?.onShowCard?(card1)
        vm.forYouViewModel?.onShowCard?(card2)

        XCTAssertEqual(impressionCount, 2, "A new card must log a fresh impression even after a duplicate was suppressed")
    }

    // MARK: - Save / unsave routing

    func testSaveCardCallsLogCardDidSave() {
        let (vm, _) = makeViewModel()
        var savedCard: WMFForYouArticleCardViewModel?
        var unsavedCard: WMFForYouArticleCardViewModel?
        vm.logCardDidSave = { savedCard = $0 }
        vm.logCardDidUnsave = { unsavedCard = $0 }
        vm.forYouViewModel = makeForYouViewModel()

        let card = makeForYouCardViewModel()
        vm.forYouViewModel?.onSaveCard?(card)

        XCTAssertTrue(savedCard === card)
        XCTAssertNil(unsavedCard, "Saving must not trigger the unsave callback")
    }

    func testUnsaveCardCallsLogCardDidUnsave() {
        let (vm, _) = makeViewModel()
        var savedCard: WMFForYouArticleCardViewModel?
        var unsavedCard: WMFForYouArticleCardViewModel?
        vm.logCardDidSave = { savedCard = $0 }
        vm.logCardDidUnsave = { unsavedCard = $0 }
        vm.forYouViewModel = makeForYouViewModel()

        let card = makeForYouCardViewModel()
        vm.forYouViewModel?.onUnsaveCard?(card)

        XCTAssertTrue(unsavedCard === card)
        XCTAssertNil(savedCard, "Unsaving must not trigger the save callback")
    }

    // MARK: - Customize interests routing

    func testCustomizeInterestsFromCardPassesModuleLoggingId() {
        let (vm, _) = makeViewModel()
        var capturedActionSource: String?
        var capturedElementId: String?
        vm.logDidTapCustomizeInterests = { capturedActionSource = $0; capturedElementId = $1 }
        vm.forYouViewModel = makeForYouViewModel()

        let card = makeCard(title: "Octopus", module: .becauseYouRead)
        vm.forYouViewModel?.onCustomizeInterests?(.card(card))

        XCTAssertEqual(capturedActionSource, "BecauseYouReadCard")
        XCTAssertEqual(capturedElementId, "feed_customize")
    }

    func testCustomizeInterestsFromEmptyFeedPassesEmptySource() {
        let (vm, _) = makeViewModel()
        var capturedActionSource: String?
        var capturedElementId: String?
        vm.logDidTapCustomizeInterests = { capturedActionSource = $0; capturedElementId = $1 }
        vm.forYouViewModel = makeForYouViewModel()

        vm.forYouViewModel?.onCustomizeInterests?(.emptyFeed)

        XCTAssertEqual(capturedActionSource, "feed_empty")
        XCTAssertEqual(capturedElementId, "customize_feed")
    }

}

/// A feed that has content only on some days, counted back from today.
actor WMFDatedFeedDataController: WMFFeedDataControlling {
    private let withContent: WMFFeedAPIResponse
    private let empty: WMFFeedAPIResponse
    private let daysWithContent: Set<Int>
    private(set) var callCount = 0

    init(withContent: WMFFeedAPIResponse, empty: WMFFeedAPIResponse, daysWithContent: Set<Int>) {
        self.withContent = withContent
        self.empty = empty
        self.daysWithContent = daysWithContent
    }

    func fetchFeed(project: WMFProject, date: Date) async throws -> WMFFeedAPIResponse {
        callCount += 1
        let calendar = Calendar(identifier: .gregorian)
        let daysAgo = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: Date())).day ?? 0
        return daysWithContent.contains(daysAgo) ? withContent : empty
    }
}

/// A feed with content on every day, whose requests a test can hold or fail one day at a time
/// (0 is today, 1 yesterday). Thus a test sets the order in which a refresh and "See past" finish.
actor WMFDayGatedFeedDataController: WMFFeedDataControlling {
    private let response: WMFFeedAPIResponse
    private var heldDays: Set<Int> = []
    private var failingDays: Set<Int> = []
    private var held: [Int: [CheckedContinuation<Void, Never>]] = [:]

    init(response: WMFFeedAPIResponse) {
        self.response = response
    }

    func hold(day: Int) { heldDays.insert(day) }
    func fail(day: Int) { failingDays.insert(day) }

    func release(day: Int) {
        heldDays.remove(day)
        held.removeValue(forKey: day)?.forEach { $0.resume() }
    }

    /// How many requests for `day` wait for a release.
    func heldCount(day: Int) -> Int { held[day]?.count ?? 0 }

    /// Gives up after about two seconds, so a broken test fails instead of hanging the suite.
    func waitUntilHeld(day: Int) async -> Bool {
        for _ in 0..<200 {
            if !(held[day] ?? []).isEmpty { return true }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return !(held[day] ?? []).isEmpty
    }

    func fetchFeed(project: WMFProject, date: Date) async throws -> WMFFeedAPIResponse {
        let day = Self.daysAgo(date)
        if heldDays.contains(day) {
            await withCheckedContinuation { held[day, default: []].append($0) }
        }
        if failingDays.contains(day) {
            throw URLError(.badServerResponse)
        }
        return response
    }

    static func daysAgo(_ date: Date) -> Int {
        let calendar = Calendar(identifier: .gregorian)
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: Date())).day ?? 0
    }
}

/// Collects what a main actor callback receives. Main actor isolation makes it safe to capture in
/// the `@Sendable` callbacks of the view model.
@MainActor
private final class ShuffleRecorder {
    var values: [String] = []
}

/// The saved list of the coordinator, for tests: which titles are saved, and which titles the
/// view model asked about.
@MainActor
private final class WMFSavedTitlesSpy {
    var savedTitles: Set<String>
    var askedTitles: [String] = []

    init(savedTitles: Set<String>) {
        self.savedTitles = savedTitles
    }
}

// MARK: - Games card

extension WMFHomeViewModelTests {

    private var gamesEnglish: WMFLanguage { WMFLanguage(languageCode: "en", languageVariantCode: nil) }

    private func configureGamesEnvironment() async throws {
        WMFDataEnvironment.current.coreDataStore = try await fixture.makeTemporaryCoreDataStore()
        WMFDataEnvironment.current.sharedCacheStore = WMFMockKeyValueStore()
    }

    /// The On this day fixture has enough events for a game on every day. The random module is
    /// off, so the feed has no card that fetches a summary.
    private func makeGamesDataController(gamesIsOn: Bool) -> WMFHomeDataController {
        let controller = WMFHomeDataController(
            feedDataController: WMFMockFeedDataController(response: emptyFeed),
            basicService: WMFMockBasicService(jsonResourceName: "random-articles-get"),
            userDefaultsStore: WMFMockKeyValueStore(),
            relatedPagesDataController: WMFRelatedPagesDataController(basicService: WMFMockBasicService(jsonResourceName: "related-pages-get")),
            savedArticlesDataController: WMFSavedArticlesDataController(),
            onThisDayDataController: WMFOnThisDayDataController(basicService: WMFMockBasicService(jsonResourceName: "onthisday-events-05-07-get")),
            newForYouModulesAreEnabled: { true }
        )
        controller.setForYouRandomIsOn(false)
        controller.setForYouGamesIsOn(gamesIsOn)
        return controller
    }

    private func makeGamesHomeViewModel(dataController: WMFHomeDataController, language: WMFLanguage) -> WMFHomeViewModel {
        let vm = WMFHomeViewModel(dataController: dataController, selectedLanguage: language)
        vm.selectedTab = .forYou
        return vm
    }

    private func waitLonger(timeout: TimeInterval = 5, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(timeout * 100) {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return condition()
    }

    private func gamesPageCount(_ vm: WMFHomeViewModel) -> Int {
        vm.forYouViewModel?.pages.filter { $0.gamesTeaser != nil }.count ?? 0
    }

    func testTheFeedGetsTodaysGamesCard() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureGamesEnvironment) {
            let vm = makeGamesHomeViewModel(dataController: makeGamesDataController(gamesIsOn: true), language: gamesEnglish)
            vm.loadForYouFeedIfNeeded()

            let arrived = await waitLonger { vm.forYouViewModel?.gamesTeaser != nil }
            XCTAssertTrue(arrived)
            let teaser = try XCTUnwrap(vm.forYouViewModel?.gamesTeaser)
            XCTAssertEqual(teaser.dailyGameDate, DateFormatter.onThisDayAPIDateFormatter.string(from: Date()))
            XCTAssertEqual(teaser.project, .wikipedia(gamesEnglish))
            XCTAssertEqual(teaser.state, .notStarted)
            XCTAssertEqual(gamesPageCount(vm), 1)
        }
    }

    /// The reader turns the module on when the feed is on screen. The card arrives after the feed,
    /// so the feed is built again with it, and the reader stays on the page they were on.
    func testTheGamesCardArrivingAfterTheFeedRebuildsItAndKeepsThePosition() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureGamesEnvironment) {
            let controller = makeGamesDataController(gamesIsOn: false)
            let vm = makeGamesHomeViewModel(dataController: controller, language: gamesEnglish)
            vm.loadForYouFeedIfNeeded()
            let loaded = await waitLonger { vm.forYouViewModel != nil }
            XCTAssertTrue(loaded)
            let feedBefore = try XCTUnwrap(vm.forYouViewModel)
            XCTAssertNil(feedBefore.gamesTeaser)
            feedBefore.rememberViewedModule(feedBefore.endOfFeedViewModel.id)

            controller.setForYouGamesIsOn(true)

            let rebuilt = await waitLonger { vm.forYouViewModel?.gamesTeaser != nil }
            XCTAssertTrue(rebuilt)
            let feedAfter = try XCTUnwrap(vm.forYouViewModel)
            XCTAssertFalse(feedAfter === feedBefore)
            XCTAssertEqual(feedAfter.lastViewedModuleID, feedAfter.endOfFeedViewModel.id)
            XCTAssertEqual(gamesPageCount(vm), 1)
        }
    }

    /// A rebuild of the feed in the same day uses the card it has: no second fetch, and the
    /// card keeps its state.
    func testARebuildKeepsTodaysGamesCard() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureGamesEnvironment) {
            let vm = makeGamesHomeViewModel(dataController: makeGamesDataController(gamesIsOn: true), language: gamesEnglish)
            vm.loadForYouFeedIfNeeded()
            let arrived = await waitLonger { vm.forYouViewModel?.gamesTeaser != nil }
            XCTAssertTrue(arrived)
            let feedBefore = try XCTUnwrap(vm.forYouViewModel)
            let teaserBefore = try XCTUnwrap(feedBefore.gamesTeaser)

            await vm.refreshForYouFeed(policy: .rebuild, minimumIndicatorDuration: 0)

            let feedAfter = try XCTUnwrap(vm.forYouViewModel)
            XCTAssertFalse(feedAfter === feedBefore)
            XCTAssertTrue(feedAfter.gamesTeaser === teaserBefore)

            // A second fetch takes some milliseconds. Give it time to arrive, then make sure that
            // none came.
            let replaced = await waitLonger(timeout: 0.5) { vm.forYouViewModel?.gamesTeaser !== teaserBefore }
            XCTAssertFalse(replaced)
            XCTAssertEqual(gamesPageCount(vm), 1)
        }
    }

    func testThereIsNoGamesCardWhenTheModuleIsOff() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureGamesEnvironment) {
            let vm = makeGamesHomeViewModel(dataController: makeGamesDataController(gamesIsOn: false), language: gamesEnglish)
            vm.loadForYouFeedIfNeeded()

            let loaded = await waitLonger { vm.forYouViewModel != nil }
            XCTAssertTrue(loaded)
            XCTAssertNil(vm.forYouViewModel?.gamesTeaser)
            XCTAssertEqual(gamesPageCount(vm), 0)
        }
    }

    /// The reader changes to a language that has no game. The English card goes with the English
    /// feed, and the new feed has no card.
    func testALanguageWithoutGamesDropsTheGamesCard() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureGamesEnvironment) {
            let vm = makeGamesHomeViewModel(dataController: makeGamesDataController(gamesIsOn: true), language: gamesEnglish)
            vm.loadForYouFeedIfNeeded()
            let arrived = await waitLonger { vm.forYouViewModel?.gamesTeaser != nil }
            XCTAssertTrue(arrived)

            vm.selectedLanguage = WMFLanguage(languageCode: "it", languageVariantCode: nil)

            let loaded = await waitLonger { vm.forYouViewModel != nil && !vm.isLoadingForYou }
            XCTAssertTrue(loaded)
            XCTAssertNil(vm.forYouViewModel?.gamesTeaser)
            XCTAssertEqual(gamesPageCount(vm), 0)
        }
    }

    /// On a new day the feed is loaded again, and the old card is not kept: a new card is fetched.
    func testANewDayFetchesANewGamesCard() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureGamesEnvironment) {
            let vm = makeGamesHomeViewModel(dataController: makeGamesDataController(gamesIsOn: true), language: gamesEnglish)
            vm.loadForYouFeedIfNeeded()
            let arrived = await waitLonger { vm.forYouViewModel?.gamesTeaser != nil }
            XCTAssertTrue(arrived)
            let teaserBefore = try XCTUnwrap(vm.forYouViewModel?.gamesTeaser)

            vm.refreshFeedsIfDayChanged(now: tomorrow)
            XCTAssertNil(vm.forYouViewModel)

            let newCard = await waitLonger {
                guard let teaser = vm.forYouViewModel?.gamesTeaser else { return false }
                return teaser !== teaserBefore
            }
            XCTAssertTrue(newCard)
            XCTAssertEqual(gamesPageCount(vm), 1)
        }
    }
}

/// The location permission for a test, which the test changes while the view model reads it.
@MainActor
private final class LocationPermissionStub {
    var isAllowed = false
}
