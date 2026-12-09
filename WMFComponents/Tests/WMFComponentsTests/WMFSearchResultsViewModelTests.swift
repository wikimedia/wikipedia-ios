import SwiftUI
import XCTest
@testable import WMFComponents
import WMFData

@MainActor
final class WMFSearchResultsViewModelTests: XCTestCase {

    private typealias SearchResult = WMFSearchResultsViewModel.SearchResult

    private struct RecordedActions {
        var tapped: [(SearchResult, Int)] = []
        var opened: [(SearchResult, Int)] = []
        var openedInNewTab: [(SearchResult, Int)] = []
        var openedInBackgroundTab: [(SearchResult, Int)] = []
        var openedOnMap: [(SearchResult, Int)] = []
        var savedOrUnsaved: [(SearchResult, Int, WMFSearchResultsViewModel.ActionSource)] = []
        var shared: [(SearchResult, Int, CGRect?, WMFSearchResultsViewModel.ActionSource)] = []
    }

    private actor RequestedTitles {
        private(set) var values: [String] = []

        func append(_ title: String) {
            values.append(title)
        }
    }

    private final class Recorder {
        var actions = RecordedActions()
        var savedURLs: Set<URL> = []
        var interleavedInfoCount = 0
        var loadedSummaryExtracts: [LoadedSummaryExtract] = []
    }

    private struct LoadedSummaryExtract: Equatable {
        let title: String
        let index: Int
        let extract: String
    }

    private let localizedStrings = WMFSearchResultsViewModel.LocalizedStrings(
        openActionTitle: "Open",
        openInNewTabActionTitle: "Open in new tab",
        openInBackgroundTabActionTitle: "Open in background tab",
        saveActionTitle: "Save for later",
        unsaveActionTitle: "Remove from saved",
        shareActionTitle: "Share…",
        viewOnMapActionTitle: "View on a map",
        noResultsMessage: "No results found",
        noInternetConnectionTitle: "No internet connection"
    )

    private func makeResult(_ title: String, titleHTML: String? = nil, isArticle: Bool = true, hasLocation: Bool = false, isSavable: Bool = true, needsSummaryExtract: Bool = false) -> SearchResult {
        let encodedTitle = title.replacingOccurrences(of: " ", with: "_")
        return SearchResult(
            articleURL: URL(string: "https://en.wikipedia.org/wiki/\(encodedTitle)")!,
            pageTitle: title,
            title: title,
            titleHTML: titleHTML ?? title,
            description: nil,
            needsSummaryExtract: needsSummaryExtract,
            thumbnailURL: nil,
            isArticle: isArticle,
            hasLocation: hasLocation,
            isSavable: isSavable)
    }

    private let englishProject = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))

    private func makeViewModel(recorder: Recorder, summaryProvider: @escaping WMFSearchResultsViewModel.SummaryProvider = { _, _ in throw URLError(.notConnectedToInternet) }, attributionProvider: @escaping WMFSearchResultsViewModel.AttributionProvider = { _, _ in throw URLError(.notConnectedToInternet) }) -> WMFSearchResultsViewModel {
        WMFSearchResultsViewModel(
            localizedStrings: localizedStrings,
            noInternetConnectionImage: nil,
            isSavedAction: { recorder.savedURLs.contains($0.articleURL) },
            tapAction: { recorder.actions.tapped.append(($0, $1)) },
            openAction: { recorder.actions.opened.append(($0, $1)) },
            openInNewTabAction: { recorder.actions.openedInNewTab.append(($0, $1)) },
            openInBackgroundTabAction: { recorder.actions.openedInBackgroundTab.append(($0, $1)) },
            openOnMapAction: { recorder.actions.openedOnMap.append(($0, $1)) },
            saveOrUnsaveAction: { recorder.actions.savedOrUnsaved.append(($0, $1, $2)) },
            shareAction: { recorder.actions.shared.append(($0, $1, $2, $3)) },
            summaryExtractLoadedAction: { recorder.loadedSummaryExtracts.append(LoadedSummaryExtract(title: $0.title, index: $1, extract: $2)) },
            summaryProvider: summaryProvider,
            attributionProvider: attributionProvider,
            interleavedInfoAction: { recorder.interleavedInfoCount += 1 })
    }

    // MARK: - State

    func testInterleavedHeaderComesWithTheInterleavedResultsOnly() {
        let recorder = Recorder()
        let viewModel = makeViewModel(recorder: recorder)
        XCTAssertFalse(viewModel.showsInterleavedHeader)

        viewModel.showResults([makeResult("Cat")], searchTerm: "cat", project: englishProject)
        XCTAssertFalse(viewModel.showsInterleavedHeader, "The control list has no header.")

        viewModel.showLoading()
        XCTAssertFalse(viewModel.showsInterleavedHeader)

        viewModel.showResults([makeResult("Cat")], searchTerm: "cat", project: englishProject, rowStyle: .interleaved)
        XCTAssertTrue(viewModel.showsInterleavedHeader)

        viewModel.showInterleavedInfo()
        XCTAssertEqual(recorder.interleavedInfoCount, 1)

        viewModel.showResults([], searchTerm: "zzz", project: englishProject, rowStyle: .interleaved)
        XCTAssertFalse(viewModel.showsInterleavedHeader, "No results, no header.")
    }

    func testShowLoadingClearsTheListAndEveryOutcomeEndsIt() {
        let viewModel = makeViewModel(recorder: Recorder())
        viewModel.showResults([makeResult("Cat")], searchTerm: "cat", project: englishProject)

        viewModel.showLoading()
        XCTAssertTrue(viewModel.isLoading)
        XCTAssertTrue(viewModel.results.isEmpty)
        XCTAssertNil(viewModel.emptyState)

        viewModel.showResults([makeResult("Dog")], searchTerm: "dog", project: englishProject)
        XCTAssertFalse(viewModel.isLoading)

        viewModel.showLoading()
        viewModel.showEmptyState(.noResults)
        XCTAssertFalse(viewModel.isLoading)

        viewModel.showLoading()
        viewModel.reset()
        XCTAssertFalse(viewModel.isLoading)
    }

    func testShowLoadingTakesTheLanguageOfTheSearchThatLoads() {
        let viewModel = makeViewModel(recorder: Recorder())
        viewModel.showResults([makeResult("Cat")], searchTerm: "cat", project: englishProject)
        XCTAssertFalse(viewModel.isRightToLeft)

        viewModel.showLoading(project: .wikipedia(WMFLanguage(languageCode: "ar", languageVariantCode: nil)))

        XCTAssertEqual(viewModel.languageCode, "ar")
        XCTAssertTrue(viewModel.isRightToLeft)

        viewModel.showLoading()
        XCTAssertEqual(viewModel.languageCode, "ar", "A call without a project keeps the language")
    }

    func testInterleavedListKeepsOneRowViewModelPerResultUntilItIsReplaced() {
        let viewModel = makeViewModel(recorder: Recorder())
        let cat = makeResult("Cat")
        viewModel.showResults([cat, makeResult("Dog")], searchTerm: "c", project: englishProject, rowStyle: .interleaved)

        let first = viewModel.interleavedRowViewModel(for: cat)
        XCTAssertTrue(first === viewModel.interleavedRowViewModel(for: cat), "A card that scrolls away and back keeps its counts")

        viewModel.showResults([cat], searchTerm: "ca", project: englishProject, rowStyle: .interleaved)
        XCTAssertFalse(first === viewModel.interleavedRowViewModel(for: cat), "A new list starts with new cards")
    }

    func testSummaryExtractStateFollowsTheCardOfTheResult() async {
        let viewModel = makeViewModel(recorder: Recorder(), summaryProvider: { _, title in
            guard title == "Cat" else { throw URLError(.notConnectedToInternet) }
            return WMFArticleSummary(displayTitle: title, description: nil, extractHtml: "", thumbnailURL: nil, extract: " The cat is a small mammal. ")
        })
        let cat = makeResult("Cat", needsSummaryExtract: true)
        let dog = makeResult("Dog", needsSummaryExtract: true)
        viewModel.showResults([cat, dog], searchTerm: "c", project: englishProject, rowStyle: .interleaved)
        XCTAssertEqual(viewModel.summaryExtractState(for: cat), .loading)

        await viewModel.interleavedRowViewModel(for: cat).loadSummaryExtract()
        XCTAssertEqual(viewModel.summaryExtractState(for: cat), .loaded("The cat is a small mammal."))
        XCTAssertEqual(viewModel.summaryExtractState(for: dog), .loading)

        await viewModel.interleavedRowViewModel(for: dog).loadSummaryExtract()
        XCTAssertEqual(viewModel.summaryExtractState(for: dog), .loaded(nil), "A summary that fails is an answer with no extract")

        viewModel.showResults([cat], searchTerm: "ca", project: englishProject, rowStyle: .interleaved)
        XCTAssertEqual(viewModel.summaryExtractState(for: cat), .loading, "A new list starts with new cards")
        XCTAssertEqual(viewModel.summaryExtractState(for: dog), .loading, "A result with no card has no answer")
    }

    func testSummaryExtractIsPassedOnOneTimeForEachCardOfTheList() async {
        let recorder = Recorder()
        let viewModel = makeViewModel(recorder: recorder, summaryProvider: { _, title in
            guard title != "Bird" else { throw URLError(.notConnectedToInternet) }
            return WMFArticleSummary(displayTitle: title, description: nil, extractHtml: "", thumbnailURL: nil, extract: "The \(title.lowercased()) is an animal.")
        })
        let bird = makeResult("Bird", needsSummaryExtract: true)
        let cat = makeResult("Cat", needsSummaryExtract: true)
        let dog = makeResult("Dog", needsSummaryExtract: true)
        viewModel.showResults([bird, cat, dog], searchTerm: "c", project: englishProject, rowStyle: .interleaved)

        await viewModel.interleavedRowViewModel(for: cat).loadSummaryExtract()
        await viewModel.interleavedRowViewModel(for: cat).loadSummaryExtract()
        await viewModel.interleavedRowViewModel(for: bird).loadSummaryExtract()

        XCTAssertEqual(recorder.loadedSummaryExtracts, [LoadedSummaryExtract(title: "Cat", index: 1, extract: "The cat is an animal.")], "A summary with no extract passes nothing")

        let cardOfTheFirstList = viewModel.interleavedRowViewModel(for: dog)
        viewModel.showResults([dog], searchTerm: "do", project: englishProject, rowStyle: .interleaved)
        await cardOfTheFirstList.loadSummaryExtract()
        XCTAssertEqual(recorder.loadedSummaryExtracts.count, 1, "A card of a list that is not on screen passes nothing")

        await viewModel.interleavedRowViewModel(for: dog).loadSummaryExtract()
        XCTAssertEqual(recorder.loadedSummaryExtracts.last, LoadedSummaryExtract(title: "Dog", index: 0, extract: "The dog is an animal."))
        XCTAssertEqual(recorder.loadedSummaryExtracts.count, 2)
    }

    func testResetDropsTheRowViewModels() {
        let viewModel = makeViewModel(recorder: Recorder())
        let cat = makeResult("Cat")
        viewModel.showResults([cat], searchTerm: "c", project: englishProject, rowStyle: .interleaved)
        let first = viewModel.interleavedRowViewModel(for: cat)

        viewModel.reset()

        XCTAssertFalse(first === viewModel.interleavedRowViewModel(for: cat))
    }

    func testRowStyleIsStandardUnlessAskedForAndResetsWithTheList() {
        let viewModel = makeViewModel(recorder: Recorder())
        viewModel.showResults([makeResult("Cat")], searchTerm: "cat", project: englishProject)
        XCTAssertEqual(viewModel.rowStyle, .standard)

        viewModel.showResults([makeResult("Cat")], searchTerm: "cat", project: englishProject, rowStyle: .interleaved)
        XCTAssertEqual(viewModel.rowStyle, .interleaved)

        viewModel.reset()
        XCTAssertEqual(viewModel.rowStyle, .standard)
    }

    func testShowResultsPopulatesResultsAndClearsEmptyState() {
        let recorder = Recorder()
        let viewModel = makeViewModel(recorder: recorder)
        viewModel.showEmptyState(.noInternetConnection)

        viewModel.showResults([makeResult("Cat"), makeResult("Dog")], searchTerm: "ca", project: englishProject)

        XCTAssertEqual(viewModel.results.map(\.title), ["Cat", "Dog"])
        XCTAssertEqual(viewModel.searchTerm, "ca")
        XCTAssertNil(viewModel.emptyState)
        XCTAssertFalse(viewModel.isRightToLeft)
    }

    func testShowResultsWithNoResultsShowsNoResultsState() {
        let viewModel = makeViewModel(recorder: Recorder())

        viewModel.showResults([], searchTerm: "zzz", project: WMFProject.wikipedia(WMFLanguage(languageCode: "ar", languageVariantCode: nil)))

        XCTAssertTrue(viewModel.results.isEmpty)
        XCTAssertEqual(viewModel.emptyState, .noResults)
        XCTAssertTrue(viewModel.isRightToLeft)
    }

    func testShowEmptyStateClearsResults() {
        let viewModel = makeViewModel(recorder: Recorder())
        viewModel.showResults([makeResult("Cat")], searchTerm: "cat", project: englishProject)

        viewModel.showEmptyState(.noInternetConnection)

        XCTAssertTrue(viewModel.results.isEmpty)
        XCTAssertEqual(viewModel.emptyState, .noInternetConnection)
    }

    func testEntryPointSurvivesResetUntilItIsHidden() {
        let viewModel = makeViewModel(recorder: Recorder())
        let semanticSearchEntryPointViewModel = WMFSemanticSearchEntryPointViewModel(
            query: "cat",
            languageCode: "en",
            showsTryItNow: true,
            tapAction: { _ in },
            infoAction: { _ in },
            hideAction: { _ in })
        viewModel.showResults([makeResult("Cat")], searchTerm: "cat", project: englishProject)

        viewModel.showSemanticSearchEntryPoint(semanticSearchEntryPointViewModel)
        XCTAssertTrue(viewModel.semanticSearchEntryPointViewModel === semanticSearchEntryPointViewModel)

        viewModel.hideSemanticSearchEntryPoint()
        XCTAssertNil(viewModel.semanticSearchEntryPointViewModel)

        viewModel.showSemanticSearchEntryPoint(semanticSearchEntryPointViewModel)
        viewModel.reset()
        XCTAssertTrue(viewModel.semanticSearchEntryPointViewModel === semanticSearchEntryPointViewModel)
    }

    func testAccessibilityFocusTargetsTheEntryPointThenTheFirstResult() {
        let viewModel = makeViewModel(recorder: Recorder())

        viewModel.requestAccessibilityFocusOnFirstElement()
        XCTAssertEqual(viewModel.accessibilityFocusRequestID, 0)
        XCTAssertNil(viewModel.firstAccessibilityElementID)

        let cat = makeResult("Cat")
        viewModel.showResults([cat, makeResult("Dog")], searchTerm: "c", project: englishProject)
        XCTAssertEqual(viewModel.accessibilityFocusRequestID, 1, "a request made before the results arrive is fulfilled when they do")
        XCTAssertEqual(viewModel.firstAccessibilityElementID, cat.id)

        viewModel.showResults([cat], searchTerm: "ca", project: englishProject)
        XCTAssertEqual(viewModel.accessibilityFocusRequestID, 1, "results without a pending request do not move the focus")

        viewModel.requestAccessibilityFocusOnFirstElement()
        XCTAssertEqual(viewModel.accessibilityFocusRequestID, 2)

        let semanticSearchEntryPointViewModel = WMFSemanticSearchEntryPointViewModel(
            query: "c",
            languageCode: "en",
            showsTryItNow: false,
            tapAction: { _ in },
            infoAction: { _ in },
            hideAction: { _ in })
        viewModel.showSemanticSearchEntryPoint(semanticSearchEntryPointViewModel)
        viewModel.requestAccessibilityFocusOnFirstElement()
        XCTAssertEqual(viewModel.accessibilityFocusRequestID, 3)
        XCTAssertEqual(viewModel.firstAccessibilityElementID, WMFSearchResultsViewModel.semanticSearchEntryPointAccessibilityID)
    }

    func testEntryPointReplacesTheNoResultsStateButNotTheNoInternetState() {
        let viewModel = makeViewModel(recorder: Recorder())
        let semanticSearchEntryPointViewModel = WMFSemanticSearchEntryPointViewModel(
            query: "zzqx",
            languageCode: "fr",
            showsTryItNow: true,
            tapAction: { _ in },
            infoAction: { _ in },
            hideAction: { _ in })

        viewModel.showResults([], searchTerm: "zzqx", project: englishProject)
        XCTAssertEqual(viewModel.emptyState, .noResults)
        XCTAssertFalse(viewModel.showsSemanticSearchEntryPointInsteadOfEmptyState)

        viewModel.showSemanticSearchEntryPoint(semanticSearchEntryPointViewModel)
        XCTAssertTrue(viewModel.showsSemanticSearchEntryPointInsteadOfEmptyState)
        XCTAssertEqual(viewModel.firstAccessibilityElementID, WMFSearchResultsViewModel.semanticSearchEntryPointAccessibilityID)

        viewModel.showEmptyState(.noInternetConnection)
        XCTAssertFalse(viewModel.showsSemanticSearchEntryPointInsteadOfEmptyState)
    }

    func testResetClearsEverything() {
        let viewModel = makeViewModel(recorder: Recorder())
        viewModel.showResults([makeResult("Cat")], searchTerm: "cat", project: englishProject)

        viewModel.reset()

        XCTAssertTrue(viewModel.results.isEmpty)
        XCTAssertNil(viewModel.searchTerm)
        XCTAssertNil(viewModel.emptyState)
    }

    // MARK: - Saved state

    func testShowResultsReadsSavedStateFromClosure() {
        let recorder = Recorder()
        let cat = makeResult("Cat")
        recorder.savedURLs = [cat.articleURL]
        let viewModel = makeViewModel(recorder: recorder)

        viewModel.showResults([cat, makeResult("Dog")], searchTerm: nil, project: englishProject)

        XCTAssertEqual(viewModel.results.map(\.isSaved), [true, false])
    }

    func testRefreshSavedStatesUpdatesChangedRows() {
        let recorder = Recorder()
        let cat = makeResult("Cat")
        let dog = makeResult("Dog")
        let viewModel = makeViewModel(recorder: recorder)
        viewModel.showResults([cat, dog], searchTerm: nil, project: englishProject)

        recorder.savedURLs = [dog.articleURL]
        viewModel.refreshSavedStates()

        XCTAssertEqual(viewModel.results.map(\.isSaved), [false, true])
    }

    // MARK: - Actions carry the row position

    func testActionsForwardResultAndPosition() {
        let recorder = Recorder()
        let viewModel = makeViewModel(recorder: recorder)
        let dog = makeResult("Dog")
        viewModel.showResults([makeResult("Cat"), dog], searchTerm: nil, project: englishProject)
        viewModel.geometryFrames[dog.id] = CGRect(x: 0, y: 60, width: 320, height: 60)

        viewModel.tap(dog)
        viewModel.open(dog)
        viewModel.openInNewTab(dog)
        viewModel.openInBackgroundTab(dog)
        viewModel.openOnMap(dog)
        viewModel.saveOrUnsave(dog, source: .contextMenu)
        viewModel.share(dog, source: .swipe)

        XCTAssertEqual(recorder.actions.tapped.map(\.1), [1])
        XCTAssertEqual(recorder.actions.tapped.first?.0.title, "Dog")
        XCTAssertEqual(recorder.actions.opened.map(\.1), [1])
        XCTAssertEqual(recorder.actions.openedInNewTab.map(\.1), [1])
        XCTAssertEqual(recorder.actions.openedInBackgroundTab.map(\.1), [1])
        XCTAssertEqual(recorder.actions.openedOnMap.map(\.1), [1])
        XCTAssertEqual(recorder.actions.savedOrUnsaved.map(\.1), [1])
        XCTAssertEqual(recorder.actions.savedOrUnsaved.first?.2, .contextMenu)
        XCTAssertEqual(recorder.actions.shared.map(\.1), [1])
        XCTAssertEqual(recorder.actions.shared.first?.2, CGRect(x: 0, y: 60, width: 320, height: 60))
        XCTAssertEqual(recorder.actions.shared.first?.3, .swipe)
    }

    func testActionsIgnoreResultsNoLongerDisplayed() {
        let recorder = Recorder()
        let viewModel = makeViewModel(recorder: recorder)
        let cat = makeResult("Cat")
        viewModel.showResults([cat], searchTerm: nil, project: englishProject)
        viewModel.reset()

        viewModel.tap(cat)
        viewModel.share(cat, source: .swipe)

        XCTAssertTrue(recorder.actions.tapped.isEmpty)
        XCTAssertTrue(recorder.actions.shared.isEmpty)
    }

    // MARK: - Description

    func testDisplayedDescriptionKeepsOnlyTheFirstLine() {
        let redirected = SearchResult(
            articleURL: URL(string: "https://en.wikipedia.org/wiki/The_Subdudes")!,
            pageTitle: "The Subdudes",
            title: "The Subdudes",
            titleHTML: "The Subdudes",
            description: "Redirected from: Tim Cook (musician)\nAmerican band",
            thumbnailURL: nil)
        let plain = makeResult("Cat")

        XCTAssertEqual(redirected.displayedDescription, "Redirected from: Tim Cook (musician)")
        XCTAssertEqual(redirected.description, "Redirected from: Tim Cook (musician)\nAmerican band")
        XCTAssertNil(plain.displayedDescription)
    }

    // MARK: - Preview

    private var catResult: SearchResult {
        SearchResult(
            articleURL: URL(string: "https://en.wikipedia.org/wiki/Cat")!,
            pageTitle: "Cat",
            title: "Cat",
            titleHTML: "<i>Cat</i>",
            description: "Redirected from: Felis\nSmall domesticated animal",
            thumbnailURL: URL(string: "https://upload.wikimedia.org/cat-120.jpg"))
    }

    func testPreviewUsesTheSummaryWhenItLoads() async {
        let summary = WMFArticleSummary(displayTitle: "Cat", description: "Small domesticated carnivorous mammal", extractHtml: "", thumbnailURL: URL(string: "https://upload.wikimedia.org/cat-320.jpg"), extract: "The cat is a small domesticated carnivorous mammal.")
        let requestedTitles = RequestedTitles()
        let viewModel = makeViewModel(recorder: Recorder(), summaryProvider: { _, title in
            await requestedTitles.append(title)
            return summary
        })
        let displayedCat = SearchResult(articleURL: catResult.articleURL, pageTitle: "Cat", title: "cat", titleHTML: "<i>cat</i>", description: catResult.description, thumbnailURL: catResult.thumbnailURL)
        viewModel.showResults([displayedCat], searchTerm: nil, project: englishProject)

        let preview = await viewModel.loadPreviewViewModel(for: viewModel.results[0])

        let titles = await requestedTitles.values
        XCTAssertEqual(titles, ["Cat"])
        XCTAssertEqual(preview.url, catResult.articleURL)
        XCTAssertEqual(preview.titleHtml, "cat")
        XCTAssertEqual(preview.description, "Small domesticated carnivorous mammal")
        XCTAssertEqual(preview.imageURL?.absoluteString, "https://upload.wikimedia.org/cat-320.jpg")
        XCTAssertEqual(preview.snippet, "The cat is a small domesticated carnivorous mammal.")
    }

    func testPreviewFallsBackToTheRowDataWhenTheSummaryFails() async {
        let viewModel = makeViewModel(recorder: Recorder())
        viewModel.showResults([catResult], searchTerm: nil, project: englishProject)

        let preview = await viewModel.loadPreviewViewModel(for: viewModel.results[0])

        XCTAssertEqual(preview.titleHtml, "Cat")
        XCTAssertEqual(preview.description, "Redirected from: Felis")
        XCTAssertEqual(preview.imageURL?.absoluteString, "https://upload.wikimedia.org/cat-120.jpg")
        XCTAssertNil(preview.snippet)
    }

    // MARK: - Face crop

    func testSquareCropRectCentersOnTheFace() {
        let rect = UIImage.squareCropRect(imageSize: CGSize(width: 120, height: 200), faceUnitRect: CGRect(x: 0.3, y: 0.4, width: 0.4, height: 0.2))

        XCTAssertEqual(rect, CGRect(x: 0, y: 40, width: 120, height: 120))
    }

    func testSquareCropRectClampsToTheImageEdges() {
        let top = UIImage.squareCropRect(imageSize: CGSize(width: 120, height: 200), faceUnitRect: CGRect(x: 0.3, y: 0.0, width: 0.4, height: 0.2))
        let bottom = UIImage.squareCropRect(imageSize: CGSize(width: 120, height: 200), faceUnitRect: CGRect(x: 0.3, y: 0.8, width: 0.4, height: 0.2))
        let landscape = UIImage.squareCropRect(imageSize: CGSize(width: 300, height: 100), faceUnitRect: CGRect(x: 0.9, y: 0.2, width: 0.1, height: 0.5))

        XCTAssertEqual(top, CGRect(x: 0, y: 0, width: 120, height: 120))
        XCTAssertEqual(bottom, CGRect(x: 0, y: 80, width: 120, height: 120))
        XCTAssertEqual(landscape, CGRect(x: 200, y: 0, width: 100, height: 100))
    }

    // MARK: - Title

    private var titleStyles: HtmlUtils.Styles {
        HtmlUtils.Styles(
            font: WMFFont.for(.callout),
            boldFont: WMFFont.for(.boldCallout),
            italicsFont: WMFFont.for(.italicCallout),
            boldItalicsFont: WMFFont.for(.boldItalicCallout),
            color: .black,
            linkColor: .blue,
            lineSpacing: 1)
    }

    func testAttributedTitleBoldsSearchTermCaseInsensitively() {
        let viewModel = makeViewModel(recorder: Recorder())
        let result = makeResult("Communication studies")
        viewModel.showResults([result], searchTerm: "COMMUNI", project: englishProject)
        let boldFont = WMFFont.for(.boldCallout)

        let attributedTitle = viewModel.attributedTitle(for: result, styles: titleStyles, boldFont: boldFont)

        XCTAssertEqual(String(attributedTitle.characters), "Communication studies")
        let boldRange = attributedTitle.range(of: "Communi")!
        XCTAssertEqual(attributedTitle[boldRange].font, boldFont)
        let plainRange = attributedTitle.range(of: "studies")!
        XCTAssertEqual(attributedTitle[plainRange].font, titleStyles.font)
    }

    func testAttributedTitleStripsHTMLBeforeBolding() {
        let viewModel = makeViewModel(recorder: Recorder())
        let result = makeResult("Felis catus", titleHTML: "<i>Felis</i> catus")
        viewModel.showResults([result], searchTerm: "felis", project: englishProject)

        let attributedTitle = viewModel.attributedTitle(for: result, styles: titleStyles, boldFont: WMFFont.for(.boldCallout))

        XCTAssertEqual(String(attributedTitle.characters), "Felis catus")
        XCTAssertNotNil(attributedTitle.range(of: "Felis"))
    }

    func testAttributedTitleWithoutSearchTermKeepsRegularFont() {
        let viewModel = makeViewModel(recorder: Recorder())
        let result = makeResult("Cat")
        viewModel.showResults([result], searchTerm: nil, project: englishProject)

        let attributedTitle = viewModel.attributedTitle(for: result, styles: titleStyles, boldFont: WMFFont.for(.boldCallout))

        XCTAssertEqual(attributedTitle.runs.count, 1)
        XCTAssertEqual(attributedTitle.font, titleStyles.font)
    }

    func testAccessibilityTextCarriesTheProjectLanguage() {
        let viewModel = makeViewModel(recorder: Recorder())
        let result = makeResult("Gato")
        viewModel.showResults([result], searchTerm: nil, project: WMFProject.wikipedia(WMFLanguage(languageCode: "pt", languageVariantCode: nil)))

        let attributedTitle = viewModel.attributedTitle(for: result, styles: titleStyles, boldFont: WMFFont.for(.boldCallout))
        let accessibilityDescription = viewModel.accessibilityText("Mamífero carnívoro")

        XCTAssertEqual(attributedTitle.languageIdentifier, "pt")
        XCTAssertEqual(accessibilityDescription.languageIdentifier, "pt")
        XCTAssertEqual(String(accessibilityDescription.characters), "Mamífero carnívoro")
    }

    func testTypesettingLanguageIsTheProjectLanguage() {
        let viewModel = makeViewModel(recorder: Recorder())
        XCTAssertEqual(viewModel.typesettingLanguage, TypesettingLanguage.automatic)

        viewModel.showResults([makeResult("猫")], searchTerm: nil, project: WMFProject.wikipedia(WMFLanguage(languageCode: "ja", languageVariantCode: nil)))

        XCTAssertEqual(viewModel.typesettingLanguage, TypesettingLanguage.explicit(Locale.Language(identifier: "ja")))
    }
}
