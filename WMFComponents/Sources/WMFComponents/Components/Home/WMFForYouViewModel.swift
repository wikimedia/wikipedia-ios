import Foundation
import UIKit
import SwiftUI
import WMFData
import WMFNativeLocalizations

// MARK: - Module types and visibility

public enum WMFForYouCustomizeInterestsSource {
    case card(WMFForYouArticleCardViewModel)
    case emptyFeed
}

public enum WMFForYouModule {
    case basedOnInterests
    case becauseYouRead
    case continueReading
    case placesOfInterest
    case random
    case games

    public var loggingId: String {
        switch self {
        case .basedOnInterests: return "BasedOnInterestCard"
        case .becauseYouRead: return "BecauseYouReadCard"
        case .continueReading: return "ContinueReadingCard"
        case .placesOfInterest: return "PlacesOfInterestCard"
        case .random: return "RandomCard"
        case .games: return "WikiGameCard"
        }
    }
}

/// A default argument runs in the context of the caller, which is not the main actor. This type
/// only carries flags, thus it needs no isolation.
public nonisolated struct WMFForYouModuleVisibility: Equatable {
    public var basedOnInterests: Bool
    public var becauseYouRead: Bool
    public var continueReading: Bool
    public var placesOfInterest: Bool

    /// False when the module is off in settings, or when the reader hid it today.
    public var random: Bool
    public var games: Bool

    public init(basedOnInterests: Bool, becauseYouRead: Bool, continueReading: Bool, placesOfInterest: Bool, random: Bool, games: Bool = true) {
        self.basedOnInterests = basedOnInterests
        self.becauseYouRead = becauseYouRead
        self.continueReading = continueReading
        self.placesOfInterest = placesOfInterest
        self.random = random
        self.games = games
    }

    public func isVisible(_ module: WMFForYouModule) -> Bool {
        switch module {
        case .basedOnInterests: return basedOnInterests
        case .becauseYouRead: return becauseYouRead
        case .continueReading: return continueReading
        case .placesOfInterest: return placesOfInterest
        case .random: return random
        case .games: return games
        }
    }
}

// MARK: - Header label

public struct WMFForYouHeaderLabel {
    public let symbol: WMFSFSymbolIcon?
    /// A format string with one placeholder for `highlight`, or plain text when `highlight` is nil.
    public let format: String
    public let highlight: String?

    public init(symbol: WMFSFSymbolIcon? = nil, format: String, highlight: String) {
        self.symbol = symbol
        self.format = format
        self.highlight = highlight
    }

    /// A label with no highlighted part. The text is shown as it is, not used as a format, so a
    /// translation that contains "%" stays correct.
    public init(symbol: WMFSFSymbolIcon? = nil, text: String) {
        self.symbol = symbol
        self.format = text
        self.highlight = nil
    }

    public var accessibilityText: String {
        guard let highlight else { return format }
        return String.localizedStringWithFormat(format, highlight)
    }
}

// MARK: - View models

@MainActor
public final class WMFForYouViewModel: ObservableObject {

    @Published public var pages: [WMFForYouPageViewModel] = []
    /// The Places of interest page leaves out only the articles that the feed shows, so it is
    /// built again when a module or a card is hidden or shown.
    @Published public var moduleVisibility: WMFForYouModuleVisibility {
        didSet {
            if moduleVisibility != oldValue { rebuildPlacesPage() }
        }
    }
    @Published public var hiddenCardKeys: Set<String> {
        didSet {
            if hiddenCardKeys != oldValue { rebuildPlacesPage() }
        }
    }

    public var onRefresh: (() async -> Void)?
    public var onHideModule: ((WMFForYouArticleCardViewModel) -> Void)?
    public var onHideCard: ((WMFForYouArticleCardViewModel) -> Void)?
    public var onCustomizeInterests: ((WMFForYouCustomizeInterestsSource) -> Void)?
    public var onTapCard: ((WMFForYouArticleCardViewModel) -> Void)?
    public var onSaveCard: ((WMFForYouArticleCardViewModel) -> Void)?
    public var onShareCard: ((WMFForYouArticleCardViewModel) -> Void)?
    public var onUnsaveCard: ((WMFForYouArticleCardViewModel) -> Void)?

    /// The Shuffle button of the Random article card. It opens the randomizer.
    public var onShuffle: ((WMFForYouArticleCardViewModel) -> Void)?
    public var onUserInteraction: (() -> Void)?
    public var onEmptyViewAppearance: (() -> Void)?
    /// The "Go to Places" button of the Places of interest location prompt.
    public var onTapGoToPlaces: (() -> Void)?
    /// The Places of interest location prompt is on the screen.
    public var onShowPlacesPrompt: (() -> Void)?
    public let endOfFeedViewModel = WMFForYouEndOfFeedCardViewModel()

    /// Whether the response had a random article. The data controller gives none while the module
    /// is off in settings, so the feed must load again when the reader turns it on.
    public let hasRandomArticle: Bool

    /// Called with a card that the user really sees on the screen.
    public var onShowCard: ((WMFForYouArticleCardViewModel) -> Void)?

    /// Called when the Games card is on the screen.
    public var onShowGamesTeaser: ((WMFForYouGamesTeaserViewModel) -> Void)?

    /// The card of the Games module, if the feed has one. It comes from a fetch of its own, so it
    /// can arrive after the feed: the home view model then builds the feed again with it.
    public let gamesTeaser: WMFForYouGamesTeaserViewModel?

    var emptySubtitle: String {
        let format = WMFLocalizedString("home-empty-for-you-feed-subtitle", value: "Turn on the %1$@“For you”%2$@ modules to start seeing content based on your preferences.", comment: "Message shown on the Home tab's For You segment when the reader has turned off every For You module in settings. “For you” matches the segment name. %1$@ and %2$@ are opening and closing bold.")
        return String.localizedStringWithFormat(format, "<b>", "</b>")
    }

    // MARK: - Position in the feed
    private(set) var lastViewedModuleID: UUID?
    private(set) var lastViewedCardKey: String?

    func rememberViewedModule(_ moduleID: UUID?) {
        lastViewedModuleID = moduleID
        preloader.preloadModule(after: moduleID, in: preloadablePages, hiddenCardKeys: hiddenCardKeys)
    }

    /// Lets a test wait until the preloads are complete.
    func waitForPreloads() async {
        await preloader.waitForAllPreloadTasks()
    }

    func rememberViewedCard(_ cardKey: String?) {
        lastViewedCardKey = cardKey
    }

    /// Takes the position of the feed this one replaces, when both show the same day's content.
    /// Pages get new identifiers in each feed, so a page is matched by its first card.
    func restorePosition(from previous: WMFForYouViewModel) {
        lastViewedCardKey = previous.lastViewedCardKey

        guard let previousModuleID = previous.lastViewedModuleID else { return }
        if previousModuleID == previous.endOfFeedViewModel.id {
            lastViewedModuleID = endOfFeedViewModel.id
            return
        }
        guard let previousPageKey = previous.pages.first(where: { $0.id == previousModuleID })?.pageKey else { return }
        lastViewedModuleID = pages.first { $0.pageKey == previousPageKey }?.id
    }

    private let preloader: WMFForYouModulePreloader

    private var preloadablePages: [WMFForYouPageViewModel] {
        pages.filter { isShown($0) }
    }

    /// The preloader starts network requests when the feed is built, so tests must give a mocked
    /// `summaryDataController`.
    public init(
        response: WMFForYouResponse,
        gamesTeaser: WMFForYouGamesTeaserViewModel? = nil,
        placesOfInterest: WMFForYouPlacesOfInterest? = nil,
        moduleVisibility: WMFForYouModuleVisibility = WMFForYouModuleVisibility(basedOnInterests: true, becauseYouRead: true, continueReading: true, placesOfInterest: true, random: true),
        hiddenCardKeys: Set<String> = [],
        summaryDataController: WMFArticleSummaryDataControlling & Sendable = WMFArticleSummaryDataController.shared
    ) {
        self.moduleVisibility = moduleVisibility
        self.hiddenCardKeys = hiddenCardKeys
        self.preloader = WMFForYouModulePreloader(summaryDataController: summaryDataController)
        self.gamesTeaser = gamesTeaser

        let built = Self.makePages(from: response, gamesTeaser: gamesTeaser)
        self.basePages = built.pages
        self.placesInsertionIndex = built.placesInsertionIndex
        self.placesOfInterest = placesOfInterest
        let places = Self.makePlacesPage(from: placesOfInterest, excluding: Self.shownArticleKeys(in: built.pages, moduleVisibility: moduleVisibility, hiddenCardKeys: hiddenCardKeys), hiddenCardKeys: hiddenCardKeys, id: placesPageID, reusing: nil, cards: [:])
        self.placesCardsByKey = places.cardsByKey
        self.pages = Self.joined(basePages: built.pages, placesPage: places.page, at: built.placesInsertionIndex)
        self.hasRandomArticle = response.randomArticle != nil

        preloader.preloadInitialModules(in: preloadablePages, hiddenCardKeys: hiddenCardKeys)
        endOfFeedViewModel.variant = pages.isEmpty ? .emptyFeed : .endOfFeed
    }

    // MARK: - Places of interest

    /// The pages built from the For You response. The Places of interest page is not one of them:
    /// it follows the location in Places and loads on its own, so `setPlacesOfInterest` swaps it
    /// without rebuilding the rest of the feed.
    private let basePages: [WMFForYouPageViewModel]
    /// Where the Places of interest page goes in `basePages`: after Continue reading.
    private let placesInsertionIndex: Int
    /// The id of the Places of interest page, whatever it shows. The feed view and
    /// `lastViewedModuleID` find the reader's module by its page id, so a reload that swaps the
    /// prompt for cards, or new cards for old ones, must not change it.
    private let placesPageID = UUID()
    /// The module that the Places of interest page shows, so a feed that replaces this one can keep it.
    private(set) var placesOfInterest: WMFForYouPlacesOfInterest?
    /// The cards of the Places of interest page, by `placesCardKey`. A rebuild reuses them, so a
    /// card keeps its saved state and its loaded image when another card is hidden.
    private var placesCardsByKey: [String: WMFForYouArticleCardViewModel] = [:]
    /// Called with the Places cards that a rebuild made new, which do not know their saved state
    /// yet. Not called for the cards of `init`: whoever builds the feed refreshes them all.
    public var onNewPlacesCards: (([WMFForYouArticleCardViewModel]) -> Void)?

    /// Replaces the Places of interest module. Nil removes it: there is a location but no
    /// article near it, or the request failed.
    public func setPlacesOfInterest(_ placesOfInterest: WMFForYouPlacesOfInterest?) {
        self.placesOfInterest = placesOfInterest
        rebuildPlacesPage()
    }

    private func rebuildPlacesPage() {
        let currentPrompt = pages.lazy.compactMap(\.locationPrompt).first
        let shownKeys = Self.shownArticleKeys(in: basePages, moduleVisibility: moduleVisibility, hiddenCardKeys: hiddenCardKeys)
        let places = Self.makePlacesPage(from: placesOfInterest, excluding: shownKeys, hiddenCardKeys: hiddenCardKeys, id: placesPageID, reusing: currentPrompt, cards: placesCardsByKey)
        let placesPage = places.page
        let newCards = places.cardsByKey.filter { placesCardsByKey[$0.key] == nil }.map(\.value)
        placesCardsByKey = places.cardsByKey
        pages = Self.joined(basePages: basePages, placesPage: placesPage, at: placesInsertionIndex)
        if !newCards.isEmpty {
            onNewPlacesCards?(newCards)
        }
        // The preloader skips the cards it already loaded, so only new Places cards load here.
        // The Places page keeps its id, so a reader on it gets its new cards preloaded too.
        if lastViewedModuleID == placesPageID, let placesPage {
            preloader.preload(page: placesPage, hiddenCardKeys: hiddenCardKeys)
        }
        if lastViewedModuleID == nil {
            preloader.preloadInitialModules(in: preloadablePages, hiddenCardKeys: hiddenCardKeys)
        } else {
            preloader.preloadModule(after: lastViewedModuleID, in: preloadablePages, hiddenCardKeys: hiddenCardKeys)
        }
        endOfFeedViewModel.variant = pages.isEmpty ? .emptyFeed : .endOfFeed
    }

    private static func joined(basePages: [WMFForYouPageViewModel], placesPage: WMFForYouPageViewModel?, at index: Int) -> [WMFForYouPageViewModel] {
        guard let placesPage else { return basePages }
        var pages = basePages
        pages.insert(placesPage, at: min(index, pages.count))
        return pages
    }

    static let placesReasonFormat = WMFLocalizedString("for-you-header-places-of-interest-distance", value: "%1$@ • Based on your location in Places", comment: "Header on a For You feed card showing an article about a place near the last location the reader viewed in the Places tab. %1$@ is replaced with the distance from that location to the place, for example \"1 km\".")

    /// The header of a Places of interest card: the distance from the location in Places, then the
    /// reason. Internal for tests.
    static func placesHeaderLabel(distanceMeters: Double, locale: Locale = .current) -> WMFForYouHeaderLabel {
        WMFForYouHeaderLabel(
            symbol: .mappinAndEllipse,
            format: placesReasonFormat,
            highlight: MeasurementFormatter.wmfShortDistance(meters: distanceMeters, locale: locale)
        )
    }

    /// The `articleKey` of each card that the feed shows: its module is on and the reader has not
    /// hidden the card.
    private static func shownArticleKeys(in pages: [WMFForYouPageViewModel], moduleVisibility: WMFForYouModuleVisibility, hiddenCardKeys: Set<String>) -> Set<String> {
        Set(pages
            .filter { moduleVisibility.isVisible($0.module) }
            .flatMap(\.articleViewModels)
            .filter { !hiddenCardKeys.contains($0.cardUniqueKey) }
            .map(\.articleKey))
    }

    /// - Parameters:
    ///   - shownKeys: The articles that other modules show. Places leaves them out.
    ///   - currentPrompt: The prompt on screen. A reload that still needs a location keeps it, so
    ///     its impression is not logged again.
    ///   - cards: The cards of the page on screen, by `placesCardKey`. A place that has one keeps it.
    /// - Returns: The page, and its cards by `placesCardKey`.
    private static func makePlacesPage(from placesOfInterest: WMFForYouPlacesOfInterest?, excluding shownKeys: Set<String>, hiddenCardKeys: Set<String>, id: UUID, reusing currentPrompt: WMFForYouPlacesPromptViewModel?, cards existingCards: [String: WMFForYouArticleCardViewModel]) -> (page: WMFForYouPageViewModel?, cardsByKey: [String: WMFForYouArticleCardViewModel]) {
        switch placesOfInterest {
        case nil:
            return (nil, [:])
        case .needsLocation:
            return (WMFForYouPageViewModel(id: id, locationPrompt: currentPrompt ?? WMFForYouPlacesPromptViewModel()), [:])
        case .places(let places):
            // An article that another module shows, or a card the reader hid, is left out. The
            // places come in today's order, so the next one takes its place. The cards then show
            // nearest first.
            let chosen = places
                .map { place in
                    let key = placesCardKey(place)
                    let card = existingCards[key] ?? WMFForYouArticleCardViewModel(article: place.article, headerLabel: placesHeaderLabel(distanceMeters: place.distanceMeters), module: .placesOfInterest)
                    return (place: place, key: key, card: card)
                }
                .filter { !shownKeys.contains($0.card.articleKey) && !$0.card.isHidden(in: hiddenCardKeys) }
                .prefix(WMFHomeDataController.placesOfInterestCardCount)
                .sorted { $0.place.distanceMeters < $1.place.distanceMeters }
            guard !chosen.isEmpty else { return (nil, [:]) }
            let cardsByKey = Dictionary(chosen.map { ($0.key, $0.card) }, uniquingKeysWith: { first, _ in first })
            return (WMFForYouPageViewModel(id: id, module: .placesOfInterest, articleViewModels: chosen.map(\.card)), cardsByKey)
        }
    }

    /// Identifies the card of a place. It has the distance, because the card's header shows it:
    /// the same article seen from a new location needs a new card.
    private static func placesCardKey(_ place: WMFForYouPlace) -> String {
        "\(place.article.project.id)_\(place.article.title)_\(place.distanceMeters)"
    }

    // MARK: - Building the feed

    /// Whether the feed shows the page: its module is on, and the reader has not hidden all of
    /// its cards. The Places of interest location prompt has no card to hide.
    func isShown(_ page: WMFForYouPageViewModel) -> Bool {
        guard moduleVisibility.isVisible(page.module) else { return false }
        switch page.content {
        case .articles(let articleViewModels):
            return articleViewModels.contains { !hiddenCardKeys.contains($0.cardUniqueKey) }
        case .locationPrompt:
            return true
        case .gamesTeaser(let gamesTeaser):
            return !hiddenCardKeys.contains(gamesTeaser.cardUniqueKey)
        }
    }

    private static func makePages(from response: WMFForYouResponse, gamesTeaser: WMFForYouGamesTeaserViewModel?) -> (pages: [WMFForYouPageViewModel], placesInsertionIndex: Int) {
        var deduplicator = ArticleDeduplicator()

        // Built first, so that the random article keeps its card when another module has the same
        // article. This module has one card, and its article stays for the day: if it lost the
        // card, the module would be gone until tomorrow. The other module drops its copy.
        let randomPages = makeRandomPages(from: response, deduplicator: &deduplicator)
        let interestPages = makeInterestPages(from: response, deduplicator: &deduplicator)
        let becauseYouReadPages = makeBecauseYouReadPages(from: response, deduplicator: &deduplicator)
        let continueReadingPages = makeContinueReadingPages(from: response, deduplicator: &deduplicator)

        // The first few interest pages open the feed; the rest follow the other modules.
        let leadingInterestPages = Array(interestPages.prefix(maxLeadingInterestPages))
        let trailingInterestPages = Array(interestPages.dropFirst(maxLeadingInterestPages))

        let gamesPages = gamesTeaser.map { [WMFForYouPageViewModel(gamesTeaser: $0)] } ?? []

        // Places of interest goes after Continue reading and before Random, the order of the spec.
        let pagesBeforePlaces = leadingInterestPages + becauseYouReadPages + continueReadingPages
        return (pagesBeforePlaces + randomPages + gamesPages + trailingInterestPages, pagesBeforePlaces.count)
    }

    private static let maxLeadingInterestPages = 3

    /// Builds one page for each interest, and mixes the topics and the articles one after the other.
    private static func makeInterestPages(from response: WMFForYouResponse, deduplicator: inout ArticleDeduplicator) -> [WMFForYouPageViewModel] {
        let interestFormat = WMFLocalizedString("for-you-header-interest", value: "Because of your interest: %1$@", comment: "Header on a For You feed card explaining it was chosen from one of the user's interests. %1$@ is replaced with the interest name.")

        var topicPages: [WMFForYouPageViewModel] = []
        var articlePages: [WMFForYouPageViewModel] = []

        for topicArticles in response.interestTopicRandomArticles {
            let header = WMFForYouHeaderLabel(format: interestFormat, highlight: topicArticles.topic.displayName)
            topicPages.append(WMFForYouPageViewModel(module: .basedOnInterests, headerLabel: header, articles: deduplicator.removingDuplicates(from: topicArticles.articles)))
        }

        for relatedArticles in response.interestPageRelatedArticles {
            let header = WMFForYouHeaderLabel(format: interestFormat, highlight: relatedArticles.pageInterest.titleForReader)
            articlePages.append(WMFForYouPageViewModel(module: .basedOnInterests, headerLabel: header, articles: deduplicator.removingDuplicates(from: relatedArticles.articles)))
        }

        return interleaved(topicPages, articlePages)
    }

    /// Puts the pages of two lists one after the other.
    private static func interleaved(_ first: [WMFForYouPageViewModel], _ second: [WMFForYouPageViewModel]) -> [WMFForYouPageViewModel] {
        var pages: [WMFForYouPageViewModel] = []

        for index in 0..<max(first.count, second.count) {
            if index < first.count {
                pages.append(first[index])
            }
            if index < second.count {
                pages.append(second[index])
            }
        }

        return pages
    }

    private static func makeBecauseYouReadPages(from response: WMFForYouResponse, deduplicator: inout ArticleDeduplicator) -> [WMFForYouPageViewModel] {
        guard let becauseYouRead = response.becauseYouReadArticles else { return [] }

        let header = WMFForYouHeaderLabel(
            symbol: .clock,
            format: WMFLocalizedString("for-you-header-because-you-read", value: "Because you read: %1$@", comment: "Header on a For You feed card shown because the user recently read a related article. %1$@ is replaced with the article title."),
            highlight: becauseYouRead.recentlyRead.titleForReader
        )

        return [WMFForYouPageViewModel(module: .becauseYouRead, headerLabel: header, articles: deduplicator.removingDuplicates(from: becauseYouRead.articles))]
    }

    private static func makeContinueReadingPages(from response: WMFForYouResponse, deduplicator: inout ArticleDeduplicator) -> [WMFForYouPageViewModel] {
        guard let continueReading = response.continueReadingArticles else { return [] }

        var cards: [WMFForYouArticleCardViewModel] = []

        if let continueReadingArticle = continueReading.continueReadingArticle {
            let continueHeader = WMFForYouHeaderLabel(
                symbol: .newspaper,
                format: CommonStrings.continueReadingTitle,
                highlight: continueReadingArticle.titleForReader
            )
            cards.append(WMFForYouArticleCardViewModel(article: continueReadingArticle, headerLabel: continueHeader, module: .continueReading))
            deduplicator.markUsed(continueReadingArticle)
        }

        let savedFormat = WMFLocalizedString("for-you-header-saved-article", value: "From your reading list", comment: "Header on a For You feed card showing an article from the user's reading list.")
        let savedCards = deduplicator.removingDuplicates(from: continueReading.fromReadingListArticles).map { article in
            let header = WMFForYouHeaderLabel(symbol: .bookmarkFill, format: savedFormat, highlight: article.titleForReader)
            return WMFForYouArticleCardViewModel(article: article, headerLabel: header, module: .continueReading)
        }
        cards.append(contentsOf: savedCards)

        guard !cards.isEmpty else { return [] }
        return [WMFForYouPageViewModel(module: .continueReading, articleViewModels: cards)]
    }

    /// One page with one card: the random article of the day. It needs no interests and no
    /// reading history, so it is also what a new reader sees.
    private static func makeRandomPages(from response: WMFForYouResponse, deduplicator: inout ArticleDeduplicator) -> [WMFForYouPageViewModel] {
        guard let randomArticle = response.randomArticle else { return [] }

        let articles = deduplicator.removingDuplicates(from: [randomArticle])
        guard !articles.isEmpty else { return [] }

        let header = WMFForYouHeaderLabel(text: WMFHomeLocalizedStrings.randomArticle)
        return [WMFForYouPageViewModel(module: .random, headerLabel: header, articles: articles)]
    }
}

/// Keeps an article from appearing more than once in the feed, whichever module it came from.
private struct ArticleDeduplicator {

    private var seenKeys: Set<String> = []

    mutating func removingDuplicates(from articles: [WMFForYouArticle]) -> [WMFForYouArticle] {
        articles.filter { seenKeys.insert(key(for: $0)).inserted }
    }

    mutating func markUsed(_ article: WMFForYouArticle) {
        seenKeys.insert(key(for: article))
    }

    private func key(for article: WMFForYouArticle) -> String {
        "\(article.project.id)_\(article.title)"
    }
}

@MainActor
public final class WMFForYouPageViewModel: ObservableObject, Identifiable {

    /// What a page shows: article cards, the Places of interest prompt to pick a location when
    /// Places has none, or the Games card. One of them only.
    public enum Content {
        case articles([WMFForYouArticleCardViewModel])
        case locationPrompt(WMFForYouPlacesPromptViewModel)
        case gamesTeaser(WMFForYouGamesTeaserViewModel)
    }

    public let id: UUID
    public let module: WMFForYouModule
    public let content: Content

    /// The cards of the page. Empty for a page that shows something else.
    public var articleViewModels: [WMFForYouArticleCardViewModel] {
        guard case .articles(let articleViewModels) = content else { return [] }
        return articleViewModels
    }

    public var locationPrompt: WMFForYouPlacesPromptViewModel? {
        guard case .locationPrompt(let locationPrompt) = content else { return nil }
        return locationPrompt
    }

    public var gamesTeaser: WMFForYouGamesTeaserViewModel? {
        guard case .gamesTeaser(let gamesTeaser) = content else { return nil }
        return gamesTeaser
    }

    /// Identifies the page across two builds of the feed, which give the page a new `id`. A feed
    /// has at most one Places of interest page, so that page keeps its key whatever it shows.
    var pageKey: String? {
        switch content {
        case .articles(let articleViewModels):
            return module == .placesOfInterest ? Self.placesOfInterestPageKey : articleViewModels.first?.cardUniqueKey
        case .locationPrompt:
            return Self.placesOfInterestPageKey
        case .gamesTeaser(let gamesTeaser):
            return gamesTeaser.cardUniqueKey
        }
    }

    private static let placesOfInterestPageKey = "places-of-interest"

    /// - Parameter id: Pass the id of the page this one replaces, so the feed keeps its position
    ///   on it.
    public init(id: UUID = UUID(), locationPrompt: WMFForYouPlacesPromptViewModel) {
        self.id = id
        self.module = .placesOfInterest
        self.content = .locationPrompt(locationPrompt)
    }

    public init(gamesTeaser: WMFForYouGamesTeaserViewModel) {
        self.id = UUID()
        self.module = .games
        self.content = .gamesTeaser(gamesTeaser)
    }

    public convenience init(module: WMFForYouModule, headerLabel: WMFForYouHeaderLabel, articles: [WMFForYouArticle]) {
        self.init(module: module, articleViewModels: articles.map {
            WMFForYouArticleCardViewModel(article: $0, headerLabel: headerLabel, module: module)
        })
    }

    /// - Parameter id: Pass the id of the page this one replaces, so the feed keeps its position
    ///   on it.
    public init(id: UUID = UUID(), module: WMFForYouModule, articleViewModels: [WMFForYouArticleCardViewModel]) {
        self.id = id
        self.module = module
        self.content = .articles(articleViewModels)
        Self.assignCardIndexes(to: articleViewModels)
    }

    /// Fixes each card's position in the carousel the first time a page has the card. Every article
    /// page goes through here so a card's design never depends on which other cards happen to be
    /// hidden. A rebuild of the Places of interest page reuses its cards: they keep their index, and
    /// a new card takes the lowest index that no kept card has.
    private static func assignCardIndexes(to cards: [WMFForYouArticleCardViewModel]) {
        let keptIndexes = Set(cards.filter(\.hasCardIndex).map(\.cardIndex))
        var nextIndex = 0
        for card in cards where !card.hasCardIndex {
            while keptIndexes.contains(nextIndex) {
                nextIndex += 1
            }
            card.cardIndex = nextIndex
            card.hasCardIndex = true
            nextIndex += 1
        }
    }
}

@MainActor
public final class WMFForYouArticleCardViewModel: ObservableObject, Identifiable {

    public let id = UUID()
    public let headerLabel: WMFForYouHeaderLabel
    /// The canonical title, for keys, fetches and opening the article.
    public let title: String
    /// The title to show: in the feed's language variant when the search gave one, else `title`.
    public let displayTitle: String
    public let project: WMFProject
    public let module: WMFForYouModule
    @Published public var description: String?
    @Published public var extract: String?
    @Published public var uiImage: UIImage?
    @Published public var sampledColor: Color?
    @Published public var isSaved: Bool = false

    /// Position of this card in its carousel, fixed once by `WMFForYouPageViewModel` when the page
    /// is built. The card design is chosen from this, so it must not follow the live filtered
    /// position - otherwise hiding one card re-styles every card after it.
    public fileprivate(set) var cardIndex: Int = 0
    /// Whether a page set `cardIndex`. A card that a rebuild reuses keeps its index.
    fileprivate var hasCardIndex = false

    public enum LoadState {
        case loading, loaded
    }
    @Published public var loadState: LoadState = .loading

    /// Whether this article has an image to show.
    public enum ImageAvailability {
        case unknown /// The summary has not arrived yet, so we do not know.
        case available
        case unavailable
    }
    @Published public var imageAvailability: ImageAvailability = .unknown

    public var accessibilityLabel: String {
        var parts: [String] = []
        if !headerLabel.format.isEmpty {
            parts.append(headerLabel.accessibilityText)
        }
        parts.append(displayTitle)
        if let extract, !extract.isEmpty {
            parts.append(extract)
        } else if let description, !description.isEmpty {
            parts.append(description)
        }
        return parts.joined(separator: ", ")
    }

    public func refreshSavedState(isSaved: Bool) {
        self.isSaved = isSaved
    }

    public func toggleSaved() {
        isSaved.toggle()
    }

    private var loadTask: Task<Void, Never>?

    public let cardUniqueKey: String

    // MARK: - Localized strings

    public var saveTitle: String {
        CommonStrings.shortSaveTitle
    }

    public var unsaveTitle: String {
        CommonStrings.shortUnsaveTitle
    }

    public var shareTitle: String {
        CommonStrings.shortShareTitle
    }

    public var hideCardTitle: String {
        WMFHomeLocalizedStrings.hideCard
    }

    public var hideModuleTitle: String {
        WMFHomeLocalizedStrings.hideModule
    }

    public var shuffleTitle: String {
        WMFHomeLocalizedStrings.shuffle
    }

    public let customizeInterestsTitle = WMFLocalizedString("for-you-menu-customize-interests", value: "Customize interests", comment: "Menu action to open the interests customization screen from a For You feed card.")

    public init(article: WMFForYouArticle, headerLabel: WMFForYouHeaderLabel, module: WMFForYouModule) {
        self.headerLabel = headerLabel
        self.title = article.title.normalizedForDisplay
        self.displayTitle = article.titleForReader
        self.project = article.project
        self.cardUniqueKey = "for_you_\(article.project.id)_\(article.title)"
        self.module = module
    }

    /// The project and the display-form title, to find the same article in two modules. Titles
    /// from the search API have spaces, and titles from Core Data have underscores.
    /// `cardUniqueKey` keeps the raw title, because saved hidden-card keys use it.
    var articleKey: String {
        "\(project.id)_\(title)"
    }

    /// Whether the reader hid this article. A saved hidden-card key has the title as the module
    /// that hid it got it: with spaces or with underscores. So both forms are checked.
    func isHidden(in hiddenCardKeys: Set<String>) -> Bool {
        let prefix = "for_you_\(project.id)_"
        return hiddenCardKeys.contains(cardUniqueKey)
            || hiddenCardKeys.contains(prefix + title)
            || hiddenCardKeys.contains(prefix + title.replacingOccurrences(of: " ", with: "_"))
    }

    /// Rewrites a Commons thumbnail URL to ask for a wider rendering.
    ///
    /// Thumbnail URLs carry their width as a path component - `.../640px-Example.jpg` - so the size
    /// is changed by swapping that number. Returns nil when the URL has no such component, which
    /// means it is already the original file and cannot be scaled up.
    static func upsizedThumbnailURL(from thumbnailURL: URL) -> URL? {
        var urlString = thumbnailURL.absoluteString
        guard let range = urlString.range(of: #"/\d+px-"#, options: .regularExpression) else {
            return nil
        }
        urlString.replaceSubrange(range, with: "/\(ImageUtils.leadImageWidth())px-")
        return URL(string: urlString)
    }

    public func load() {
        guard loadTask == nil else { return }
        loadTask = Task { [weak self] in
            guard let self else { return }
            guard let summary = try? await WMFArticleSummaryDataController.shared.fetchArticleSummary(project: project, title: title) else {
                self.imageAvailability = .unavailable
                self.loadState = .loaded
                return
            }
            self.description = summary.description
            self.extract = summary.extract
            guard let thumbnailURL = summary.thumbnailURL else {
                self.imageAvailability = .unavailable
                self.loadState = .loaded
                return
            }

            // The article has an image, so let the card settle on its image design now. The image
            // itself arrives later, and only a failed download changes the design after this.
            self.imageAvailability = .available

            // Ask for a bigger rendering than the summary's thumbnail, which is far too small for
            // a full screen card. Falls back to the thumbnail if the larger one is unavailable:
            let data: Data
            if let largeURL = Self.upsizedThumbnailURL(from: thumbnailURL),
               let largeData = try? await WMFImageDataController.shared.fetchImageData(url: largeURL) {
                data = largeData
            } else if let originalData = try? await WMFImageDataController.shared.fetchImageData(url: thumbnailURL) {
                data = originalData
            } else {
                self.imageAvailability = .unavailable
                self.loadState = .loaded
                return
            }

            // Sample before showing anything, off the main actor: the pixel work is far too
            // expensive to run while the user is swiping.
            let color = await WMFImageColorSampler.shared.sampledColor(from: data)

            // The photograph, its colour and the loaded flag land in one update, so the card
            // appears complete. Showing the image first put it on screen against a black gradient
            // that then turned coloured, which reads as a flash. The card view fades the whole
            // change in off `loadState`.
            self.uiImage = UIImage(data: data)
            self.sampledColor = color
            self.loadState = .loaded
        }
    }

    deinit {
        loadTask?.cancel()
    }
}

extension WMFForYouArticle {
    /// The title to show to a reader: the display title without HTML, in the feed's language
    /// variant when there is one, else the canonical title without underscores.
    var titleForReader: String {
        let displayTitle = displayTitle?.removingHTML.trimmingCharacters(in: .whitespacesAndNewlines)
        if let displayTitle, !displayTitle.isEmpty {
            return displayTitle
        }
        return title.normalizedForDisplay
    }
}
