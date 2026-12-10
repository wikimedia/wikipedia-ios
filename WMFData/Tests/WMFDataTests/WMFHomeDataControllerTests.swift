import XCTest
import CoreData
import WMFDataTestSupport

@testable import WMFData
@testable import WMFDataMocks

final class WMFHomeDataControllerTests: XCTestCase {

    private let enProject = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))
    private let fixture = WMFDataTestFixture()

    override func setUp() async throws {
        try await super.setUp()
        await fixture.setUp()
        let store = try await fixture.makeTemporaryCoreDataStore()
        WMFDataEnvironment.current.coreDataStore = store
        WMFDataEnvironment.current.sharedCacheStore = WMFMockKeyValueStore()
        await fixture.resetWMFDataTestState()
    }

    override func tearDown() async throws {
        await fixture.tearDown()
        try await super.tearDown()
    }

    private let stubResponse = WMFFeedAPIResponse(todaysFeaturedArticle: nil, mostRead: nil, image: nil, news: nil)

    private func makeController() -> (WMFHomeDataController, WMFMockFeedDataController) {
        let spy = WMFMockFeedDataController(response: stubResponse)
        let controller = WMFHomeDataController(feedDataController: spy)
        return (controller, spy)
    }

    // MARK: - fetchForYou

    private func makeForYouController(topics: [WMFArticleTopic], relatedPagesDataController: WMFRelatedPagesDataController = WMFRelatedPagesDataController(basicService: WMFMockBasicService(jsonResourceName: "related-pages-get")), variantTitlesDataController: WMFVariantTitlesDataController = WMFVariantTitlesDataController(basicService: WMFMockServiceNoInternetConnection())) -> WMFHomeDataController {
        let store = WMFMockKeyValueStore()
        let service = WMFMockBasicService(jsonResourceName: "random-articles-get")
        let controller = WMFHomeDataController(
            feedDataController: WMFMockFeedDataController(response: stubResponse),
            basicService: service,
            userDefaultsStore: store,
            relatedPagesDataController: relatedPagesDataController,
            savedArticlesDataController: WMFSavedArticlesDataController(),
            variantTitlesDataController: variantTitlesDataController
        )
        controller.setInterestTopics(topics)
        return controller
    }

    private func seedPageInterests(_ titles: [String], project: WMFProject) async throws {
        let pageInterestController = try WMFPageInterestDataController()
        for title in titles {
            try await pageInterestController.addPageInterest(title: title, project: project)
        }
    }

    /// The search response carries a description and a thumbnail for each article. The mapping
    /// must keep them, so a card can show its content without a summary fetch.
    func testFetchForYouKeepsTheSearchMetadataOnTopicArticles() async throws {
        let controller = makeForYouController(topics: [.biology])
        let response = try await controller.fetchForYou(project: enProject)

        let articles = response.interestTopicRandomArticles.first?.articles ?? []
        XCTAssertFalse(articles.isEmpty)
        XCTAssertTrue(articles.contains { $0.description != nil }, "The description from the search response must survive the mapping")
        XCTAssertTrue(articles.contains { $0.thumbnailURL != nil }, "The thumbnail from the search response must survive the mapping")
    }

    func testFetchForYouKeepsTheSearchMetadataOnPageInterestArticles() async throws {
        try await seedPageInterests(["Cat"], project: enProject)
        let controller = makeForYouController(topics: [])
        let response = try await controller.fetchForYou(project: enProject)

        let articles = response.interestPageRelatedArticles.first?.articles ?? []
        XCTAssertFalse(articles.isEmpty)
        XCTAssertTrue(articles.contains { $0.description != nil }, "The description from the search response must survive the mapping")
        XCTAssertTrue(articles.contains { $0.thumbnailURL != nil }, "The thumbnail from the search response must survive the mapping")
    }

    /// A Taiwan reader must see the Traditional title, and the card must keep the canonical title
    /// to open the article.
    func testFetchForYouKeepsTheVariantTitleOnPageInterestArticles() async throws {
        let taiwan = WMFProject.wikipedia(WMFLanguage(languageCode: "zh", languageVariantCode: "zh-Hant-TW"))
        try await seedPageInterests(["软件"], project: taiwan)
        let related = WMFRelatedPagesDataController(basicService: WMFMockBasicService(jsonResourceName: "related-pages-display-title-get"))
        let controller = makeForYouController(topics: [], relatedPagesDataController: related)
        let response = try await controller.fetchForYou(project: taiwan)

        let articles = response.interestPageRelatedArticles.first?.articles ?? []
        let software = try XCTUnwrap(articles.first { $0.title == "软件" })
        XCTAssertEqual(software.displayTitle, "軟體")
    }

    /// The page interest is stored with its canonical title, so the header must get its variant
    /// title from the API: "Because of your interest: 軟體", not "软件".
    func testFetchForYouGivesThePageInterestItsVariantTitle() async throws {
        let taiwan = WMFProject.wikipedia(WMFLanguage(languageCode: "zh", languageVariantCode: "zh-Hant-TW"))
        try await seedPageInterests(["软件"], project: taiwan)
        let controller = makeForYouController(
            topics: [],
            relatedPagesDataController: WMFRelatedPagesDataController(basicService: WMFMockBasicService(jsonResourceName: "related-pages-display-title-get")),
            variantTitlesDataController: WMFVariantTitlesDataController(basicService: WMFMockBasicService(jsonResourceName: "variant-titles-get"))
        )
        let response = try await controller.fetchForYou(project: taiwan)

        let group = try XCTUnwrap(response.interestPageRelatedArticles.first)
        XCTAssertEqual(group.pageInterest.title, "软件", "The canonical title stays, to open the article")
        XCTAssertEqual(group.pageInterest.displayTitle, "軟體")
    }

    /// The variant titles make the feed nicer, but the feed must not depend on them.
    func testFetchForYouShowsTheFeedWhenTheVariantTitlesFail() async throws {
        let taiwan = WMFProject.wikipedia(WMFLanguage(languageCode: "zh", languageVariantCode: "zh-Hant-TW"))
        try await seedPageInterests(["软件"], project: taiwan)
        let controller = makeForYouController(
            topics: [],
            relatedPagesDataController: WMFRelatedPagesDataController(basicService: WMFMockBasicService(jsonResourceName: "related-pages-display-title-get"))
        )
        let response = try await controller.fetchForYou(project: taiwan)

        let group = try XCTUnwrap(response.interestPageRelatedArticles.first)
        XCTAssertNil(group.pageInterest.displayTitle)
        XCTAssertFalse(group.articles.isEmpty)
    }

    func testTheVariantTitlesKeepTheDisplayTitlesFromTheSearch() {
        let taiwan = WMFProject.wikipedia(WMFLanguage(languageCode: "zh", languageVariantCode: "zh-Hant-TW"))
        let fromSearch = WMFForYouArticle(title: "软件", project: taiwan, displayTitle: "軟體 (search)")
        let seed = WMFForYouArticle(title: "计算机_硬件", project: taiwan)
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [WMFForYouInterestPageRelatedArticles(pageInterest: seed, articles: [fromSearch])],
            becauseYouReadArticles: nil,
            continueReadingArticles: WMFForYouContinueReading(continueReadingArticle: seed, fromReadingListArticles: [seed])
        )

        let updated = response.withVariantTitles(["软件": "軟體", "计算机 硬件": "計算機 硬體"])

        XCTAssertEqual(updated.interestPageRelatedArticles[0].articles[0].displayTitle, "軟體 (search)")
        XCTAssertEqual(updated.interestPageRelatedArticles[0].pageInterest.displayTitle, "計算機 硬體")
        XCTAssertEqual(updated.continueReadingArticles?.continueReadingArticle?.displayTitle, "計算機 硬體")
        XCTAssertEqual(updated.continueReadingArticles?.fromReadingListArticles.first?.displayTitle, "計算機 硬體")
        XCTAssertEqual(updated.continueReadingArticles?.continueReadingArticle?.title, "计算机_硬件")
    }

    func testFetchForYouReturnsEmptyPageInterestArticlesWhenNoPageInterestsSaved() async throws {
        let controller = makeForYouController(topics: [])
        let response = try await controller.fetchForYou(project: enProject)
        XCTAssertTrue(response.interestPageRelatedArticles.isEmpty)
    }

    func testFetchForYouReturnsOneGroupPerPageInterest() async throws {
        try await seedPageInterests(["Cat", "Dog", "Fish"], project: enProject)
        let controller = makeForYouController(topics: [])
        let response = try await controller.fetchForYou(project: enProject)
        XCTAssertEqual(response.interestPageRelatedArticles.count, 3)
        let returnedTitles = Set(response.interestPageRelatedArticles.map { $0.pageInterest.title })
        XCTAssertEqual(returnedTitles, ["Cat", "Dog", "Fish"])
    }

    /// The API sends the same related articles for 24 hours, thus the module must not become empty.
    func testAPageInterestGroupKeepsItsArticlesWhenTheUserSawThemAll() async throws {
        try await seedPageInterests(["Cat"], project: enProject)
        let controller = makeForYouController(topics: [])

        // Every article of the related pages fixture is now an article that the user saw.
        for title in ["Trap–neuter–return", "Purr", "Feral cat"] {
            controller.recordSeenArticle(title: title, project: enProject)
        }

        let response = try await controller.fetchForYou(project: enProject)

        XCTAssertEqual(response.interestPageRelatedArticles.count, 1)
        XCTAssertFalse(response.interestPageRelatedArticles[0].articles.isEmpty,
                       "A group with all its articles seen must still show articles")
    }

    /// The user can select an unbounded number of article interests, and each one costs a network
    /// request when the feed loads. The day's seed selection caps that at five.
    func testFetchForYouCapsThePageInterestSeedsAtFive() async throws {
        let titles = ["Cat", "Dog", "Fish", "Bird", "Lizard", "Snake", "Frog"]
        try await seedPageInterests(titles, project: enProject)
        let controller = makeForYouController(topics: [])
        let response = try await controller.fetchForYou(project: enProject)
        XCTAssertEqual(response.interestPageRelatedArticles.count, 5)
        XCTAssertTrue(Set(response.interestPageRelatedArticles.map { $0.pageInterest.title }).isSubset(of: Set(titles)))
    }

    func testFetchForYouCapsTheTopicSeedsAtFive() async throws {
        let topics: [WMFArticleTopic] = [.architecture, .visualArts, .biology, .biography, .history, .mathematics, .music, .physics]
        let controller = makeForYouController(topics: topics)
        let response = try await controller.fetchForYou(project: enProject)
        XCTAssertEqual(response.interestTopicRandomArticles.count, 5)
        XCTAssertTrue(Set(response.interestTopicRandomArticles.map { $0.topic }).isSubset(of: Set(topics)))
    }

    /// The seed selection must not change during the day: the warm-up, the fetch, and a repeated
    /// fetch must all work with the same seeds, or the caches miss.
    func testTheDailySeedSelectionIsStableWithinOneDay() async throws {
        let titles = ["Cat", "Dog", "Fish", "Bird", "Lizard", "Snake", "Frog"]
        try await seedPageInterests(titles, project: enProject)
        let topics: [WMFArticleTopic] = [.architecture, .visualArts, .biology, .biography, .history, .mathematics, .music, .physics]
        let controller = makeForYouController(topics: topics)

        let first = try await controller.fetchForYou(project: enProject, policy: .hardRefresh)
        let second = try await controller.fetchForYou(project: enProject, policy: .hardRefresh)

        // Sets, not arrays: the groups arrive in completion order, which varies between fetches.
        XCTAssertEqual(Set(first.interestTopicRandomArticles.map { $0.topic }), Set(second.interestTopicRandomArticles.map { $0.topic }))
        XCTAssertEqual(Set(first.interestPageRelatedArticles.map { $0.pageInterest.title }), Set(second.interestPageRelatedArticles.map { $0.pageInterest.title }))
    }

    // MARK: - For You latency (T437479)

    /// A network fetch reports how long it took. Today's cache then answers the next load, which
    /// must report no latency: it never waited for the network.
    func testANetworkFetchReportsItsLatencyAndACachedOneDoesNot() async throws {
        let controller = makeForYouController(topics: [.biology])

        let fetched = try await controller.fetchForYou(project: enProject)
        let latency = try XCTUnwrap(fetched.networkLatency)
        XCTAssertGreaterThanOrEqual(latency, .zero)

        let cached = try await controller.fetchForYou(project: enProject)
        XCTAssertNil(cached.networkLatency)
    }

    /// Removing the stored For You feed makes the next load fetch again. The Community page
    /// stays on disk.
    func testRemovingTheStoredForYouFeedMakesTheNextLoadFetchAndKeepsTheCommunityPage() async throws {
        let controller = makeForYouController(topics: [.biology])
        _ = try await controller.fetchForYou(project: enProject)
        let (communityController, _) = makeController()
        _ = try await communityController.fetchCommunity(project: enProject)

        controller.removeStoredForYouFeed(project: enProject)

        let next = try await controller.fetchForYou(project: enProject)
        XCTAssertNotNil(next.networkLatency)
        let stored = try await communityController.lastStoredCommunity(project: enProject)
        XCTAssertNotNil(stored)
    }

    /// The view model cancels a load when the interests change, and removes the stored feed. The
    /// cancelled fetch can still finish: it must not store its feed, which has the old interests.
    func testACancelledFetchDoesNotStoreItsFeed() async throws {
        let controller = makeForYouController(topics: [.biology])

        let cancelled = Task { try await controller.fetchForYou(project: enProject) }
        cancelled.cancel()
        _ = try? await cancelled.value

        let next = try await controller.fetchForYou(project: enProject)
        XCTAssertNotNil(next.networkLatency, "The cancelled fetch stored its feed")
    }

    func testAForcedFetchReportsItsLatency() async throws {
        let controller = makeForYouController(topics: [.biology])
        _ = try await controller.fetchForYou(project: enProject)

        let refreshed = try await controller.fetchForYou(project: enProject, policy: .hardRefresh)
        XCTAssertNotNil(refreshed.networkLatency)
    }

    /// The latency is not part of the stored response, so a decoded response never carries one.
    func testTheLatencyIsNotEncoded() throws {
        var response = WMFForYouResponse(interestTopicRandomArticles: [], interestPageRelatedArticles: [], becauseYouReadArticles: nil, continueReadingArticles: nil)
        response.networkLatency = .milliseconds(1500)

        let data = try JSONEncoder().encode(response)
        let decoded = try JSONDecoder().decode(WMFForYouResponse.self, from: data)

        XCTAssertNil(decoded.networkLatency)
    }

    /// The warm-up must download only the seeds of the day. A warm-up of every interest would
    /// have the same unbounded cost that the seed cap removes from the fetch.
    func testTheWarmUpDownloadsOnlyTheDailySeeds() async throws {
        let titles = ["Cat", "Dog", "Fish", "Bird", "Lizard", "Snake", "Frog"]
        try await seedPageInterests(titles, project: enProject)
        let relatedService = CountingMockService(jsonResourceName: "related-pages-get")
        let controller = makeForYouController(topics: [], relatedPagesDataController: WMFRelatedPagesDataController(basicService: relatedService))

        await controller.warmForYouArticles(project: enProject)

        XCTAssertEqual(relatedService.decodableGETCallCount, 5)

        // The fetch reuses the warmed seeds, so no further download is necessary.
        _ = try await controller.fetchForYou(project: enProject, policy: .hardRefresh)
        XCTAssertEqual(relatedService.decodableGETCallCount, 5)
    }

    /// The Discover run and the For You feed share one topic download. A stopped caller leaves
    /// the line, and the download goes on for the other callers and for the warm cache. Before,
    /// the first caller owned the download, so its stop failed every other caller too.
    func testAStoppedCallerDoesNotStopTheTopicDownload() async throws {
        let service = WMFHangingBasicService()
        let controller = WMFHomeDataController(basicService: service, userDefaultsStore: WMFMockKeyValueStore())

        let stoppedCaller = Task { try await controller.fetchArticles(for: .books, project: enProject) }
        await service.waitForFirstRequest()
        stoppedCaller.cancel()

        do {
            _ = try await stoppedCaller.value
            XCTFail("the stopped caller must not get articles")
        } catch {
            XCTAssertTrue(error is CancellationError, "the stopped caller stops with CancellationError, got \(error)")
        }
        XCTAssertEqual(service.openRequestCount, 1, "the download goes on without its first caller")

        service.failPendingRequests()
    }

    func testFetchForYouCapsAtFourRelatedArticlesPerPageInterest() async throws {
        try await seedPageInterests(["Cat"], project: enProject)
        let controller = makeForYouController(topics: [])
        let response = try await controller.fetchForYou(project: enProject)
        XCTAssertEqual(response.interestPageRelatedArticles.count, 1)
        XCTAssertLessThanOrEqual(response.interestPageRelatedArticles[0].articles.count, 4)
    }

    func testFetchForYouPageInterestArticlesAreIsolatedByProject() async throws {
        let esProject = WMFProject.wikipedia(WMFLanguage(languageCode: "es", languageVariantCode: nil))
        try await seedPageInterests(["Cat"], project: enProject)
        let controller = makeForYouController(topics: [])
        let response = try await controller.fetchForYou(project: esProject)
        XCTAssertTrue(response.interestPageRelatedArticles.isEmpty)
    }

    // MARK: - fetchForYou randomArticle

    private func makeRandomArticleController(service: WMFService, newForYouModulesAreEnabled: Bool = true) -> WMFHomeDataController {
        WMFHomeDataController(
            feedDataController: WMFMockFeedDataController(response: stubResponse),
            basicService: service,
            userDefaultsStore: WMFMockKeyValueStore(),
            savedArticlesDataController: WMFSavedArticlesDataController(),
            newForYouModulesAreEnabled: { newForYouModulesAreEnabled }
        )
    }

    /// Without the developer setting there is no Random article module, so the feed asks for no
    /// random article, even with the module on in settings.
    func testNoRandomArticleIsFetchedWithoutTheDeveloperSetting() async throws {
        let service = CountingMockService(jsonResourceName: "random-article-summary-get")
        let controller = makeRandomArticleController(service: service, newForYouModulesAreEnabled: false)

        let response = try await controller.fetchForYou(project: enProject, policy: .hardRefresh)

        XCTAssertTrue(controller.forYouRandomIsOn())
        XCTAssertNil(response.randomArticle)
        XCTAssertEqual(service.decodableGETCallCount, 0)
    }

    func testFetchForYouIncludesTheRandomArticle() async throws {
        let controller = makeRandomArticleController(service: WMFMockBasicService(jsonResourceName: "random-article-summary-get"))
        let response = try await controller.fetchForYou(project: enProject)

        let random = try XCTUnwrap(response.randomArticle)
        XCTAssertEqual(random.title, "17th Battalion (Australia)")
        XCTAssertEqual(random.project, enProject)
        XCTAssertEqual(random.description, "Australian Army infantry battalion")
        XCTAssertNotNil(random.thumbnailURL)
    }

    func testAHardRefreshFetchesANewRandomArticle() async throws {
        let service = CountingMockService(jsonResourceName: "random-article-summary-get")
        let controller = makeRandomArticleController(service: service)

        _ = try await controller.fetchForYou(project: enProject)
        _ = try await controller.fetchForYou(project: enProject, policy: .hardRefresh)

        XCTAssertEqual(service.decodableGETCallCount, 2)
    }

    /// An interest change rebuilds the feed with `.rebuild`, which is not a hard refresh: the
    /// reader keeps the article they saw. The same separate cache keeps the article when reading
    /// an article throws the For You response away.
    func testARebuildThatKeepsTheRandomArticleDoesNotFetchANewOne() async throws {
        let service = CountingMockService(jsonResourceName: "random-article-summary-get")
        let controller = makeRandomArticleController(service: service)

        _ = try await controller.fetchForYou(project: enProject)
        let response = try await controller.fetchForYou(project: enProject, policy: .rebuild)

        XCTAssertNotNil(response.randomArticle)
        XCTAssertEqual(service.decodableGETCallCount, 1)
    }

    /// A hard refresh whose random fetch fails keeps today's article, so the module stays on screen.
    func testAFailedHardRefreshKeepsTodaysRandomArticle() async throws {
        let service = CountingMockService(jsonResourceName: "random-article-summary-get")
        let controller = makeRandomArticleController(service: service)

        let first = try await controller.fetchForYou(project: enProject)
        service.failsDecodableGET = true
        let refreshed = try await controller.fetchForYou(project: enProject, policy: .hardRefresh)

        let todaysArticle = try XCTUnwrap(first.randomArticle)
        XCTAssertEqual(refreshed.randomArticle?.title, todaysArticle.title)
    }

    /// The reader hid the module for today, so a new article would not show: a hard refresh keeps
    /// today's article and asks for no new one.
    func testAHardRefreshFetchesNoNewRandomArticleWhileTheModuleIsHiddenToday() async throws {
        let service = CountingMockService(jsonResourceName: "random-article-summary-get")
        let controller = makeRandomArticleController(service: service)

        _ = try await controller.fetchForYou(project: enProject)
        controller.hideForYouRandomForToday()
        let refreshed = try await controller.fetchForYou(project: enProject, policy: .hardRefresh)

        XCTAssertNotNil(refreshed.randomArticle)
        XCTAssertEqual(service.decodableGETCallCount, 1)
    }

    /// The module is off in settings, so the feed asks for no random article.
    func testNoRandomArticleIsFetchedWhileTheModuleIsOff() async throws {
        let service = CountingMockService(jsonResourceName: "random-article-summary-get")
        let controller = makeRandomArticleController(service: service)
        controller.setForYouRandomIsOn(false)

        let response = try await controller.fetchForYou(project: enProject, policy: .hardRefresh)

        XCTAssertNil(response.randomArticle)
        XCTAssertEqual(service.decodableGETCallCount, 0)
    }

    /// The cached response does not store the random article: a response read from the cache gets
    /// the article from the random article's own cache, with no new request.
    func testACachedResponseGetsTheRandomArticleFromItsOwnCache() async throws {
        let service = CountingMockService(jsonResourceName: "random-article-summary-get")
        let controller = makeRandomArticleController(service: service)

        let first = try await controller.fetchForYou(project: enProject)
        let cached = try await controller.fetchForYou(project: enProject)

        XCTAssertEqual(cached.randomArticle?.title, try XCTUnwrap(first.randomArticle).title)
        XCTAssertEqual(service.decodableGETCallCount, 1)
    }

    /// Today's feed is cached but has no random article yet, here because the module was off when
    /// the feed loaded. The cached feed comes back at once with no article, the fetch runs on, and
    /// a notification tells the feed when the article is cached.
    func testACachedFeedDoesNotWaitForAMissingRandomArticle() async throws {
        let service = CountingMockService(jsonResourceName: "random-article-summary-get")
        let controller = makeRandomArticleController(service: service)
        controller.setForYouRandomIsOn(false)
        _ = try await controller.fetchForYou(project: enProject)
        controller.setForYouRandomIsOn(true)

        let didLoad = expectation(forNotification: WMFNSNotification.forYouRandomArticleDidLoad, object: nil)
        let cached = try await controller.fetchForYou(project: enProject)
        XCTAssertNil(cached.randomArticle)

        await fulfillment(of: [didLoad], timeout: 5)
        let next = try await controller.fetchForYou(project: enProject)
        XCTAssertNotNil(next.randomArticle)
        XCTAssertEqual(service.decodableGETCallCount, 1)
    }

    /// When the random fetch of a cached feed fails, there is no article to show, so no
    /// notification goes out and the next load tries again.
    func testAFailedRandomFetchOfACachedFeedPostsNoNotification() async throws {
        let service = CountingMockService(jsonResourceName: "random-article-summary-get")
        let controller = makeRandomArticleController(service: service)
        controller.setForYouRandomIsOn(false)
        _ = try await controller.fetchForYou(project: enProject)
        controller.setForYouRandomIsOn(true)
        service.failsDecodableGET = true

        let didLoad = expectation(forNotification: WMFNSNotification.forYouRandomArticleDidLoad, object: nil)
        didLoad.isInverted = true
        let cached = try await controller.fetchForYou(project: enProject)
        XCTAssertNil(cached.randomArticle)

        await fulfillment(of: [didLoad], timeout: 1)
    }

    /// A failed random fetch must not fail the rest of the feed.
    func testFetchForYouSucceedsWithoutARandomArticleWhenItsFetchFails() async throws {
        let controller = makeForYouController(topics: [.biology])
        let response = try await controller.fetchForYou(project: enProject)

        XCTAssertNil(response.randomArticle)
        XCTAssertFalse(response.interestTopicRandomArticles.isEmpty)
    }

    // MARK: - fetchForYou becauseYouReadArticles

    private func seedPageViews(_ titles: [String], project: WMFProject, seconds: Double = 90) async throws {
        let pageViewsController = try WMFPageViewsDataController()
        for title in titles {
            if let objectID = try await pageViewsController.addPageView(title: title, namespaceID: 0, project: project, previousPageViewObjectID: nil) {
                try await pageViewsController.addPageViewSeconds(pageViewManagedObjectID: objectID, numberOfSeconds: seconds)
            }
        }
    }

    func testFetchForYouBecauseYouReadArticlesIsNilWhenNoPageViewsExist() async throws {
        let controller = makeForYouController(topics: [])
        let response = try await controller.fetchForYou(project: enProject)
        XCTAssertNil(response.becauseYouReadArticles)
    }

    func testFetchForYouBecauseYouReadArticlesIsNilWhenPageViewsUnderTenSeconds() async throws {
        let pageViewsController = try WMFPageViewsDataController()
        if let objectID = try await pageViewsController.addPageView(title: "Cat", namespaceID: 0, project: enProject, previousPageViewObjectID: nil) {
            try await pageViewsController.addPageViewSeconds(pageViewManagedObjectID: objectID, numberOfSeconds: 5)
        }
        let controller = makeForYouController(topics: [])
        let response = try await controller.fetchForYou(project: enProject)
        XCTAssertNil(response.becauseYouReadArticles)
    }

    func testFetchForYouBecauseYouReadArticlesPopulatedWhenPageViewExists() async throws {
        try await seedPageViews(["Cat"], project: enProject)
        let controller = makeForYouController(topics: [])
        let response = try await controller.fetchForYou(project: enProject)
        XCTAssertNotNil(response.becauseYouReadArticles)
        XCTAssertEqual(response.becauseYouReadArticles?.recentlyRead.title, "Cat")
    }

    func testFetchForYouBecauseYouReadArticlesCapsAtFourRelatedArticles() async throws {
        try await seedPageViews(["Cat"], project: enProject)
        let controller = makeForYouController(topics: [])
        let response = try await controller.fetchForYou(project: enProject)
        XCTAssertLessThanOrEqual(response.becauseYouReadArticles?.articles.count ?? 0, 4)
    }

    func testFetchForYouBecauseYouReadArticlesIsNilForNonMatchingProject() async throws {
        let esProject = WMFProject.wikipedia(WMFLanguage(languageCode: "es", languageVariantCode: nil))
        try await seedPageViews(["Cat"], project: enProject)
        let controller = makeForYouController(topics: [])
        let response = try await controller.fetchForYou(project: esProject)
        XCTAssertNil(response.becauseYouReadArticles)
    }

    func testFetchForYouThrowsWhenCoreDataUnavailable() async throws {
        WMFDataEnvironment.current.coreDataStore = nil
        let controller = makeForYouController(topics: [])
        do {
            _ = try await controller.fetchForYou(project: enProject)
            XCTFail("Expected coreDataStoreUnavailable error")
        } catch WMFDataControllerError.coreDataStoreUnavailable {
            // expected
        }
    }

    // MARK: - fetchForYou continueReading

    private func seedSavedArticles(_ titles: [String], project: WMFProject, savedDate: Date = Date()) async throws {
        guard let store = WMFDataEnvironment.current.coreDataStore else { return }
        let context = try store.newBackgroundContext
        try await context.perform {
            for title in titles {
                let page = try store.create(entityType: CDPage.self, in: context)
                page.title = title
                page.namespaceID = 0
                page.projectID = project.id
                page.timestamp = savedDate

                let savedInfo = try store.create(entityType: CDPageSavedInfo.self, in: context)
                savedInfo.savedDate = savedDate
                savedInfo.page = page
            }
            try store.saveIfNeeded(moc: context)
        }
    }

    func testFetchForYouContinueReadingIsNilWhenNoPageViewsExist() async throws {
        let controller = makeForYouController(topics: [])
        let response = try await controller.fetchForYou(project: enProject)
        XCTAssertNil(response.continueReadingArticles?.continueReadingArticle)
    }

    func testFetchForYouContinueReadingIsNilWhenPageViewsUnderSixtySeconds() async throws {
        let pageViewsController = try WMFPageViewsDataController()
        if let objectID = try await pageViewsController.addPageView(title: "Cat", namespaceID: 0, project: enProject, previousPageViewObjectID: nil) {
            try await pageViewsController.addPageViewSeconds(pageViewManagedObjectID: objectID, numberOfSeconds: 30)
        }
        let controller = makeForYouController(topics: [])
        let response = try await controller.fetchForYou(project: enProject)
        XCTAssertNil(response.continueReadingArticles?.continueReadingArticle)
    }

    func testFetchForYouContinueReadingIsPopulatedWhenPageViewQualifies() async throws {
        try await seedPageViews(["Cat"], project: enProject, seconds: 90)
        let controller = makeForYouController(topics: [])
        let response = try await controller.fetchForYou(project: enProject)
        XCTAssertNotNil(response.continueReadingArticles)
        XCTAssertEqual(response.continueReadingArticles?.continueReadingArticle?.title, "Cat")
    }

    func testFetchForYouContinueReadingCapsAtThreeSavedArticles() async throws {
        try await seedPageViews(["Cat"], project: enProject, seconds: 90)
        try await seedSavedArticles(["Article1", "Article2", "Article3", "Article4"], project: enProject)
        let controller = makeForYouController(topics: [])
        let response = try await controller.fetchForYou(project: enProject)
        XCTAssertEqual(response.continueReadingArticles?.fromReadingListArticles.count, 3)
    }

    func testFetchForYouReturnsOneGroupPerTopicWhenFewerThanFive() async throws {
        let topics: [WMFArticleTopic] = [.history, .biology, .music]
        let controller = makeForYouController(topics: topics)
        let response = try await controller.fetchForYou(project: enProject)
        XCTAssertEqual(response.interestTopicRandomArticles.count, 3)
        let returnedTopics = Set(response.interestTopicRandomArticles.map { $0.topic })
        XCTAssertEqual(returnedTopics, Set(topics))
    }

    /// Every topic of the user gets a group, up to the daily seed cap.
    func testFetchForYouReturnsOneGroupPerTopicUnderTheSeedCap() async throws {
        let topics: [WMFArticleTopic] = [.history, .biology, .music, .films]
        let controller = makeForYouController(topics: topics)
        let response = try await controller.fetchForYou(project: enProject)
        XCTAssertEqual(response.interestTopicRandomArticles.count, topics.count)
        XCTAssertEqual(Set(response.interestTopicRandomArticles.map { $0.topic }), Set(topics))
    }

    func testFetchForYouCapsAtFourArticlesPerTopic() async throws {
        let controller = makeForYouController(topics: [.history])
        let response = try await controller.fetchForYou(project: enProject)
        XCTAssertEqual(response.interestTopicRandomArticles.count, 1)
        XCTAssertLessThanOrEqual(response.interestTopicRandomArticles[0].articles.count, 4)
    }

    func testFetchForYouFailsForNonWikipediaProject() async throws {
        let controller = makeForYouController(topics: [.history])
        do {
            _ = try await controller.fetchForYou(project: .commons)
            XCTFail("Expected unsupportedProject error")
        } catch WMFDataControllerError.unsupportedProject {
            // expected
        }
    }

    // MARK: - fetchCommunity

    private var dec11Day: WMFFeedDay { WMFFeedDay(year: 2025, month: 12, day: 11) }
    private var dec10Day: WMFFeedDay { WMFFeedDay(year: 2025, month: 12, day: 10) }

    func testFetchCommunitySucceeds() async throws {
        let (controller, _) = makeController()
        let response = try await controller.fetchCommunity(project: enProject, day: dec11Day)
        XCTAssertEqual(response.day, dec11Day)
    }

    func testFetchCommunityRequestsTheGivenDay() async throws {
        let (controller, spy) = makeController()
        _ = try await controller.fetchCommunity(project: enProject, day: dec11Day)
        let calls = await spy.calls
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(WMFFeedDay(date: calls[0].date), dec11Day)
    }

    func testFetchCommunityFailsForNonWikipediaProject() async throws {
        let controller = WMFHomeDataController(feedDataController: WMFFeedDataController())
        do {
            _ = try await controller.fetchCommunity(project: .commons, day: dec11Day)
            XCTFail("Expected unsupportedProject error")
        } catch WMFDataControllerError.unsupportedProject {
            // expected
        }
    }

    /// The controller keeps no position in the feed. A caller that fetches other days, such as
    /// the onboarding prefetch of today, does not change which day another caller gets.
    func testFetchingOtherDaysDoesNotChangeTheDayAskedFor() async throws {
        let (controller, spy) = makeController()
        _ = try await controller.fetchCommunity(project: enProject, day: dec11Day)
        _ = try await controller.fetchCommunity(project: enProject)
        let response = try await controller.fetchCommunity(project: enProject, day: dec10Day)
        XCTAssertEqual(response.day, dec10Day)
        let calls = await spy.calls
        XCTAssertEqual(WMFFeedDay(date: try XCTUnwrap(calls.last).date), dec10Day)
    }

    /// The onboarding prefetch and the Home feed can ask for today at the same time. They share
    /// one request.
    func testTwoCallersOfOneDayShareOneRequest() async throws {
        let spy = WMFMockGatedFeedDataController(response: stubResponse) { _, _ in true }
        let controller = WMFHomeDataController(feedDataController: spy)
        let project = enProject
        let day = dec11Day

        let first = Task { try await controller.fetchCommunity(project: project, day: day) }
        let isHeld = await spy.waitUntilHeld()
        XCTAssertTrue(isHeld)
        let second = Task { try await controller.fetchCommunity(project: project, day: day) }
        // Give the second call time to reach the controller and join the first request.
        try await Task.sleep(nanoseconds: 50_000_000)

        await spy.releaseHeld()
        let firstResponse = try await first.value
        let secondResponse = try await second.value

        XCTAssertEqual(firstResponse.day, day)
        XCTAssertEqual(secondResponse.day, day)
        let calls = await spy.calls
        XCTAssertEqual(calls.count, 1)
    }

    // MARK: - fetchCommunity caching

    func testFetchCommunityFetchesADayOnce() async throws {
        let (controller, spy) = makeController()
        _ = try await controller.fetchCommunity(project: enProject, day: dec11Day)
        _ = try await controller.fetchCommunity(project: enProject, day: dec10Day)
        _ = try await controller.fetchCommunity(project: enProject, day: dec11Day)
        _ = try await controller.fetchCommunity(project: enProject, day: dec10Day)
        let calls = await spy.calls
        XCTAssertEqual(calls.count, 2)
    }

    func testFetchCommunityCacheDoesNotAnswerForAnotherDay() async throws {
        let (controller, spy) = makeController()
        _ = try await controller.fetchCommunity(project: enProject, day: dec11Day)
        let response = try await controller.fetchCommunity(project: enProject, day: dec10Day)
        let calls = await spy.calls
        XCTAssertEqual(calls.count, 2)
        XCTAssertEqual(response.day, dec10Day)
    }

    func testFetchCommunityForceFetchBypassesCache() async throws {
        let (controller, spy) = makeController()
        _ = try await controller.fetchCommunity(project: enProject, day: dec11Day)
        _ = try await controller.fetchCommunity(project: enProject, day: dec11Day, forceFetch: true)
        let calls = await spy.calls
        XCTAssertEqual(calls.count, 2)
    }

    func testFetchCommunityCacheIsIsolatedByProject() async throws {
        let esProject = WMFProject.wikipedia(WMFLanguage(languageCode: "es", languageVariantCode: nil))
        let (controller, spy) = makeController()
        _ = try await controller.fetchCommunity(project: enProject, day: dec11Day)
        _ = try await controller.fetchCommunity(project: esProject, day: dec11Day)
        let calls = await spy.calls
        XCTAssertEqual(calls.count, 2)
    }

    /// Today's page goes to disk. A new controller (a later launch) offers it before any request,
    /// and answers today with it.
    func testTodayIsStoredForALaterLaunch() async throws {
        let (controller, _) = makeController()
        _ = try await controller.fetchCommunity(project: enProject)

        let (laterController, laterSpy) = makeController()
        let stored = try await laterController.lastStoredCommunity(project: enProject)
        XCTAssertEqual(stored?.day, WMFFeedDay.today())
        _ = try await laterController.fetchCommunity(project: enProject)
        let calls = await laterSpy.calls
        XCTAssertEqual(calls.count, 0)
    }

    /// Only today goes to disk. An earlier day fetched with "See past" does not replace it.
    func testAnEarlierDayIsNotStored() async throws {
        let (controller, _) = makeController()
        _ = try await controller.fetchCommunity(project: enProject, day: dec11Day)
        let stored = try await controller.lastStoredCommunity(project: enProject)
        XCTAssertNil(stored)
    }

    func testStoredPageIsIsolatedByProject() async throws {
        let esProject = WMFProject.wikipedia(WMFLanguage(languageCode: "es", languageVariantCode: nil))
        let (controller, _) = makeController()
        _ = try await controller.fetchCommunity(project: enProject)
        let stored = try await controller.lastStoredCommunity(project: esProject)
        XCTAssertNil(stored)
    }

    /// The stored page of an earlier day was fetched on that day, when editors may not have
    /// filled it in yet. A later launch shows it first, but a fetch of that day asks the network.
    func testAStoredEarlierDayIsFetchedAgain() async throws {
        let yesterday = WMFFeedDay.today().adding(days: -1)
        let stored = WMFCommunityResponse(date: yesterday.date, feedResponse: stubResponse, onThisDay: nil)
        let entry = WMFHomeCommunityFirstPageCacheEntry(date: yesterday.date, response: stored)
        try WMFDataEnvironment.current.sharedCacheStore?.save(key: WMFHomeDataController.communityCacheKey(for: enProject), value: entry)

        let (controller, spy) = makeController()
        let lastStored = try await controller.lastStoredCommunity(project: enProject)
        XCTAssertEqual(lastStored?.day, yesterday)
        _ = try await controller.fetchCommunity(project: enProject, day: yesterday)
        let calls = await spy.calls
        XCTAssertEqual(calls.count, 1)
    }

    /// A copy fetched on its own day can be partial, so it answers only while that day is today.
    func testACopyFetchedOnItsOwnDayIsFinalOnlyAfterThatDay() {
        let nov26 = WMFFeedDay(year: 2026, month: 11, day: 26)
        let nov27 = WMFFeedDay(year: 2026, month: 11, day: 27)
        XCTAssertTrue(WMFHomeDataController.communityCopyIsUsable(fetchedOn: nov26, for: nov26, today: nov26), "Today's copy answers for today")
        XCTAssertFalse(WMFHomeDataController.communityCopyIsUsable(fetchedOn: nov26, for: nov26, today: nov27), "After midnight it can be partial")
        XCTAssertTrue(WMFHomeDataController.communityCopyIsUsable(fetchedOn: nov27, for: nov26, today: nov27), "Fetched after the day, it is final")
    }

    // MARK: - WMFFeedDay

    func testFeedDayAddsDaysAcrossAMonthAndAYear() {
        XCTAssertEqual(WMFFeedDay(year: 2026, month: 1, day: 1).adding(days: -1), WMFFeedDay(year: 2025, month: 12, day: 31))
        XCTAssertEqual(WMFFeedDay(year: 2024, month: 2, day: 28).adding(days: 1), WMFFeedDay(year: 2024, month: 2, day: 29))
    }

    func testFeedDayOfItsOwnDateIsTheSameDay() {
        let day = WMFFeedDay(year: 2026, month: 3, day: 29)
        XCTAssertEqual(WMFFeedDay(date: day.date), day)
    }

    func testFeedDaysCompareByDate() {
        XCTAssertLessThan(dec10Day, dec11Day)
        XCTAssertLessThan(WMFFeedDay(year: 2025, month: 12, day: 31), WMFFeedDay(year: 2026, month: 1, day: 1))
    }

    func testFeedDayDescriptionIsTheISODate() {
        XCTAssertEqual(WMFFeedDay(year: 2026, month: 3, day: 9).description, "2026-03-09")
    }

    // MARK: - fetchForYou caching

    func testFetchForYouReturnsCachedResponseOnSameDay() async throws {
        // First call with a working service populates the cache.
        let controller = makeForYouController(topics: [.history])
        _ = try await controller.fetchForYou(project: enProject)

        // Second call with no basic service — succeeds only if served from cache.
        let noServiceController = WMFHomeDataController(
            feedDataController: WMFMockFeedDataController(response: stubResponse),
            basicService: nil,
            userDefaultsStore: WMFMockKeyValueStore(),
            relatedPagesDataController: WMFRelatedPagesDataController(basicService: nil),
            savedArticlesDataController: WMFSavedArticlesDataController()
        )
        noServiceController.setInterestTopics([.history])
        let response = try await noServiceController.fetchForYou(project: enProject)
        XCTAssertFalse(response.interestTopicRandomArticles.isEmpty)
    }

    func testFetchForYouForceFetchBypassesCache() async throws {
        // Populate the cache.
        let controller = makeForYouController(topics: [.history])
        _ = try await controller.fetchForYou(project: enProject)

        // forceFetch with no service — should throw because it bypasses cache and hits the network.
        let noServiceController = WMFHomeDataController(
            feedDataController: WMFMockFeedDataController(response: stubResponse),
            basicService: nil,
            userDefaultsStore: WMFMockKeyValueStore(),
            relatedPagesDataController: WMFRelatedPagesDataController(basicService: nil),
            savedArticlesDataController: WMFSavedArticlesDataController()
        )
        noServiceController.setInterestTopics([.history])
        do {
            _ = try await noServiceController.fetchForYou(project: enProject, policy: .hardRefresh)
            XCTFail("Expected basicServiceUnavailable error")
        } catch WMFDataControllerError.basicServiceUnavailable {
            // expected — cache was bypassed and network call failed
        }
    }

    func testFetchForYouCacheIsIsolatedByProject() async throws {
        let esProject = WMFProject.wikipedia(WMFLanguage(languageCode: "es", languageVariantCode: nil))
        let controller = makeForYouController(topics: [.history])
        _ = try await controller.fetchForYou(project: enProject)

        // es project has no cached data — a nil-service controller should fail.
        let noServiceController = WMFHomeDataController(
            feedDataController: WMFMockFeedDataController(response: stubResponse),
            basicService: nil,
            userDefaultsStore: WMFMockKeyValueStore(),
            relatedPagesDataController: WMFRelatedPagesDataController(basicService: nil),
            savedArticlesDataController: WMFSavedArticlesDataController()
        )
        noServiceController.setInterestTopics([.history])
        do {
            _ = try await noServiceController.fetchForYou(project: esProject)
            XCTFail("Expected basicServiceUnavailable error")
        } catch WMFDataControllerError.basicServiceUnavailable {
            // expected
        }
    }

    // MARK: - One-time onboarding state

    func testHasSeenOneTimeOnboardingDefaultsToFalse() {
        let controller = WMFHomeDataController(
            feedDataController: WMFMockFeedDataController(response: stubResponse),
            userDefaultsStore: WMFMockKeyValueStore()
        )
        XCTAssertFalse(controller.hasSeenOneTimeOnboarding())
    }

    func testSetHasSeenOneTimeOnboardingPersists() {
        let store = WMFMockKeyValueStore()
        let controller = WMFHomeDataController(
            feedDataController: WMFMockFeedDataController(response: stubResponse),
            userDefaultsStore: store
        )
        controller.setHasSeenOneTimeOnboarding(true)
        XCTAssertTrue(controller.hasSeenOneTimeOnboarding())
    }

    func testSetHasSeenOneTimeOnboardingCanBeReset() {
        let store = WMFMockKeyValueStore()
        let controller = WMFHomeDataController(
            feedDataController: WMFMockFeedDataController(response: stubResponse),
            userDefaultsStore: store
        )
        controller.setHasSeenOneTimeOnboarding(true)
        controller.setHasSeenOneTimeOnboarding(false)
        XCTAssertFalse(controller.hasSeenOneTimeOnboarding())
    }

    func testHasSeenOneTimeOnboardingIsIsolatedByStore() {
        let storeA = WMFMockKeyValueStore()
        let storeB = WMFMockKeyValueStore()
        let controllerA = WMFHomeDataController(
            feedDataController: WMFMockFeedDataController(response: stubResponse),
            userDefaultsStore: storeA
        )
        let controllerB = WMFHomeDataController(
            feedDataController: WMFMockFeedDataController(response: stubResponse),
            userDefaultsStore: storeB
        )
        controllerA.setHasSeenOneTimeOnboarding(true)
        XCTAssertFalse(controllerB.hasSeenOneTimeOnboarding())
    }

    // MARK: - New install onboarding start event

    func testDidSendNewInstallOnboardingStartEventDefaultsToFalse() {
        let controller = WMFHomeDataController(
            feedDataController: WMFMockFeedDataController(response: stubResponse),
            userDefaultsStore: WMFMockKeyValueStore()
        )
        XCTAssertFalse(controller.didSendNewInstallOnboardingStartEvent())
    }

    func testSetDidSendNewInstallOnboardingStartEventPersists() {
        let store = WMFMockKeyValueStore()
        let controller = WMFHomeDataController(
            feedDataController: WMFMockFeedDataController(response: stubResponse),
            userDefaultsStore: store
        )
        controller.setDidSendNewInstallOnboardingStartEvent(true)
        XCTAssertTrue(controller.didSendNewInstallOnboardingStartEvent())
    }

    func testDidSendNewInstallOnboardingStartEventIsIsolatedByStore() {
        let storeA = WMFMockKeyValueStore()
        let storeB = WMFMockKeyValueStore()
        let controllerA = WMFHomeDataController(
            feedDataController: WMFMockFeedDataController(response: stubResponse),
            userDefaultsStore: storeA
        )
        let controllerB = WMFHomeDataController(
            feedDataController: WMFMockFeedDataController(response: stubResponse),
            userDefaultsStore: storeB
        )
        controllerA.setDidSendNewInstallOnboardingStartEvent(true)
        XCTAssertFalse(controllerB.didSendNewInstallOnboardingStartEvent())
    }

    // MARK: - Helpers

    private func makeRandomArticle(title: String, index: Int, hasThumbnail: Bool) -> WMFRandomArticle {
        WMFRandomArticle(
            pageid: index,
            title: title,
            index: index,
            thumbnail: hasThumbnail ? WMFRandomArticleThumbnail(source: "https://en.wikipedia.org/\(title).jpg", width: nil, height: nil) : nil
        )
    }

    private func makeRelatedPage(title: String, hasThumbnail: Bool) -> WMFRelatedPagesDataController.WMFRelatedPage {
        WMFRelatedPagesDataController.WMFRelatedPage(
            pageid: title.hashValue,
            title: title,
            displayTitle: nil,
            description: nil,
            thumbnailURL: hasThumbnail ? URL(string: "https://example.com/\(title).jpg") : nil,
            extract: nil
        )
    }
}

private extension Array {
}

/// Counts the requests that reach the service. The responses come from the standard mock.
private final class CountingMockService: WMFService, @unchecked Sendable {
    private let wrapped: WMFMockBasicService
    private let lock = NSLock()
    private var _decodableGETCallCount = 0
    private var _failsDecodableGET = false

    init(jsonResourceName: String) {
        wrapped = WMFMockBasicService(jsonResourceName: jsonResourceName)
    }

    var decodableGETCallCount: Int {
        lock.withLock { _decodableGETCallCount }
    }

    /// When true, every decodable GET fails, as it does without a network connection.
    var failsDecodableGET: Bool {
        get { lock.withLock { _failsDecodableGET } }
        set { lock.withLock { _failsDecodableGET = newValue } }
    }

    func perform<R: WMFServiceRequest>(request: R, completion: @escaping (Result<Data, any Error>) -> Void) {
        wrapped.perform(request: request, completion: completion)
    }

    func perform<R: WMFServiceRequest>(request: R, completion: @escaping (Result<[String: Any]?, Error>) -> Void) {
        wrapped.perform(request: request, completion: completion)
    }

    func performDecodableGET<R: WMFServiceRequest, T: Decodable>(request: R, completion: @escaping (Result<T, Error>) -> Void) {
        lock.withLock { _decodableGETCallCount += 1 }
        guard !failsDecodableGET else {
            completion(.failure(WMFServiceError.missingData))
            return
        }
        wrapped.performDecodableGET(request: request, completion: completion)
    }

    func performDecodablePOST<R: WMFServiceRequest, T: Decodable>(request: R, completion: @escaping (Result<T, Error>) -> Void) {
        wrapped.performDecodablePOST(request: request, completion: completion)
    }

    func clearCachedData() {}
}
