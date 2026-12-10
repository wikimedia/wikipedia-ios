import SwiftUI
import WMFData
import WMFNativeLocalizations

/// One result of the semantic search interleaved treatment, drawn as a card. It holds what the card says and
/// the attribution counts of its article. Each card has its own, so a count that arrives redraws that card only.
@MainActor
final class WMFSearchResultInterleavedRowViewModel: ObservableObject {

    typealias SearchResult = WMFSearchResultsViewModel.SearchResult

    struct LocalizedStrings {
        let readInArticleTitle: String
        let contributorsFormat: String
        let referencesFormat: String
        let lastUpdatedFormat: String
        let leadSectionTitle: String
        let feedbackQuestion: String
        let thumbsUpAccessibilityLabel: String
        let thumbsDownAccessibilityLabel: String

        /// The strings the card shares with the semantic search sheet come from it, so each is defined once.
        static func forLanguage(_ languageCode: String?) -> LocalizedStrings {
            let sheetStrings = WMFSemanticSearchResultViewModel.LocalizedStrings.forLanguage(languageCode)
            return LocalizedStrings(
                readInArticleTitle: sheetStrings.readInArticleTitle,
                contributorsFormat: sheetStrings.contributorsFormat,
                referencesFormat: sheetStrings.referencesFormat,
                lastUpdatedFormat: sheetStrings.lastUpdatedFormat,
                leadSectionTitle: WMFLocalizedString("search-interleaved-results-lead-section", languageCode: languageCode, value: "Lead", comment: "Names the lead section of an article, the text before its first heading, on a search result that shows the start of the article. Shown with an arrow icon, where a result from a later section shows that section's title."),
                feedbackQuestion: WMFLocalizedString("search-interleaved-results-feedback-question", languageCode: languageCode, value: "Is this result relevant?", comment: "Question in the feedback row at the bottom of a search result card. The reader answers it with the thumbs up and thumbs down buttons next to it."),
                thumbsUpAccessibilityLabel: CommonStrings.yesButtonTitle(languageCode: languageCode),
                thumbsDownAccessibilityLabel: CommonStrings.noButtonTitle(languageCode: languageCode)
            )
        }
    }

    /// Where the contributor and reference counts of the article are. `loaded(nil)` is a request that failed or an article without the signals.
    enum AttributionLoadState: Equatable {
        case loading
        case loaded(WMFSemanticSearchAttribution?)
    }

    /// Returns true when the answer is sent. When it returns false, the card stays open for another try.
    typealias RatingAction = @MainActor @Sendable (SearchResult, WMFSemanticSearchFeedbackViewModel.Rating) -> Bool
    /// The page summary of the result answered with an extract. The second value is the extract.
    typealias SummaryExtractLoadedAction = @MainActor @Sendable (SearchResult, String) -> Void

    let result: SearchResult
    let localizedStrings: LocalizedStrings

    @Published private(set) var attributionState: AttributionLoadState = .loading
    /// The extract of the page summary, for a lexical result. Nil until it loads, and when it fails or is empty.
    @Published private(set) var summaryExtract: String?
    /// The thumbnail of the article. Nil until it loads, and when it fails.
    @Published private(set) var thumbnail: UIImage?
    /// The thumbnail request answered with no image, so the card shows a plain square and no placeholder.
    @Published private(set) var hasThumbnailFailed = false
    /// The answer of the reader. A card takes one answer, and it does not change.
    @Published private(set) var rating: WMFSemanticSearchFeedbackViewModel.Rating?

    private let ratingAction: RatingAction
    private let summaryExtractLoadedAction: SummaryExtractLoadedAction
    private let project: WMFProject?
    private let languageCode: String?
    private let showsLastUpdatedInPlaceOfReferences: Bool
    private let attributionProvider: WMFSearchResultsViewModel.AttributionProvider
    private let summaryProvider: WMFSearchResultsViewModel.SummaryProvider
    private let thumbnailProvider: WMFSearchResultsViewModel.ThumbnailProvider
    @Published private(set) var hasLoadedSummaryExtract = false

    init(
        result: SearchResult,
        project: WMFProject?,
        showsLastUpdatedInPlaceOfReferences: Bool,
        attributionProvider: @escaping WMFSearchResultsViewModel.AttributionProvider,
        summaryProvider: @escaping WMFSearchResultsViewModel.SummaryProvider = { _, _ in throw URLError(.unsupportedURL) },
        thumbnailProvider: @escaping WMFSearchResultsViewModel.ThumbnailProvider = { _ in nil },
        attributionState: AttributionLoadState = .loading,
        ratingAction: @escaping RatingAction = { _, _ in true },
        summaryExtractLoadedAction: @escaping SummaryExtractLoadedAction = { _, _ in },
        localizedStrings: LocalizedStrings? = nil
    ) {
        self.result = result
        self.ratingAction = ratingAction
        self.summaryExtractLoadedAction = summaryExtractLoadedAction
        self.project = project
        self.languageCode = project?.languageCode
        self.showsLastUpdatedInPlaceOfReferences = showsLastUpdatedInPlaceOfReferences
        self.attributionProvider = attributionProvider
        self.summaryProvider = summaryProvider
        self.thumbnailProvider = thumbnailProvider
        self.attributionState = attributionState
        self.localizedStrings = localizedStrings ?? LocalizedStrings.forLanguage(project?.languageCode)
    }

    // MARK: - Loading

    /// Asks for the counts once. A card that scrolls away cancels the request, and a cancelled request is
    /// not kept, so the card asks again when it comes back. A loaded card never asks again.
    func loadAttribution() async {
        guard case .loading = attributionState else { return }
        // Without a project there is nothing to ask for, so the counts end as missing instead of loading forever.
        guard let project else {
            attributionState = .loaded(nil)
            return
        }

        let attribution = try? await attributionProvider(project, result.pageTitle)
        guard !Task.isCancelled else { return }

        attributionState = .loaded(attribution)
    }

    /// Asks for the thumbnail once. A card that scrolls away cancels the request, and a cancelled request is
    /// not kept, so the card asks again when it comes back. A loaded or failed thumbnail is kept.
    func loadThumbnail() async {
        guard let url = result.thumbnailURL, thumbnail == nil, !hasThumbnailFailed else { return }

        let image = await thumbnailProvider(url)
        guard !Task.isCancelled else { return }

        thumbnail = image
        hasThumbnailFailed = image == nil
    }

    /// Asks for the page summary once, for a lexical result, and keeps its extract. The card shows it under the label Lead. A semantic result never asks.
    /// A cancelled request is not kept, so the card asks again when it comes back. A failed or empty answer is kept, and the card shows no extract.
    func loadSummaryExtract() async {
        guard result.needsSummaryExtract, !hasLoadedSummaryExtract, let project else { return }

        let summary = try? await summaryProvider(project, result.pageTitle)
        guard !Task.isCancelled else { return }

        hasLoadedSummaryExtract = true
        let extract = summary?.extract?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let extract, !extract.isEmpty else { return }
        summaryExtract = extract
        summaryExtractLoadedAction(result, extract)
    }

    // MARK: - Feedback

    /// Takes the first answer of the reader and passes it on. Later answers are ignored, so a card sends one answer.
    func rate(_ newRating: WMFSemanticSearchFeedbackViewModel.Rating) {
        guard rating == nil, ratingAction(result, newRating) else { return }

        rating = newRating
    }

    // MARK: - Presentation

    /// The first line of the description, or nil when there is none. An empty description is none, so the card
    /// does not leave a blank line under the title.
    var displayedDescription: String? {
        guard let description = result.displayedDescription?.trimmingCharacters(in: .whitespacesAndNewlines), !description.isEmpty else {
            return nil
        }
        return description
    }

    /// The text of the card: the snippet of a semantic result, or else the extract of the page summary.
    var displayedExtract: String? {
        guard let snippet = result.snippet?.trimmingCharacters(in: .whitespacesAndNewlines), !snippet.isEmpty else {
            return summaryExtract
        }
        return snippet
    }

    /// The card shows placeholder lines where the text goes while the page summary loads.
    var isLoadingExtract: Bool {
        result.needsSummaryExtract && !hasLoadedSummaryExtract && project != nil
    }

    /// Whether the card has text to show. The section line names the section the text comes from, and "Read in
    /// article" invites the reader to continue it, so a result with no text, such as an article with an empty
    /// lead, has neither. It shows its description under the title, as a result of the search without the
    /// interleaved treatment does, and nothing more if it has no description.
    var hasExtract: Bool {
        displayedExtract != nil
    }

    /// The section the text comes from. A result without a section title shows Lead, as an extract is from the lead section.
    var displayedSectionTitle: String {
        guard let sectionTitle = result.sectionTitle, !sectionTitle.isEmpty else {
            return localizedStrings.leadSectionTitle
        }
        return sectionTitle
    }

    private var loadedAttribution: WMFSemanticSearchAttribution? {
        guard case .loaded(let attribution) = attributionState else { return nil }
        return attribution
    }

    var contributorsText: String? {
        loadedAttribution?.contributorCount.map { String.localizedStringWithFormat(localizedStrings.contributorsFormat, $0) }
    }

    /// Not shown on the wikis that show the last update instead.
    var referencesText: String? {
        guard !showsLastUpdatedInPlaceOfReferences else { return nil }

        return loadedAttribution?.referenceCount.map { String.localizedStringWithFormat(localizedStrings.referencesFormat, $0) }
    }

    /// The second figure on the wikis that show the last update instead of the reference count: month and year, e.g. `09/2026`.
    var lastUpdatedText: String? {
        lastUpdatedDate.map { String.localizedStringWithFormat(localizedStrings.lastUpdatedFormat, DateFormatter.monthYearNumericFormatter.string(from: $0)) }
    }

    /// The same month and year spelled out, so VoiceOver does not read the numeric form.
    private var lastUpdatedAccessibilityText: String? {
        lastUpdatedDate.map { String.localizedStringWithFormat(localizedStrings.lastUpdatedFormat, DateFormatter.monthYearSpelledOutFormatter.string(from: $0)) }
    }

    private var lastUpdatedDate: Date? {
        guard showsLastUpdatedInPlaceOfReferences else { return nil }

        return loadedAttribution?.lastUpdated
    }

    /// While the counts load the row keeps its space. Once they are in, a card with none of them
    /// gives the space back, and a figure that is missing is left out.
    var showsAttributionRow: Bool {
        switch attributionState {
        case .loading:
            return true
        case .loaded:
            return contributorsText != nil || referencesText != nil || lastUpdatedText != nil
        }
    }

    /// The language of the wiki, for line breaks, truncation and spacing. Without it, the text follows the rules
    /// of the device language.
    var typesettingLanguage: TypesettingLanguage {
        TypesettingLanguage.forLanguageCode(languageCode)
    }

    /// What VoiceOver reads for the card, as one text tagged with the language of the wiki, so a voice for
    /// that language reads all of it. It is one label because the language of a label can be lost when
    /// VoiceOver merges the labels of the children.
    var accessibilityText: AttributedString {
        var parts = [result.title]
        if let displayedDescription {
            parts.append(displayedDescription)
        }
        if let extract = displayedExtract {
            parts.append(displayedSectionTitle)
            parts.append(extract)
            parts.append(localizedStrings.readInArticleTitle)
        }
        parts.append(contentsOf: [contributorsText, referencesText, lastUpdatedAccessibilityText].compactMap { $0 })

        var text = AttributedString(parts.joined(separator: ", "))
        text.languageIdentifier = languageCode
        return text
    }
}
