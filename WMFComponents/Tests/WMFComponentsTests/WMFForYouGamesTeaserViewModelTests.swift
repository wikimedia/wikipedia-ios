import XCTest
@testable import WMFComponents
@testable import WMFData
import WMFNativeLocalizations

@MainActor
final class WMFForYouGamesTeaserViewModelTests: XCTestCase {

    private let project = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))

    private func makeTeaser(state: WMFDailyGameContentPreview.GameState, date: String = "2026-12-04") -> WMFForYouGamesTeaser {
        WMFForYouGamesTeaser(
            project: project,
            dailyGameDate: date,
            optionA: WMFWhichCameFirstEvent(title: "Event A", date: Date(timeIntervalSince1970: 0)),
            optionB: WMFWhichCameFirstEvent(title: "Event B", date: Date(timeIntervalSince1970: 1_000_000)),
            state: state
        )
    }

    private actor StateSource {
        var state: WMFDailyGameContentPreview.GameState?
        private(set) var fetchCount = 0

        init(state: WMFDailyGameContentPreview.GameState?) {
            self.state = state
        }

        func set(_ state: WMFDailyGameContentPreview.GameState?) {
            self.state = state
        }

        func fetch() -> WMFDailyGameContentPreview.GameState? {
            fetchCount += 1
            return state
        }
    }

    private func makeViewModel(state: WMFDailyGameContentPreview.GameState, source: StateSource? = nil) -> WMFForYouGamesTeaserViewModel {
        let source = source ?? StateSource(state: state)
        return WMFForYouGamesTeaserViewModel(teaser: makeTeaser(state: state), fetchState: { _, _ in await source.fetch() })
    }

    func testTheButtonFollowsTheSession() {
        XCTAssertEqual(makeViewModel(state: .notStarted).buttonTitle, CommonStrings.playTodaysGameTitle)
        XCTAssertEqual(makeViewModel(state: .inProgress(questionsAnswered: 2, score: 1)).buttonTitle, CommonStrings.continueGameTitle)
        XCTAssertEqual(makeViewModel(state: .completed(score: 4, totalQuestions: 5)).buttonTitle, "Review results")
    }

    func testOnlyACompletedGameCanBeShared() {
        XCTAssertFalse(makeViewModel(state: .notStarted).canShare)
        XCTAssertFalse(makeViewModel(state: .inProgress(questionsAnswered: 0, score: 0)).canShare)
        XCTAssertTrue(makeViewModel(state: .completed(score: 4, totalQuestions: 5)).canShare)
    }

    func testTheLoggingElementFollowsTheSession() {
        XCTAssertEqual(makeViewModel(state: .notStarted).playLoggingElementID, "game_enter")
        XCTAssertEqual(makeViewModel(state: .inProgress(questionsAnswered: 1, score: 1)).playLoggingElementID, "game_continue")
        XCTAssertEqual(makeViewModel(state: .completed(score: 5, totalQuestions: 5)).playLoggingElementID, "review_results")
    }

    /// One key per day and wiki, so hiding today's card does not hide tomorrow's.
    func testTheCardKeyChangesWithTheDay() {
        let today = WMFForYouGamesTeaserViewModel(teaser: makeTeaser(state: .notStarted, date: "2026-12-04"), fetchState: { _, _ in nil })
        let tomorrow = WMFForYouGamesTeaserViewModel(teaser: makeTeaser(state: .notStarted, date: "2026-12-05"), fetchState: { _, _ in nil })

        XCTAssertEqual(today.cardUniqueKey, "games_wcf_2026-12-04_\(project.id)")
        XCTAssertNotEqual(today.cardUniqueKey, tomorrow.cardUniqueKey)
    }

    func testAnAnswerInTheGameUpdatesTheButton() async {
        let source = StateSource(state: .inProgress(questionsAnswered: 1, score: 1))
        let viewModel = makeViewModel(state: .notStarted, source: source)

        let updated = expectation(description: "state updated")
        let cancellable = viewModel.$state.dropFirst().sink { _ in updated.fulfill() }

        NotificationCenter.default.post(
            name: WMFNSNotification.whichCameFirstSessionDidUpdate,
            object: nil,
            userInfo: ["projectID": project.id, "dailyGameDate": "2026-12-04"]
        )

        await fulfillment(of: [updated], timeout: 2)
        XCTAssertEqual(viewModel.state, .inProgress(questionsAnswered: 1, score: 1))
        XCTAssertEqual(viewModel.buttonTitle, CommonStrings.continueGameTitle)
        cancellable.cancel()
    }

    func testAnAnswerForAnotherDayIsIgnored() async {
        let source = StateSource(state: .completed(score: 5, totalQuestions: 5))
        let viewModel = makeViewModel(state: .notStarted, source: source)

        viewModel.sessionDidUpdate(projectID: project.id, dailyGameDate: "2026-12-03")
        viewModel.sessionDidUpdate(projectID: "other", dailyGameDate: "2026-12-04")
        try? await Task.sleep(for: .milliseconds(100))

        let fetchCount = await source.fetchCount
        XCTAssertEqual(fetchCount, 0)
        XCTAssertEqual(viewModel.state, .notStarted)
    }

    func testAFailedReadKeepsTheState() async {
        let source = StateSource(state: nil)
        let viewModel = makeViewModel(state: .inProgress(questionsAnswered: 2, score: 2), source: source)

        viewModel.refreshState()
        try? await Task.sleep(for: .milliseconds(100))

        XCTAssertEqual(viewModel.state, .inProgress(questionsAnswered: 2, score: 2))
    }

    // MARK: - In the feed

    private func response(randomArticle: String? = "R1") -> WMFForYouResponse {
        let article: (String) -> WMFForYouArticle = { WMFForYouArticle(title: $0, project: self.project) }
        return WMFForYouResponse(
            interestTopicRandomArticles: [
                WMFForYouInterestTopicRandomArticles(topic: .architecture, articles: [article("A1")]),
                WMFForYouInterestTopicRandomArticles(topic: .biography, articles: [article("A2")]),
                WMFForYouInterestTopicRandomArticles(topic: .biology, articles: [article("A3")]),
                WMFForYouInterestTopicRandomArticles(topic: .history, articles: [article("A4")])
            ],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil,
            randomArticle: randomArticle.map(article)
        )
    }

    /// Games follows Random, before the trailing interest pages.
    func testTheGamesModuleFollowsRandom() {
        let feed = WMFForYouViewModel(response: response(), gamesTeaser: makeViewModel(state: .notStarted), summaryDataController: MockArticleSummaryDataController())

        XCTAssertEqual(feed.pages.map { $0.module }, [
            .basedOnInterests, .basedOnInterests, .basedOnInterests,
            .random,
            .games,
            .basedOnInterests
        ])
    }

    func testTheFeedHasNoGamesPageWithoutATeaser() {
        let feed = WMFForYouViewModel(response: response(), summaryDataController: MockArticleSummaryDataController())
        XCTAssertFalse(feed.pages.contains { $0.module == .games })
    }

    func testHidingTheCardOrTheModuleRemovesTheGamesPage() {
        let teaser = makeViewModel(state: .notStarted)
        let feed = WMFForYouViewModel(response: response(), gamesTeaser: teaser, summaryDataController: MockArticleSummaryDataController())
        XCTAssertTrue(feed.visibleArticlesByPage.contains { $0.page.module == .games })

        feed.hiddenCardKeys = [teaser.cardUniqueKey]
        XCTAssertFalse(feed.visibleArticlesByPage.contains { $0.page.module == .games })

        feed.hiddenCardKeys = []
        feed.moduleVisibility.games = false
        XCTAssertFalse(feed.visibleArticlesByPage.contains { $0.page.module == .games })
    }

    /// A feed with only the Games card is not empty.
    func testTheGamesCardAloneIsAFeed() {
        let empty = WMFForYouResponse(interestTopicRandomArticles: [], interestPageRelatedArticles: [], becauseYouReadArticles: nil, continueReadingArticles: nil)
        let feed = WMFForYouViewModel(response: empty, gamesTeaser: makeViewModel(state: .notStarted), summaryDataController: MockArticleSummaryDataController())

        XCTAssertFalse(feed.isFeedEmpty)
        XCTAssertEqual(feed.endOfFeedViewModel.variant, .endOfFeed)
    }

    /// The Games card arrives after the feed. The feed built with it puts the reader back on the
    /// page they were on.
    func testTheReaderStaysOnTheirPageWhenTheGamesCardArrives() throws {
        let before = WMFForYouViewModel(response: response(), summaryDataController: MockArticleSummaryDataController())
        let readerPage = try XCTUnwrap(before.pages.last)
        before.rememberViewedModule(readerPage.id)

        let after = WMFForYouViewModel(response: response(), gamesTeaser: makeViewModel(state: .notStarted), summaryDataController: MockArticleSummaryDataController())
        after.restorePosition(from: before)

        XCTAssertEqual(after.lastViewedModuleID, after.pages.last?.id)
    }
}
