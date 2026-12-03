import SwiftUI
import WMFData
import WMFNativeLocalizations

@MainActor
public final class WMFSearchSettingsViewModel: ObservableObject {

    public let title = CommonStrings.searchTitle
    let showLanguagesTitle = WMFLocalizedString("settings-language-bar", value: "Show languages on search", comment: "Title in Settings for toggling the display the language bar in the search view")
    let openOnSearchTabTitle = WMFLocalizedString("settings-search-open-app-on-search", value: "Open app on Search tab", comment: "Title for setting that allows users to open app on Search tab")
    let semanticSearchTitle = WMFLocalizedString("settings-search-semantic-search-title", value: "Search within articles", comment: "Title of the Search settings row that shows or hides the semantic search entry point on the search screen.")
    let semanticSearchSubtitle = WMFLocalizedString("settings-search-semantic-search-subtitle", value: "Jump straight into the relevant passage", comment: "Subtitle of the Search settings row that shows or hides the semantic search entry point on the search screen.")
    let interleavedResultsSubtitle = WMFLocalizedString("settings-search-interleaved-results-subtitle", value: "Some results include passages from articles that people researched, wrote, and edited.", comment: "Subtitle of the Search settings row that turns on or off the search results that include passages from inside articles. The title of the row is the same as the semantic search row.")

    var footerText: String {
        WMFDeveloperSettingsDataController.shared.isCommunityFeedMode
            ? WMFLocalizedString("settings-search-footer-text-home", value: "Set the app to open the Search tab instead of the Home tab", comment: "Footer text for section that allows users to customize certain Search settings, shown while the Home tab experiment is enabled")
            : WMFLocalizedString("settings-search-footer-text", value: "Set the app to open the Search tab instead of the Explore tab", comment: "Footer text for section that allows users to customize certain Search settings")
    }

    @Published public private(set) var sections: [SettingsSection] = []
    @Published public var showLanguageBar: Bool = false
    @Published public var openAppOnSearchTab: Bool = false
    @Published public var showSemanticSearchEntryPoint: Bool = false
    @Published public var showInterleavedResults: Bool = false
    @Published public var isLoading: Bool = true

    /// The semantic search row only exists for readers who can see the entry point.
    public let showsSemanticSearchItem: Bool
    /// The interleaved results row only exists for readers in the treatment arm of the interleaved experiment.
    /// That experiment is off while the semantic search row shows, so the two rows never show together.
    public let showsInterleavedResultsItem: Bool

    private let userDefaultsStore: WMFKeyValueStore?
    public var onToggleShowLanguageBar: (@MainActor @Sendable (Bool) -> Void)?
    public var onToggleOpenAppOnSearchTab: (@MainActor @Sendable (Bool) -> Void)?
    public var onToggleShowSemanticSearchEntryPoint: (@MainActor @Sendable (Bool) -> Void)?
    public var onToggleShowInterleavedResults: (@MainActor @Sendable (Bool) -> Void)?

    public init(
        showLanguageBar: Bool,
        openAppOnSearchTab: Bool,
        showsSemanticSearchItem: Bool = false,
        showSemanticSearchEntryPoint: Bool = false,
        showsInterleavedResultsItem: Bool = false,
        showInterleavedResults: Bool = true,
        userDefaultsStore: WMFKeyValueStore? = WMFDataEnvironment.current.userDefaultsStore,
        onToggleShowLanguageBar: (@MainActor @Sendable (Bool) -> Void)? = nil,
        onToggleOpenAppOnSearchTab: (@MainActor @Sendable (Bool) -> Void)? = nil,
        onToggleShowSemanticSearchEntryPoint: (@MainActor @Sendable (Bool) -> Void)? = nil,
        onToggleShowInterleavedResults: (@MainActor @Sendable (Bool) -> Void)? = nil
    ) {
        self.showLanguageBar = showLanguageBar
        self.openAppOnSearchTab = openAppOnSearchTab
        self.showsSemanticSearchItem = showsSemanticSearchItem
        self.showSemanticSearchEntryPoint = showSemanticSearchEntryPoint
        self.showsInterleavedResultsItem = showsInterleavedResultsItem
        self.showInterleavedResults = showInterleavedResults
        self.userDefaultsStore = userDefaultsStore
        self.onToggleShowLanguageBar = onToggleShowLanguageBar
        self.onToggleOpenAppOnSearchTab = onToggleOpenAppOnSearchTab
        self.onToggleShowSemanticSearchEntryPoint = onToggleShowSemanticSearchEntryPoint
        self.onToggleShowInterleavedResults = onToggleShowInterleavedResults

        Task { await loadAndBuild() }
    }

    public func loadAndBuild() async {
        isLoading = true
        defer { isLoading = false }

        // Values are passed from coordinator after migration, no need to read here
        buildSections()
    }

    private func buildSections() {
        var items = [showLanguagesToggleItem()]
        if showsSemanticSearchItem {
            items.append(semanticSearchToggleItem())
        }
        if showsInterleavedResultsItem {
            items.append(interleavedResultsToggleItem())
        }
        items.append(openOnSearchTabToggleItem())

        sections = [
            SettingsSection(
                header: nil,
                footer: footerText,
                items: items
            )
        ]
    }

    private func showLanguagesToggleItem() -> SettingsItem {
        SettingsItem(
            image: nil,
            color: nil,
            title: showLanguagesTitle,
            subtitle: nil,
            accessory: .toggle(showLanguagesBinding),
            action: nil
        )
    }

    private func semanticSearchToggleItem() -> SettingsItem {
        SettingsItem(
            image: nil,
            color: nil,
            title: semanticSearchTitle,
            subtitle: semanticSearchSubtitle,
            showsBetaBadge: true,
            accessory: .toggle(semanticSearchBinding),
            action: nil
        )
    }

    private func interleavedResultsToggleItem() -> SettingsItem {
        SettingsItem(
            image: nil,
            color: nil,
            title: semanticSearchTitle,
            subtitle: interleavedResultsSubtitle,
            showsBetaBadge: true,
            accessory: .toggle(interleavedResultsBinding),
            action: nil
        )
    }

    private func openOnSearchTabToggleItem() -> SettingsItem {
        SettingsItem(
            image: nil,
            color: nil,
            title: openOnSearchTabTitle,
            subtitle: nil,
            accessory: .toggle(openOnSearchTabBinding),
            action: nil
        )
    }

    private var showLanguagesBinding: Binding<Bool> {
        Binding(
            get: { [weak self] in self?.showLanguageBar ?? false },
            set: { [weak self] newValue in
                self?.showLanguageBar = newValue
                self?.onToggleShowLanguageBar?(newValue)
            }
        )
    }

    private var semanticSearchBinding: Binding<Bool> {
        Binding(
            get: { [weak self] in self?.showSemanticSearchEntryPoint ?? false },
            set: { [weak self] newValue in
                self?.showSemanticSearchEntryPoint = newValue
                self?.onToggleShowSemanticSearchEntryPoint?(newValue)
            }
        )
    }

    private var interleavedResultsBinding: Binding<Bool> {
        Binding(
            get: { [weak self] in self?.showInterleavedResults ?? false },
            set: { [weak self] newValue in
                self?.showInterleavedResults = newValue
                self?.onToggleShowInterleavedResults?(newValue)
            }
        )
    }

    private var openOnSearchTabBinding: Binding<Bool> {
        Binding(
            get: { [weak self] in self?.openAppOnSearchTab ?? false },
            set: { [weak self] newValue in
                self?.openAppOnSearchTab = newValue
                self?.onToggleOpenAppOnSearchTab?(newValue)
            }
        )
    }
}
