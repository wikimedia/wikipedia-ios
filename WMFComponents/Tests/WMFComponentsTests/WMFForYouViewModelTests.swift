import XCTest
@testable import WMFComponents
@testable import WMFData

/// Covers how the feed is assembled from a response: the order the modules appear in, and which
/// module keeps an article when more than one offers it.
final class WMFForYouViewModelTests: XCTestCase {

    private let project = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))

    private func article(_ title: String) -> WMFForYouArticle {
        WMFForYouArticle(title: title, project: project)
    }

    private func articleInterestPage(_ interest: String, _ titles: [String]) -> WMFForYouInterestPageRelatedArticles {
        WMFForYouInterestPageRelatedArticles(pageInterest: article(interest), articles: titles.map(article))
    }

    private func interestPage(_ topic: WMFArticleTopic, _ titles: [String]) -> WMFForYouInterestTopicRandomArticles {
        WMFForYouInterestTopicRandomArticles(topic: topic, articles: titles.map(article))
    }

    @MainActor
    private func titles(of page: WMFForYouPageViewModel) -> [String] {
        page.articleViewModels.map { $0.title }
    }

    // MARK: - Module order

    @MainActor
    func testFirstThreeInterestPagesComeBeforeTheOtherModules() {
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [
                interestPage(.architecture, ["A1"]),
                interestPage(.biography, ["A2"]),
                interestPage(.biology, ["A3"]),
                interestPage(.history, ["A4"]),
                interestPage(.mathematics, ["A5"])
            ],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: WMFForYouBecauseYouReadArticles(recentlyRead: article("Read"), articles: [article("B1")]),
            continueReadingArticles: WMFForYouContinueReading(continueReadingArticle: article("C1"), fromReadingListArticles: [])
        )

        let viewModel = WMFForYouViewModel(response: response, summaryDataController: MockArticleSummaryDataController())

        XCTAssertEqual(viewModel.pages.map { $0.module }, [
            .basedOnInterests, .basedOnInterests, .basedOnInterests,
            .becauseYouRead,
            .continueReading,
            .basedOnInterests, .basedOnInterests
        ])
    }

    // MARK: - Random article module

    /// The random module follows Continue reading and comes before the trailing interest pages.
    @MainActor
    func testTheRandomModuleFollowsContinueReading() {
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [
                interestPage(.architecture, ["A1"]),
                interestPage(.biography, ["A2"]),
                interestPage(.biology, ["A3"]),
                interestPage(.history, ["A4"])
            ],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: WMFForYouBecauseYouReadArticles(recentlyRead: article("Read"), articles: [article("B1")]),
            continueReadingArticles: WMFForYouContinueReading(continueReadingArticle: article("C1"), fromReadingListArticles: []),
            randomArticle: article("R1")
        )

        let viewModel = WMFForYouViewModel(response: response, summaryDataController: MockArticleSummaryDataController())

        XCTAssertEqual(viewModel.pages.map { $0.module }, [
            .basedOnInterests, .basedOnInterests, .basedOnInterests,
            .becauseYouRead,
            .continueReading,
            .random,
            .basedOnInterests
        ])
        let randomPage = viewModel.pages.first { $0.module == .random }
        XCTAssertEqual(randomPage.map { titles(of: $0) }, ["R1"])
        XCTAssertEqual(randomPage?.articleViewModels.first?.headerLabel.format, WMFHomeLocalizedStrings.randomArticle)
    }

    /// A new reader has no interests and no history. The random article still gives them a feed.
    @MainActor
    func testTheRandomArticleAloneIsAFeed() {
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil,
            randomArticle: article("R1")
        )

        let viewModel = WMFForYouViewModel(response: response, summaryDataController: MockArticleSummaryDataController())

        XCTAssertEqual(viewModel.pages.map { $0.module }, [.random])
        XCTAssertFalse(viewModel.isFeedEmpty)
        XCTAssertEqual(viewModel.endOfFeedViewModel.variant, .endOfFeed)
    }

    /// The label is plain text, not a format: a "%" in a translation must stay as it is.
    func testAPlainTextHeaderLabelIsNotUsedAsAFormat() {
        let label = WMFForYouHeaderLabel(text: "100% random")
        XCTAssertNil(label.highlight)
        XCTAssertEqual(label.accessibilityText, "100% random")
    }

    @MainActor
    func testTheFeedKnowsWhetherItHasARandomArticle() {
        let withRandom = WMFForYouViewModel(
            response: WMFForYouResponse(interestTopicRandomArticles: [], interestPageRelatedArticles: [], becauseYouReadArticles: nil, continueReadingArticles: nil, randomArticle: article("R1")),
            summaryDataController: MockArticleSummaryDataController()
        )
        let withoutRandom = WMFForYouViewModel(
            response: WMFForYouResponse(interestTopicRandomArticles: [], interestPageRelatedArticles: [], becauseYouReadArticles: nil, continueReadingArticles: nil),
            summaryDataController: MockArticleSummaryDataController()
        )
        XCTAssertTrue(withRandom.hasRandomArticle)
        XCTAssertFalse(withoutRandom.hasRandomArticle)
    }

    @MainActor
    func testTheRandomArticleKeepsItsCardWhenAnotherModuleHasTheSameArticle() {
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [interestPage(.architecture, ["Same", "Other"])],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil,
            randomArticle: article("Same")
        )

        let viewModel = WMFForYouViewModel(response: response, summaryDataController: MockArticleSummaryDataController())

        XCTAssertEqual(viewModel.pages.map { $0.module }, [.basedOnInterests, .random])
        XCTAssertEqual(viewModel.pages.map { titles(of: $0) }, [["Other"], ["Same"]])
    }

    /// The feed is built again when the random article arrives late. The reader stays on the
    /// module and the card they were on, though the new feed has new page identifiers.
    @MainActor
    func testAFeedTakesThePositionOfTheFeedItReplaces() throws {
        func response(randomArticle: WMFForYouArticle?) -> WMFForYouResponse {
            WMFForYouResponse(
                interestTopicRandomArticles: [interestPage(.architecture, ["A1", "A2"]), interestPage(.biology, ["B1", "B2"])],
                interestPageRelatedArticles: [],
                becauseYouReadArticles: nil,
                continueReadingArticles: nil,
                randomArticle: randomArticle
            )
        }
        let previous = WMFForYouViewModel(response: response(randomArticle: nil), summaryDataController: MockArticleSummaryDataController())
        let previousPage = try XCTUnwrap(previous.pages.last)
        previous.rememberViewedModule(previousPage.id)
        previous.rememberViewedCard(previousPage.articleViewModels.last?.cardUniqueKey)

        let updated = WMFForYouViewModel(response: response(randomArticle: article("R1")), summaryDataController: MockArticleSummaryDataController())
        updated.restorePosition(from: previous)

        let restoredPage = try XCTUnwrap(updated.pages.first { $0.id == updated.lastViewedModuleID })
        XCTAssertEqual(titles(of: restoredPage), titles(of: previousPage))
        XCTAssertNotEqual(restoredPage.id, previousPage.id)
        XCTAssertEqual(updated.lastViewedCardKey, previous.lastViewedCardKey)
    }

    @MainActor
    func testHidingTheRandomModuleKeepsTheOthers() {
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [interestPage(.architecture, ["A1"])],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil,
            randomArticle: article("R1")
        )

        let viewModel = WMFForYouViewModel(
            response: response,
            moduleVisibility: WMFForYouModuleVisibility(basedOnInterests: true, becauseYouRead: true, continueReading: true, placesOfInterest: true, random: false),
            summaryDataController: MockArticleSummaryDataController()
        )

        XCTAssertEqual(viewModel.visibleArticlesByPage.map { $0.page.module }, [.basedOnInterests])
    }

    /// The pages at the start of the feed can come from an article interest, and not only a topic.
    @MainActor
    func testTheStartOfTheFeedMixesTopicInterestsAndArticleInterests() {
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [
                interestPage(.architecture, ["A1"]),
                interestPage(.biology, ["A2"])
            ],
            interestPageRelatedArticles: [
                articleInterestPage("Octopus", ["B1"]),
                articleInterestPage("Squid", ["B2"])
            ],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        )

        let viewModel = WMFForYouViewModel(response: response, summaryDataController: MockArticleSummaryDataController())
        let highlights = viewModel.pages.compactMap { $0.articleViewModels.first?.headerLabel.highlight }

        XCTAssertEqual(highlights.count, 4)
        XCTAssertEqual(highlights[1], "Octopus", "An article interest must be able to come second")
        XCTAssertEqual(highlights[3], "Squid")
    }

    /// The seeds come from local storage with their canonical title, which on zh.wikipedia is
    /// usually Simplified. A zh-Hant-TW reader must see the variant title in every header.
    @MainActor
    func testTheHeadersNameTheSeedsByTheirVariantTitle() {
        let taiwan = WMFProject.wikipedia(WMFLanguage(languageCode: "zh", languageVariantCode: "zh-Hant-TW"))
        func zh(_ title: String, _ displayTitle: String?) -> WMFForYouArticle {
            WMFForYouArticle(title: title, project: taiwan, displayTitle: displayTitle)
        }
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [
                WMFForYouInterestPageRelatedArticles(pageInterest: zh("软件", "軟體"), articles: [zh("操作系统", "作業系統")])
            ],
            becauseYouReadArticles: WMFForYouBecauseYouReadArticles(recentlyRead: zh("计算机_硬件", "計算機硬體"), articles: [zh("中央处理器", "中央處理器")]),
            continueReadingArticles: WMFForYouContinueReading(continueReadingArticle: zh("内存", "記憶體"), fromReadingListArticles: [zh("硬盘", "硬碟")])
        )

        let viewModel = WMFForYouViewModel(response: response, summaryDataController: MockArticleSummaryDataController())
        let cards = viewModel.pages.flatMap(\.articleViewModels)
        let highlights = Set(cards.compactMap(\.headerLabel.highlight))

        XCTAssertEqual(highlights, ["軟體", "計算機硬體", "記憶體", "硬碟"])
        XCTAssertEqual(Set(cards.map(\.displayTitle)), ["作業系統", "中央處理器", "記憶體", "硬碟"])
    }

    /// Every interest of the user gets a page. The feed does not stop at a fixed number.
    @MainActor
    func testEveryInterestGetsAPage() {
        let topics: [WMFArticleTopic] = [.architecture, .biography, .biology, .history, .mathematics, .music, .physics]
        let response = WMFForYouResponse(
            interestTopicRandomArticles: topics.map { interestPage($0, ["A"]) },
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        )

        let viewModel = WMFForYouViewModel(response: response, summaryDataController: MockArticleSummaryDataController())

        XCTAssertEqual(viewModel.pages.count, topics.count)
    }

    @MainActor
    func testModulesWithNoContentAreLeftOut() {
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [interestPage(.architecture, ["A1"])],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        )

        let viewModel = WMFForYouViewModel(response: response, summaryDataController: MockArticleSummaryDataController())

        XCTAssertEqual(viewModel.pages.map { $0.module }, [.basedOnInterests])
    }

    // MARK: - Deduplication

    @MainActor
    func testAnArticleIsNotRepeatedAcrossModules() {
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [interestPage(.architecture, ["Shared", "OnlyInterest"])],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: WMFForYouBecauseYouReadArticles(recentlyRead: article("Read"), articles: [article("Shared"), article("OnlyBecauseYouRead")]),
            continueReadingArticles: nil
        )

        let viewModel = WMFForYouViewModel(response: response, summaryDataController: MockArticleSummaryDataController())

        XCTAssertEqual(titles(of: viewModel.pages[0]), ["Shared", "OnlyInterest"])
        XCTAssertEqual(titles(of: viewModel.pages[1]), ["OnlyBecauseYouRead"], "The interest page is built first, so it keeps the shared article")
    }

    @MainActor
    func testAnArticleIsNotRepeatedWithinOneModule() {
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [interestPage(.architecture, ["Dup", "Dup", "Other"])],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        )

        let viewModel = WMFForYouViewModel(response: response, summaryDataController: MockArticleSummaryDataController())

        XCTAssertEqual(titles(of: viewModel.pages[0]), ["Dup", "Other"])
    }

    @MainActor
    func testTheContinueReadingArticleIsNotRepeatedAmongTheSavedArticles() {
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: WMFForYouContinueReading(
                continueReadingArticle: article("Current"),
                fromReadingListArticles: [article("Current"), article("Saved")]
            )
        )

        let viewModel = WMFForYouViewModel(response: response, summaryDataController: MockArticleSummaryDataController())

        XCTAssertEqual(titles(of: viewModel.pages[0]), ["Current", "Saved"])
    }

    // MARK: - Accessibility

    @MainActor
    func testHeaderLabelResolvesItsPlaceholderForVoiceOver() {
        let header = WMFForYouHeaderLabel(format: "Because you read: %1$@", highlight: "Octopus")

        XCTAssertEqual(header.accessibilityText, "Because you read: Octopus", "A reader needs the whole sentence, not the format string")
    }

    @MainActor
    func testCardAccessibilityLabelReadsWhyThenWhat() {
        let article = WMFForYouArticle(title: "Octopus", project: project)
        let header = WMFForYouHeaderLabel(format: "Because of your interest: %1$@", highlight: "Biology")
        let card = WMFForYouArticleCardViewModel(article: article, headerLabel: header, module: .basedOnInterests)
        card.extract = "An octopus is a soft-bodied mollusc."

        XCTAssertEqual(card.accessibilityLabel, "Because of your interest: Biology, Octopus, An octopus is a soft-bodied mollusc.")
    }

    @MainActor
    func testCardAccessibilityLabelFallsBackToTheDescription() {
        let article = WMFForYouArticle(title: "Octopus", project: project)
        let header = WMFForYouHeaderLabel(format: "Because you read: %1$@", highlight: "Squid")
        let card = WMFForYouArticleCardViewModel(article: article, headerLabel: header, module: .becauseYouRead)
        card.description = "Marine animal"
        card.extract = nil

        XCTAssertEqual(card.accessibilityLabel, "Because you read: Squid, Octopus, Marine animal")
    }

    /// A zh-Hant-TW reader sees the Traditional title. The canonical title stays for keys and for
    /// opening the article.
    @MainActor
    func testCardShowsTheVariantTitleAndKeepsTheCanonicalTitle() {
        let taiwan = WMFProject.wikipedia(WMFLanguage(languageCode: "zh", languageVariantCode: "zh-Hant-TW"))
        let article = WMFForYouArticle(title: "计算机硬件", project: taiwan, displayTitle: "計算機硬體")
        let header = WMFForYouHeaderLabel(format: "Because you read: %1$@", highlight: "电脑")
        let card = WMFForYouArticleCardViewModel(article: article, headerLabel: header, module: .becauseYouRead)

        XCTAssertEqual(card.displayTitle, "計算機硬體")
        XCTAssertEqual(card.title, "计算机硬件")
        XCTAssertTrue(card.cardUniqueKey.hasSuffix("计算机硬件"))
        XCTAssertTrue(card.accessibilityLabel.contains("計算機硬體"))
    }

    @MainActor
    func testCardDisplayTitleHasNoHTML() {
        let article = WMFForYouArticle(title: "IPhone 3G", project: project, displayTitle: "<span class=\"mw-page-title-main\">iPhone 3G</span>")
        let header = WMFForYouHeaderLabel(format: "Because you read: %1$@", highlight: "Apple")
        let card = WMFForYouArticleCardViewModel(article: article, headerLabel: header, module: .becauseYouRead)

        XCTAssertEqual(card.displayTitle, "iPhone 3G")
    }

    /// Articles from local sources, and responses cached before the display title existed, have none.
    @MainActor
    func testCardWithoutADisplayTitleShowsTheTitle() {
        let article = WMFForYouArticle(title: "Giant_squid", project: project)
        let header = WMFForYouHeaderLabel(format: "Because you read: %1$@", highlight: "Octopus")
        let card = WMFForYouArticleCardViewModel(article: article, headerLabel: header, module: .basedOnInterests)

        XCTAssertEqual(card.displayTitle, "Giant squid")
    }

    @MainActor
    func testCardTitleShownToTheReaderHasNoUnderscores() {
        let article = WMFForYouArticle(title: "Giant_squid", project: project)
        let header = WMFForYouHeaderLabel(format: "Because you read: %1$@", highlight: "Octopus")
        let card = WMFForYouArticleCardViewModel(article: article, headerLabel: header, module: .basedOnInterests)

        XCTAssertEqual(card.title, "Giant squid", "A reader must never see the database form of a title")
        XCTAssertTrue(card.cardUniqueKey.hasSuffix("Giant_squid"), "The card key keeps the database form, thus a hidden card stays matched")
    }

    @MainActor
    func testCardAccessibilityLabelReadsTheTitleWithNoUnderscores() {
        let article = WMFForYouArticle(title: "Giant_squid", project: project)
        let header = WMFForYouHeaderLabel(format: "Because you read: %1$@", highlight: "Octopus")
        let card = WMFForYouArticleCardViewModel(article: article, headerLabel: header, module: .basedOnInterests)
        card.description = "Marine animal"

        XCTAssertEqual(card.accessibilityLabel, "Because you read: Octopus, Giant squid, Marine animal")
    }

    // MARK: - Position in the feed

    @MainActor
    private func twoModuleViewModel() -> WMFForYouViewModel {
        WMFForYouViewModel(response: WMFForYouResponse(
            interestTopicRandomArticles: [
                interestPage(.biology, ["A1", "A2"]),
                interestPage(.history, ["B1", "B2"])
            ],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        ), summaryDataController: MockArticleSummaryDataController())
    }

    @MainActor
    func testFeedStartsWithNoRememberedPosition() {
        let viewModel = twoModuleViewModel()

        XCTAssertNil(viewModel.lastViewedModuleID)
        XCTAssertNil(viewModel.lastViewedCardKey)
    }

    @MainActor
    func testViewedModuleIsRemembered() {
        let viewModel = twoModuleViewModel()
        let secondModuleID = viewModel.pages[1].id

        viewModel.rememberViewedModule(secondModuleID)

        XCTAssertEqual(viewModel.lastViewedModuleID, secondModuleID)
    }

    @MainActor
    func testViewedCardIsRemembered() {
        let viewModel = twoModuleViewModel()
        let card = viewModel.pages[1].articleViewModels[0].cardUniqueKey

        viewModel.rememberViewedCard(card)

        XCTAssertEqual(viewModel.lastViewedCardKey, card)
    }

    @MainActor
    private func cardKeys(of viewModel: WMFForYouViewModel) -> [String] {
        viewModel.pages.flatMap { $0.articleViewModels.map { $0.cardUniqueKey } }
    }

    /// The remembered card carries no module of its own, so every card that goes through the
    /// deduplicator must have its own key. If two cards shared a key, a second module could restore
    /// the position to the same article.
    @MainActor
    func testCardKeysAreUniqueAcrossDeduplicatedModules() {
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [
                interestPage(.biology, ["Shared", "A2"]),
                interestPage(.history, ["Shared", "B2"])
            ],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: WMFForYouBecauseYouReadArticles(recentlyRead: article("Read"), articles: [article("Shared"), article("C1")]),
            continueReadingArticles: WMFForYouContinueReading(continueReadingArticle: article("Continue"), fromReadingListArticles: [article("Shared"), article("D1")])
        )

        let keys = cardKeys(of: WMFForYouViewModel(response: response, summaryDataController: MockArticleSummaryDataController()))

        XCTAssertEqual(keys.count, Set(keys).count)
    }

    /// Known gap, not a decision: the continue reading card does not go through the deduplicator, so
    /// the same article can also be in an earlier module. T427673 says that duplicate articles must
    /// not be in different modules on the same day. Which module keeps the article is a product
    /// decision, so this test records the behaviour of today.
    @MainActor
    func testContinueReadingCardCanRepeatAnArticleFromAnEarlierModule() {
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [interestPage(.biology, ["Shared", "A2"])],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: WMFForYouContinueReading(continueReadingArticle: article("Shared"), fromReadingListArticles: [])
        )

        let keys = cardKeys(of: WMFForYouViewModel(response: response, summaryDataController: MockArticleSummaryDataController()))

        XCTAssertEqual(keys.count - Set(keys).count, 1)
    }

    /// A new feed must start at the top, so the position must not come across from the old view model.
    @MainActor
    func testANewFeedHasNoRememberedPosition() {
        let viewModel = twoModuleViewModel()
        viewModel.rememberViewedModule(viewModel.pages[1].id)

        let newViewModel = twoModuleViewModel()

        XCTAssertNil(newViewModel.lastViewedModuleID)
    }

    // MARK: - Module logging IDs

    func testModuleLoggingIds() {
        XCTAssertEqual(WMFForYouModule.basedOnInterests.loggingId, "BasedOnInterestCard")
        XCTAssertEqual(WMFForYouModule.becauseYouRead.loggingId, "BecauseYouReadCard")
        XCTAssertEqual(WMFForYouModule.continueReading.loggingId, "ContinueReadingCard")
    }

    // MARK: - Feed emptiness

    /// `WMFHomeView` swaps the feed for the empty state on `isFeedEmpty`, so these pin down the
    /// three ways a feed with data can still have nothing to show: no pages, every module turned
    /// off, and every card hidden.

    @MainActor
    func testFeedWithVisibleModulesIsNotEmpty() {
        let viewModel = twoModuleViewModel()

        XCTAssertFalse(viewModel.isFeedEmpty)
    }

    @MainActor
    func testFeedWithNoPagesIsEmpty() {
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: nil,
            continueReadingArticles: nil
        )

        let viewModel = WMFForYouViewModel(response: response, summaryDataController: MockArticleSummaryDataController())

        XCTAssertTrue(viewModel.isFeedEmpty)
    }

    @MainActor
    func testFeedIsEmptyWhenEveryModuleIsTurnedOff() {
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [interestPage(.architecture, ["A1"])],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: WMFForYouBecauseYouReadArticles(recentlyRead: article("Read"), articles: [article("B1")]),
            continueReadingArticles: WMFForYouContinueReading(continueReadingArticle: article("C1"), fromReadingListArticles: [])
        )

        let viewModel = WMFForYouViewModel(
            response: response,
            moduleVisibility: WMFForYouModuleVisibility(basedOnInterests: false, becauseYouRead: false, continueReading: false, placesOfInterest: true, random: true),
            summaryDataController: MockArticleSummaryDataController()
        )

        XCTAssertTrue(viewModel.isFeedEmpty, "The pages exist, but none of them may be shown")
    }

    @MainActor
    func testFeedIsEmptyWhenEveryCardIsHidden() {
        let viewModel = twoModuleViewModel()

        viewModel.hiddenCardKeys = Set(cardKeys(of: viewModel))

        XCTAssertTrue(viewModel.isFeedEmpty)
    }

    @MainActor
    func testTurningOffOneModuleKeepsTheOthers() {
        let response = WMFForYouResponse(
            interestTopicRandomArticles: [interestPage(.architecture, ["A1"])],
            interestPageRelatedArticles: [],
            becauseYouReadArticles: WMFForYouBecauseYouReadArticles(recentlyRead: article("Read"), articles: [article("B1")]),
            continueReadingArticles: nil
        )

        let viewModel = WMFForYouViewModel(
            response: response,
            moduleVisibility: WMFForYouModuleVisibility(basedOnInterests: false, becauseYouRead: true, continueReading: true, placesOfInterest: true, random: true),
            summaryDataController: MockArticleSummaryDataController()
        )

        XCTAssertEqual(viewModel.visibleArticlesByPage.map { $0.page.module }, [.becauseYouRead])
        XCTAssertFalse(viewModel.isFeedEmpty)
    }

    @MainActor
    func testAModuleWithEveryCardHiddenLeavesTheFeed() {
        let viewModel = twoModuleViewModel()
        let firstPage = viewModel.pages[0]

        viewModel.hiddenCardKeys = Set(firstPage.articleViewModels.map { $0.cardUniqueKey })

        XCTAssertEqual(viewModel.visibleArticlesByPage.map { $0.page.id }, [viewModel.pages[1].id])
        XCTAssertFalse(viewModel.isFeedEmpty, "One whole module is gone, but the other still shows")
    }

    @MainActor
    func testAHiddenCardIsLeftOutButItsModuleStays() {
        let viewModel = twoModuleViewModel()
        let hiddenKey = viewModel.pages[0].articleViewModels[0].cardUniqueKey

        viewModel.hiddenCardKeys = [hiddenKey]

        let visible = viewModel.visibleArticlesByPage
        XCTAssertEqual(visible.count, 2)
        XCTAssertEqual(visible[0].articles.map { $0.cardUniqueKey }, [viewModel.pages[0].articleViewModels[1].cardUniqueKey])
    }
}
