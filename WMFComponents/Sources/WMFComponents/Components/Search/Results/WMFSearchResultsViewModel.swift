import SwiftUI
import WMFData
import WMFNativeLocalizations

@MainActor
public final class WMFSearchResultsViewModel: ObservableObject {

    public struct LocalizedStrings {
        let openActionTitle: String
        let openInNewTabActionTitle: String
        let openInBackgroundTabActionTitle: String
        let saveActionTitle: String
        let unsaveActionTitle: String
        let shareActionTitle: String
        let viewOnMapActionTitle: String
        let noResultsMessage: String
        let noInternetConnectionTitle: String

        public init(
            openActionTitle: String,
            openInNewTabActionTitle: String,
            openInBackgroundTabActionTitle: String,
            saveActionTitle: String,
            unsaveActionTitle: String,
            shareActionTitle: String,
            viewOnMapActionTitle: String,
            noResultsMessage: String,
            noInternetConnectionTitle: String
        ) {
            self.openActionTitle = openActionTitle
            self.openInNewTabActionTitle = openInNewTabActionTitle
            self.openInBackgroundTabActionTitle = openInBackgroundTabActionTitle
            self.saveActionTitle = saveActionTitle
            self.unsaveActionTitle = unsaveActionTitle
            self.shareActionTitle = shareActionTitle
            self.viewOnMapActionTitle = viewOnMapActionTitle
            self.noResultsMessage = noResultsMessage
            self.noInternetConnectionTitle = noInternetConnectionTitle
        }
    }

    public struct SearchResult: Identifiable, Equatable, Sendable {
        public let articleURL: URL
        public let pageTitle: String
        public let title: String
        public let titleHTML: String
        public let description: String?
        /// The snippet of a semantic search result, as plain text. Nil for a lexical result, which has none and shows the extract of the page summary instead, and for a semantic result with no snippet.
        public let snippet: String?
        /// The section the snippet comes from. Nil when the snippet is from the lead section, and for a lexical result.
        public let sectionTitle: String?
        /// True for a lexical result of the interleaved list: its search gives no snippet, so the card asks for the page summary and shows its extract, under the label Lead. A semantic result is false, and has no extract if it has no snippet.
        public let needsSummaryExtract: Bool
        public let thumbnailURL: URL?
        public let isArticle: Bool
        public let hasLocation: Bool
        public let isSavable: Bool
        public var isSaved: Bool
        /// Developer label of the semantic search interleaved experiment: which request gave the result. Nil unless the developer setting is on.
        public var sourceBadge: String?

        public var id: String {
            articleURL.absoluteString
        }

        var displayedDescription: String? {
            description?.components(separatedBy: "\n").first
        }

        public init(
            articleURL: URL,
            pageTitle: String,
            title: String,
            titleHTML: String,
            description: String?,
            snippet: String? = nil,
            sectionTitle: String? = nil,
            needsSummaryExtract: Bool = false,
            thumbnailURL: URL?,
            isArticle: Bool = true,
            hasLocation: Bool = false,
            isSavable: Bool = true,
            isSaved: Bool = false,
            sourceBadge: String? = nil
        ) {
            self.articleURL = articleURL
            self.pageTitle = pageTitle
            self.title = title
            self.titleHTML = titleHTML
            self.description = description
            self.snippet = snippet
            self.sectionTitle = sectionTitle
            self.needsSummaryExtract = needsSummaryExtract
            self.thumbnailURL = thumbnailURL
            self.isArticle = isArticle
            self.hasLocation = hasLocation
            self.isSavable = isSavable
            self.isSaved = isSaved
            self.sourceBadge = sourceBadge
        }
    }

    public enum EmptyState: Equatable, Sendable {
        case noResults
        case noInternetConnection
    }

    public enum ActionSource: Sendable {
        case swipe
        case contextMenu
    }

    public typealias ResultAction = @MainActor @Sendable (SearchResult, Int) -> Void
    public typealias SaveAction = @MainActor @Sendable (SearchResult, Int, ActionSource) -> Void
    public typealias ShareAction = @MainActor @Sendable (SearchResult, Int, CGRect?, ActionSource) -> Void
    public typealias IsSavedAction = @MainActor @Sendable (SearchResult) -> Bool
    /// The reader rated a result of the interleaved list. The index is the position of the result in the list.
    /// Returns true when the answer is sent. When it returns false, the card does not take the answer.
    public typealias RatingAction = @MainActor @Sendable (SearchResult, Int, WMFSemanticSearchFeedbackViewModel.Rating) -> Bool
    public typealias SummaryProvider = @Sendable (WMFProject, String) async throws -> WMFArticleSummary
    /// Loads the thumbnail at a URL, cropped for the card. Nil when the image cannot be loaded.
    typealias ThumbnailProvider = @MainActor @Sendable (URL) async -> UIImage?
    public typealias AttributionProvider = @Sendable (WMFProject, String) async throws -> WMFSemanticSearchAttribution
    public typealias InfoAction = @MainActor @Sendable () -> Void
    /// The page summary of the card of a lexical result answered with an extract. The values are the result,
    /// its index in the list and the extract.
    public typealias SummaryExtractLoadedAction = @MainActor @Sendable (SearchResult, Int, String) -> Void

    /// How the list draws its results. The semantic search interleaved treatment uses its own rows.
    public enum RowStyle: Equatable, Sendable {
        case standard
        case interleaved
    }

    @Published private(set) var results: [SearchResult] = []
    @Published private(set) var searchTerm: String?
    @Published private(set) var emptyState: EmptyState?
    @Published private(set) var project: WMFProject?
    @Published private(set) var rowStyle: RowStyle = .standard
    /// Placeholder cards stand in for the list. Only the semantic search interleaved treatment sets it, because
    /// it waits for two requests before it shows anything.
    @Published public private(set) var isLoading = false
    /// The view model of each card of the interleaved list, by result. The list keeps them, so a card that
    /// scrolls away and back neither asks for its counts again nor changes size. Not published: a card
    /// observes its own, so one that loads redraws that card only.
    private var interleavedRowViewModels: [String: WMFSearchResultInterleavedRowViewModel] = [:]
    @Published private(set) var isRightToLeft: Bool = false
    @Published public private(set) var semanticSearchEntryPointViewModel: WMFSemanticSearchEntryPointViewModel?
    @Published private(set) var accessibilityFocusRequestID = 0
    private var hasPendingAccessibilityFocusRequest = false

    static let semanticSearchEntryPointAccessibilityID = "semantic-search-entry-point"
    @Published public var topPadding: CGFloat = 0
    @Published public var horizontalPadding: CGFloat = 16

    let localizedStrings: LocalizedStrings
    let noInternetConnectionImage: UIImage?
    var geometryFrames: [String: CGRect] = [:]

    private let isSavedAction: IsSavedAction
    private let tapAction: ResultAction
    private let openAction: ResultAction
    private let openInNewTabAction: ResultAction
    private let openInBackgroundTabAction: ResultAction
    private let openOnMapAction: ResultAction
    private let saveOrUnsaveAction: SaveAction
    private let shareAction: ShareAction
    private let ratingAction: RatingAction
    private let summaryExtractLoadedAction: SummaryExtractLoadedAction
    private let summaryProvider: SummaryProvider
    private let attributionProvider: AttributionProvider
    private let interleavedInfoAction: InfoAction?

    public init(
        localizedStrings: LocalizedStrings,
        noInternetConnectionImage: UIImage?,
        isSavedAction: @escaping IsSavedAction,
        tapAction: @escaping ResultAction,
        openAction: @escaping ResultAction,
        openInNewTabAction: @escaping ResultAction,
        openInBackgroundTabAction: @escaping ResultAction,
        openOnMapAction: @escaping ResultAction,
        saveOrUnsaveAction: @escaping SaveAction,
        shareAction: @escaping ShareAction,
        ratingAction: @escaping RatingAction = { _, _, _ in true },
        summaryExtractLoadedAction: @escaping SummaryExtractLoadedAction = { _, _, _ in },
        summaryProvider: SummaryProvider? = nil,
        attributionProvider: AttributionProvider? = nil,
        interleavedInfoAction: InfoAction? = nil
    ) {
        self.localizedStrings = localizedStrings
        self.noInternetConnectionImage = noInternetConnectionImage
        self.isSavedAction = isSavedAction
        self.tapAction = tapAction
        self.openAction = openAction
        self.openInNewTabAction = openInNewTabAction
        self.openInBackgroundTabAction = openInBackgroundTabAction
        self.openOnMapAction = openOnMapAction
        self.saveOrUnsaveAction = saveOrUnsaveAction
        self.shareAction = shareAction
        self.ratingAction = ratingAction
        self.summaryExtractLoadedAction = summaryExtractLoadedAction
        self.interleavedInfoAction = interleavedInfoAction
        self.summaryProvider = summaryProvider ?? { project, title in
            try await WMFArticleSummaryDataController.shared.fetchArticleSummary(project: project, title: title)
        }
        self.attributionProvider = attributionProvider ?? { project, title in
            try await WMFSemanticSearchDataController.shared.fetchAttribution(title: title, project: project)
        }
    }

    // MARK: - Public

    public func showResults(_ newResults: [SearchResult], searchTerm: String?, project: WMFProject?, rowStyle: RowStyle = .standard) {
        self.searchTerm = searchTerm
        self.project = project
        self.rowStyle = rowStyle
        isLoading = false
        isRightToLeft = project?.isRTL ?? false
        results = newResults.map { result in
            var result = result
            result.isSaved = isSavedAction(result)
            return result
        }
        emptyState = results.isEmpty ? .noResults : nil
        interleavedRowViewModels = rowStyle == .interleaved ? makeInterleavedRowViewModels(for: results) : [:]
        fulfillPendingAccessibilityFocusRequest()
    }

    /// Replaces the list with placeholders until `showResults` or `showEmptyState` is called.
    /// - Parameter project: The project being searched, so the language of the placeholders and the header above them follows the search that is loading.
    public func showLoading(project: WMFProject? = nil) {
        if let project {
            self.project = project
            isRightToLeft = project.isRTL
        }
        results = []
        interleavedRowViewModels = [:]
        emptyState = nil
        isLoading = true
    }

    public func showEmptyState(_ state: EmptyState) {
        isLoading = false
        results = []
        interleavedRowViewModels = [:]
        emptyState = state
        hasPendingAccessibilityFocusRequest = false
    }

    public func reset() {
        results = []
        searchTerm = nil
        emptyState = nil
        rowStyle = .standard
        isLoading = false
        interleavedRowViewModels = [:]
    }

    public func showSemanticSearchEntryPoint(_ viewModel: WMFSemanticSearchEntryPointViewModel) {
        semanticSearchEntryPointViewModel = viewModel
        fulfillPendingAccessibilityFocusRequest()
    }

    public func hideSemanticSearchEntryPoint() {
        semanticSearchEntryPointViewModel = nil
    }

    /// A search with no lexical results still offers the semantic search entry point, so the list
    /// shows the card alone instead of the no results message.
    var showsSemanticSearchEntryPointInsteadOfEmptyState: Bool {
        emptyState == .noResults && semanticSearchEntryPointViewModel != nil
    }

    /// The interleaved list starts with a row that says the results are an experiment. It comes with
    /// the results, so it does not move them after they render.
    var showsInterleavedHeader: Bool {
        rowStyle == .interleaved && !results.isEmpty && interleavedInfoAction != nil
    }

    /// The same row shows while the first results load, so it does not appear after them. Only the interleaved treatment shows a loading state.
    var showsInterleavedHeaderWhileLoading: Bool {
        isLoading && interleavedInfoAction != nil
    }

    var betaLabel: String {
        CommonStrings.betaLabel(languageCode: languageCode)
    }

    var interleavedInfoAccessibilityLabel: String {
        WMFLocalizedString("search-interleaved-results-info-accessibility-label", languageCode: languageCode, value: "About these results", comment: "Accessibility label of the info button above the search results that can include passages from inside articles. The button opens a sheet that explains the experiment.")
    }

    /// What VoiceOver says for the placeholder cards that stand in for the list while its first requests are out.
    var loadingAccessibilityLabel: String {
        CommonStrings.loadingAccessibilityLabel(languageCode: languageCode)
    }

    func showInterleavedInfo() {
        interleavedInfoAction?()
    }

    var firstAccessibilityElementID: String? {
        semanticSearchEntryPointViewModel != nil ? Self.semanticSearchEntryPointAccessibilityID : results.first?.id
    }

    /// Moves VoiceOver to the first element of the list on the next layout pass. Used when the
    /// keyboard goes away, so the reader lands on the first result instead of the one closest to the
    /// search field.
    public func requestAccessibilityFocusOnFirstElement() {
        guard firstAccessibilityElementID != nil else {
            hasPendingAccessibilityFocusRequest = true
            return
        }
        hasPendingAccessibilityFocusRequest = false
        accessibilityFocusRequestID += 1
    }

    private func fulfillPendingAccessibilityFocusRequest() {
        guard hasPendingAccessibilityFocusRequest, firstAccessibilityElementID != nil else { return }
        hasPendingAccessibilityFocusRequest = false
        accessibilityFocusRequestID += 1
    }

    public func refreshSavedStates() {
        var didChange = false
        let refreshedResults = results.map { result in
            var result = result
            let isSaved = isSavedAction(result)
            if result.isSaved != isSaved {
                result.isSaved = isSaved
                didChange = true
            }
            return result
        }
        if didChange {
            results = refreshedResults
        }
    }

    // MARK: - Internal

    var languageCode: String? {
        guard case .wikipedia(let language) = project else { return nil }
        return language.languageCode
    }

    /// The language of the wiki, for line breaks, truncation and spacing. Without it, the text follows the rules
    /// of the device language.
    var typesettingLanguage: TypesettingLanguage {
        TypesettingLanguage.forLanguageCode(languageCode)
    }

    func accessibilityText(_ text: String) -> AttributedString {
        var attributedText = AttributedString(text)
        attributedText.languageIdentifier = languageCode
        return attributedText
    }

    func attributedTitle(for result: SearchResult, styles: HtmlUtils.Styles, boldFont: UIFont) -> AttributedString {
        var attributedTitle = (try? HtmlUtils.attributedStringFromHtml(result.titleHTML, styles: styles)) ?? AttributedString(result.titleHTML)

        if let searchTerm, !searchTerm.isEmpty,
           let range = attributedTitle.range(of: searchTerm, options: .caseInsensitive) {
            attributedTitle[range].font = boldFont
        }
        attributedTitle.languageIdentifier = languageCode
        return attributedTitle
    }

    func previewViewModel(for result: SearchResult) -> WMFArticlePreviewViewModel {
        WMFArticlePreviewViewModel(
            url: result.articleURL,
            titleHtml: result.title,
            description: result.displayedDescription,
            imageURL: result.thumbnailURL,
            isSaved: result.isSaved,
            snippet: nil
        )
    }

    func loadPreviewViewModel(for result: SearchResult) async -> WMFArticlePreviewViewModel {
        guard let project, let summary = try? await summaryProvider(project, result.pageTitle) else {
            return previewViewModel(for: result)
        }

        return WMFArticlePreviewViewModel(
            url: result.articleURL,
            titleHtml: result.title,
            description: summary.description ?? result.displayedDescription,
            imageURL: summary.thumbnailURL ?? result.thumbnailURL,
            isSaved: result.isSaved,
            snippet: summary.extract
        )
    }

    /// The view model of the card of `result` in the interleaved list.
    func interleavedRowViewModel(for result: SearchResult) -> WMFSearchResultInterleavedRowViewModel {
        if let rowViewModel = interleavedRowViewModels[result.id] {
            return rowViewModel
        }
        return makeInterleavedRowViewModel(for: result)
    }

    /// Where the page summary of the card of a lexical result is. The events of the interleaved list report it.
    public enum SummaryExtractState: Equatable, Sendable {
        case loading
        /// The summary answered. The extract is nil when the summary has none or failed.
        case loaded(String?)
    }

    /// The state of the page summary of the card of `result` in the interleaved list.
    public func summaryExtractState(for result: SearchResult) -> SummaryExtractState {
        guard let rowViewModel = interleavedRowViewModels[result.id], rowViewModel.hasLoadedSummaryExtract else {
            return .loading
        }
        return .loaded(rowViewModel.summaryExtract)
    }

    private func makeInterleavedRowViewModels(for results: [SearchResult]) -> [String: WMFSearchResultInterleavedRowViewModel] {
        Dictionary(results.map { ($0.id, makeInterleavedRowViewModel(for: $0)) }, uniquingKeysWith: { first, _ in first })
    }

    private func makeInterleavedRowViewModel(for result: SearchResult) -> WMFSearchResultInterleavedRowViewModel {
        WMFSearchResultInterleavedRowViewModel(
            result: result,
            project: project,
            showsLastUpdatedInPlaceOfReferences: WMFSemanticSearchInterleavedDataController.shared.showsLastUpdatedInPlaceOfReferences(languageCode: languageCode),
            attributionProvider: attributionProvider,
            summaryProvider: summaryProvider,
            thumbnailProvider: { [weak self] url in await self?.loadImage(url: url) },
            ratingAction: { [weak self] result, rating in
                self?.rate(result, rating) ?? false
            },
            summaryExtractLoadedAction: { [weak self] result, extract in
                self?.didLoadSummaryExtract(extract, for: result)
            })
    }

    /// Passes the extract on, one time for each card of a list. A card of a list that is not on screen
    /// any more passes nothing.
    private func didLoadSummaryExtract(_ extract: String, for result: SearchResult) {
        guard interleavedRowViewModels[result.id]?.hasLoadedSummaryExtract == true, let index = index(of: result) else { return }
        summaryExtractLoadedAction(result, index, extract)
    }

    /// Passes the answer on and thanks the reader. Returns false, with no thanks, when the answer is not sent.
    private func rate(_ result: SearchResult, _ rating: WMFSemanticSearchFeedbackViewModel.Rating) -> Bool {
        guard let index = index(of: result), ratingAction(result, index, rating) else { return false }

        WMFToastPresenter.shared.show(WMFToastConfig(title: WMFSemanticSearchFeedbackViewModel.thanksToastTitle(languageCode: languageCode)))
        return true
    }

    func loadImage(url: URL?) async -> UIImage? {
        guard let url,
              let data = try? await WMFImageDataController.shared.fetchImageData(url: url),
              let image = UIImage(data: data) else {
            return nil
        }

        guard let faceUnitRect = try? await WMFFaceDetectionCache.shared.faceBounds(in: image, for: url) else {
            return image
        }

        return image.croppedToSquare(around: faceUnitRect)
    }

    func tap(_ result: SearchResult) {
        guard let index = index(of: result) else { return }

        tapAction(result, index)
    }

    func open(_ result: SearchResult) {
        guard let index = index(of: result) else { return }

        openAction(result, index)
    }

    func openInNewTab(_ result: SearchResult) {
        guard let index = index(of: result) else { return }

        openInNewTabAction(result, index)
    }

    func openInBackgroundTab(_ result: SearchResult) {
        guard let index = index(of: result) else { return }

        openInBackgroundTabAction(result, index)
    }

    func openOnMap(_ result: SearchResult) {
        guard let index = index(of: result) else { return }

        openOnMapAction(result, index)
    }

    func saveOrUnsave(_ result: SearchResult, source: ActionSource) {
        guard let index = index(of: result) else { return }

        saveOrUnsaveAction(result, index, source)
    }

    func share(_ result: SearchResult, source: ActionSource) {
        guard let index = index(of: result) else { return }

        shareAction(result, index, geometryFrames[result.id], source)
    }

    private func index(of result: SearchResult) -> Int? {
        results.firstIndex(where: { $0.id == result.id })
    }
}
