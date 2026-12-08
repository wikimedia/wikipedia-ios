import SwiftUI
import XCTest
@testable import WMFComponents
import WMFData

@MainActor
final class WMFSearchResultInterleavedRowViewModelTests: XCTestCase {

    private typealias SearchResult = WMFSearchResultsViewModel.SearchResult
    private typealias RowViewModel = WMFSearchResultInterleavedRowViewModel

    private actor RequestedTitles {
        private(set) var values: [String] = []

        func append(_ title: String) {
            values.append(title)
        }
    }

    private let strings = RowViewModel.LocalizedStrings(
        readInArticleTitle: "Read in article",
        contributorsFormat: "%1$d contributors",
        referencesFormat: "%1$d references",
        lastUpdatedFormat: "Last updated %1$@",
        leadSectionTitle: "Lead",
        feedbackQuestion: "Is this result relevant?",
        thumbsUpAccessibilityLabel: "Yes",
        thumbsDownAccessibilityLabel: "No")

    private let frenchProject = WMFProject.wikipedia(WMFLanguage(languageCode: "fr", languageVariantCode: nil))
    private let lastUpdated = Date(timeIntervalSince1970: 1_790_329_445)

    private func makeResult(title: String = "Chat", description: String? = nil, snippet: String? = nil, sectionTitle: String? = nil, needsSummaryExtract: Bool = false, thumbnailURL: URL? = nil) -> SearchResult {
        SearchResult(
            articleURL: URL(string: "https://fr.wikipedia.org/wiki/\(title)")!,
            pageTitle: title,
            title: title,
            titleHTML: title,
            description: description,
            snippet: snippet,
            sectionTitle: sectionTitle,
            needsSummaryExtract: needsSummaryExtract,
            thumbnailURL: thumbnailURL)
    }

    private func makeViewModel(
        result: SearchResult? = nil,
        showsLastUpdated: Bool = false,
        attribution: WMFSemanticSearchAttribution? = nil,
        requested: RequestedTitles = RequestedTitles(),
        summaryProvider: @escaping WMFSearchResultsViewModel.SummaryProvider = { _, _ in throw URLError(.notConnectedToInternet) },
        thumbnailProvider: @escaping WMFSearchResultsViewModel.ThumbnailProvider = { _ in nil },
        ratingAction: @escaping RowViewModel.RatingAction = { _, _ in true }
    ) -> RowViewModel {
        RowViewModel(
            result: result ?? makeResult(),
            project: frenchProject,
            showsLastUpdatedInPlaceOfReferences: showsLastUpdated,
            attributionProvider: { _, title in
                await requested.append(title)
                guard let attribution else { throw URLError(.notConnectedToInternet) }
                return attribution
            },
            summaryProvider: summaryProvider,
            thumbnailProvider: thumbnailProvider,
            ratingAction: ratingAction,
            localizedStrings: strings)
    }

    // MARK: - Loading

    func testStartsLoadingAndKeepsItsRow() {
        let viewModel = makeViewModel()

        XCTAssertEqual(viewModel.attributionState, .loading)
        XCTAssertTrue(viewModel.showsAttributionRow, "The row keeps its space while the counts load")
        XCTAssertNil(viewModel.contributorsText)
    }

    func testLoadAsksForTheArticleOnceAndKeepsTheCounts() async {
        let requested = RequestedTitles()
        let attribution = WMFSemanticSearchAttribution(contributorCount: 12, referenceCount: 3, lastUpdated: nil)
        let viewModel = makeViewModel(attribution: attribution, requested: requested)

        await viewModel.loadAttribution()
        await viewModel.loadAttribution()

        XCTAssertEqual(viewModel.attributionState, .loaded(attribution))
        let titles = await requested.values
        XCTAssertEqual(titles, ["Chat"], "A loaded card does not ask again")
    }

    func testAFailedRequestEndsLoadingWithNothingToShow() async {
        let viewModel = makeViewModel(attribution: nil)

        await viewModel.loadAttribution()

        XCTAssertEqual(viewModel.attributionState, .loaded(nil))
        XCTAssertFalse(viewModel.showsAttributionRow, "A card without any figure gives its row back")
    }

    // MARK: - Thumbnail

    private let thumbnailURL = URL(string: "https://upload.wikimedia.org/chat.jpg")!

    private func makeImage() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { _ in }
    }

    func testThumbnailLoadsOnceAndIsKept() async {
        let requested = RequestedTitles()
        let image = makeImage()
        let viewModel = makeViewModel(
            result: makeResult(thumbnailURL: thumbnailURL),
            thumbnailProvider: { url in
                await requested.append(url.absoluteString)
                return image
            })
        XCTAssertNil(viewModel.thumbnail)
        XCTAssertFalse(viewModel.hasThumbnailFailed, "A thumbnail that is loading has not failed")

        await viewModel.loadThumbnail()
        await viewModel.loadThumbnail()

        XCTAssertTrue(viewModel.thumbnail === image)
        XCTAssertFalse(viewModel.hasThumbnailFailed)
        let urls = await requested.values
        XCTAssertEqual(urls, [thumbnailURL.absoluteString], "A loaded card does not ask again")
    }

    func testAFailedThumbnailIsKeptAndEndsLoading() async {
        let requested = RequestedTitles()
        let viewModel = makeViewModel(
            result: makeResult(thumbnailURL: thumbnailURL),
            thumbnailProvider: { url in
                await requested.append(url.absoluteString)
                return nil
            })

        await viewModel.loadThumbnail()
        await viewModel.loadThumbnail()

        XCTAssertNil(viewModel.thumbnail)
        XCTAssertTrue(viewModel.hasThumbnailFailed)
        let urls = await requested.values
        XCTAssertEqual(urls.count, 1, "A failed card does not ask again")
    }

    func testAResultWithoutAThumbnailURLAsksForNothing() async {
        let requested = RequestedTitles()
        let viewModel = makeViewModel(
            thumbnailProvider: { url in
                await requested.append(url.absoluteString)
                return nil
            })

        await viewModel.loadThumbnail()

        XCTAssertFalse(viewModel.hasThumbnailFailed)
        let urls = await requested.values
        XCTAssertTrue(urls.isEmpty)
    }

    func testACancelledThumbnailRequestIsNotKept() async {
        let viewModel = makeViewModel(
            result: makeResult(thumbnailURL: thumbnailURL),
            thumbnailProvider: { _ in
                await Task.yield()
                return nil
            })

        let task = Task { await viewModel.loadThumbnail() }
        task.cancel()
        await task.value

        XCTAssertNil(viewModel.thumbnail)
        XCTAssertFalse(viewModel.hasThumbnailFailed, "A card that scrolled away asks again when it comes back")
    }

    func testNoProjectEndsLoadingWithNothingToShow() async {
        let viewModel = RowViewModel(
            result: makeResult(),
            project: nil,
            showsLastUpdatedInPlaceOfReferences: false,
            attributionProvider: { _, _ in throw URLError(.notConnectedToInternet) },
            localizedStrings: strings)

        await viewModel.loadAttribution()

        XCTAssertEqual(viewModel.attributionState, .loaded(nil))
        XCTAssertFalse(viewModel.showsAttributionRow)
    }

    // MARK: - Figures

    func testReferenceWikisShowContributorsAndReferencesOnly() async {
        let attribution = WMFSemanticSearchAttribution(contributorCount: 6337, referenceCount: 266, lastUpdated: lastUpdated)
        let viewModel = makeViewModel(showsLastUpdated: false, attribution: attribution)

        await viewModel.loadAttribution()

        XCTAssertNotNil(viewModel.contributorsText)
        XCTAssertNotNil(viewModel.referencesText)
        XCTAssertNil(viewModel.lastUpdatedText, "The date is never the second figure on these wikis")
    }

    func testLastUpdatedWikisShowContributorsAndTheDateOnly() async {
        let attribution = WMFSemanticSearchAttribution(contributorCount: 243, referenceCount: 464, lastUpdated: lastUpdated)
        let viewModel = makeViewModel(showsLastUpdated: true, attribution: attribution)

        await viewModel.loadAttribution()

        XCTAssertNotNil(viewModel.contributorsText)
        XCTAssertNil(viewModel.referencesText, "The reference count is never shown on these wikis")
        XCTAssertTrue(viewModel.lastUpdatedText?.hasPrefix("Last updated ") == true)
    }

    func testAMissingFigureIsHiddenAndTheOthersStay() async {
        let attribution = WMFSemanticSearchAttribution(contributorCount: 5, referenceCount: nil, lastUpdated: nil)
        let viewModel = makeViewModel(attribution: attribution)

        await viewModel.loadAttribution()

        XCTAssertNotNil(viewModel.contributorsText)
        XCTAssertNil(viewModel.referencesText)
        XCTAssertTrue(viewModel.showsAttributionRow)
    }

    // MARK: - Section

    func testResultsWithoutASectionComeFromTheLeadSection() {
        XCTAssertEqual(makeViewModel(result: makeResult(sectionTitle: nil)).displayedSectionTitle, "Lead")
        XCTAssertEqual(makeViewModel(result: makeResult(sectionTitle: "")).displayedSectionTitle, "Lead")
        XCTAssertEqual(makeViewModel(result: makeResult(sectionTitle: "Vision")).displayedSectionTitle, "Vision")
    }

    func testAnEmptyDescriptionIsNoDescription() {
        XCTAssertNil(makeViewModel(result: makeResult(description: nil)).displayedDescription)
        XCTAssertNil(makeViewModel(result: makeResult(description: "")).displayedDescription)
        XCTAssertNil(makeViewModel(result: makeResult(description: " \n ")).displayedDescription)
        XCTAssertEqual(makeViewModel(result: makeResult(description: "Petit mammifère")).displayedDescription, "Petit mammifère")
    }

    func testOnlyTheFirstLineOfTheDescriptionIsShown() {
        XCTAssertEqual(makeViewModel(result: makeResult(description: "Petit mammifère\nDeuxième ligne")).displayedDescription, "Petit mammifère")
    }

    func testAccessibilityTextSkipsAnEmptyDescription() {
        let viewModel = makeViewModel(result: makeResult(title: "Chat", description: ""))

        XCTAssertEqual(String(viewModel.accessibilityText.characters), "Chat")
    }

    func testTheSectionLineShowsOnlyWithAnExtract() {
        XCTAssertTrue(makeViewModel(result: makeResult(snippet: "Le chat est un félin.")).showsSectionRow)
        XCTAssertTrue(makeViewModel(result: makeResult(snippet: "Le chat est un félin.", sectionTitle: "Vision")).showsSectionRow)
    }

    func testAnEmptyLeadHasNoSectionLine() {
        XCTAssertFalse(makeViewModel(result: makeResult(snippet: nil)).showsSectionRow)
        XCTAssertFalse(makeViewModel(result: makeResult(snippet: "")).showsSectionRow)
        XCTAssertFalse(makeViewModel(result: makeResult(snippet: " \n ")).showsSectionRow)
    }

    func testReadInArticleShowsOnlyWithAnExtract() {
        XCTAssertTrue(makeViewModel(result: makeResult(snippet: "Le chat est un félin.")).showsReadInArticle)
        XCTAssertFalse(makeViewModel(result: makeResult(snippet: nil)).showsReadInArticle)
        XCTAssertFalse(makeViewModel(result: makeResult(snippet: "")).showsReadInArticle)
        XCTAssertFalse(makeViewModel(result: makeResult(snippet: " \n ")).showsReadInArticle)
    }

    // MARK: - Summary extract

    private func summary(extract: String?) -> WMFArticleSummary {
        let json = extract.map { "\"\($0)\"" } ?? "null"
        let data = Data("{\"displaytitle\":\"Chat\",\"extract_html\":\"\",\"extract\":\(json)}".utf8)
        return try! JSONDecoder().decode(WMFArticleSummary.self, from: data)
    }

    func testResultWithoutExtractShowsTheSummaryExtractAsTheLead() async {
        let viewModel = makeViewModel(result: makeResult(needsSummaryExtract: true), summaryProvider: { [self] _, _ in await summary(extract: "Le chat est un félin.") })
        XCTAssertFalse(viewModel.showsSectionRow, "Nothing to show until the summary arrives")

        await viewModel.loadSummaryExtract()

        XCTAssertEqual(viewModel.displayedExtract, "Le chat est un félin.")
        XCTAssertTrue(viewModel.showsSectionRow)
        XCTAssertTrue(viewModel.showsReadInArticle)
        XCTAssertEqual(viewModel.displayedSectionTitle, "Lead")
    }

    func testSpinnerShowsUntilTheSummaryLoads() async {
        let viewModel = makeViewModel(result: makeResult(needsSummaryExtract: true), summaryProvider: { [self] _, _ in await summary(extract: nil) })
        XCTAssertTrue(viewModel.isLoadingExtract)

        await viewModel.loadSummaryExtract()

        XCTAssertFalse(viewModel.isLoadingExtract, "An empty answer ends the spinner")
        XCTAssertFalse(makeViewModel(result: makeResult(snippet: "Le chat.")).isLoadingExtract)
    }

    func testEmptyOrFailedSummaryLeavesTheExtractOut() async {
        let empty = makeViewModel(result: makeResult(needsSummaryExtract: true), summaryProvider: { [self] _, _ in await summary(extract: "  ") })
        await empty.loadSummaryExtract()
        XCTAssertNil(empty.displayedExtract)
        XCTAssertFalse(empty.showsSectionRow)

        let missing = makeViewModel(result: makeResult(needsSummaryExtract: true), summaryProvider: { [self] _, _ in await summary(extract: nil) })
        await missing.loadSummaryExtract()
        XCTAssertFalse(missing.showsReadInArticle)

        let failed = makeViewModel(result: makeResult(needsSummaryExtract: true))
        await failed.loadSummaryExtract()
        XCTAssertNil(failed.displayedExtract)
    }

    func testResultWithASnippetNeverAsksForTheSummary() async {
        let viewModel = makeViewModel(result: makeResult(snippet: "Le chat dort.", sectionTitle: "Vision"), summaryProvider: { _, _ in
            XCTFail("The snippet is shown, so the page summary is not needed")
            throw URLError(.badURL)
        })

        await viewModel.loadSummaryExtract()

        XCTAssertEqual(viewModel.displayedExtract, "Le chat dort.")
        XCTAssertEqual(viewModel.displayedSectionTitle, "Vision")
    }

    // MARK: - VoiceOver

    func testAccessibilityTextReadsTheWholeCardInTheLanguageOfTheWiki() async {
        let attribution = WMFSemanticSearchAttribution(contributorCount: 12, referenceCount: 3, lastUpdated: nil)
        let result = makeResult(title: "Chat", description: "Petit mammifère", snippet: "Le chat est un félin.", sectionTitle: "Vision")
        let viewModel = makeViewModel(result: result, attribution: attribution)
        await viewModel.loadAttribution()

        let text = viewModel.accessibilityText

        XCTAssertEqual(String(text.characters), "Chat, Petit mammifère, Vision, Le chat est un félin., Read in article, 12 contributors, 3 references")
        XCTAssertEqual(text.languageIdentifier, "fr")
    }

    func testTypesettingLanguageIsTheLanguageOfTheWiki() {
        let viewModel = makeViewModel()

        XCTAssertEqual(viewModel.typesettingLanguage, TypesettingLanguage.explicit(Locale.Language(identifier: "fr")))
    }

    func testAccessibilityTextLeavesOutWhatTheCardDoesNotShow() {
        let viewModel = makeViewModel(result: makeResult(title: "Chat"))

        XCTAssertEqual(String(viewModel.accessibilityText.characters), "Chat")
    }

    func testAccessibilityTextOfACardWithoutAnExtractKeepsTheDescription() {
        let viewModel = makeViewModel(result: makeResult(title: "Chat", description: "Petit mammifère"))

        XCTAssertEqual(String(viewModel.accessibilityText.characters), "Chat, Petit mammifère")
    }

    // MARK: - Feedback

    @MainActor
    private final class RatingRecorder {
        var ratings: [WMFSemanticSearchFeedbackViewModel.Rating] = []
    }

    func testRatingIsEmptyUntilTheReaderRates() {
        let viewModel = makeViewModel()

        XCTAssertNil(viewModel.rating)
    }

    func testRatingKeepsTheAnswerAndPassesItOn() {
        let recorder = RatingRecorder()
        let viewModel = makeViewModel(ratingAction: { _, rating in
            recorder.ratings.append(rating)
            return true
        })

        viewModel.rate(.positive)

        XCTAssertEqual(viewModel.rating, .positive)
        XCTAssertEqual(recorder.ratings, [.positive])
    }

    func testRatedCardDoesNotChangeItsAnswer() {
        let recorder = RatingRecorder()
        let viewModel = makeViewModel(ratingAction: { _, rating in
            recorder.ratings.append(rating)
            return true
        })

        viewModel.rate(.negative)
        viewModel.rate(.positive)
        viewModel.rate(.negative)

        XCTAssertEqual(viewModel.rating, .negative)
        XCTAssertEqual(recorder.ratings, [.negative], "A card sends one answer")
    }

    func testCardStaysOpenWhenTheAnswerIsNotSent() {
        let recorder = RatingRecorder()
        let viewModel = makeViewModel(ratingAction: { _, rating in
            recorder.ratings.append(rating)
            return false
        })

        viewModel.rate(.positive)

        XCTAssertNil(viewModel.rating, "A card that cannot send its answer must not show it")
        XCTAssertEqual(recorder.ratings, [.positive])
    }
}
