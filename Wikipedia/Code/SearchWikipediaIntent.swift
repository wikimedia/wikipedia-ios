import AppIntents
import CocoaLumberjackSwift
import WMF

/// Lets Siri, Spotlight and Shortcuts open in-app search results for a spoken or typed term.
/// Conforms to the system in-app search intent so Siri can hand over the term it heard.
struct SearchWikipediaIntent: ShowInAppSearchResultsIntent {
    static let title: LocalizedStringResource = "Search Wikipedia"
    static let description = IntentDescription("Searches Wikipedia in the app.")

    static let searchScopes: [StringSearchScope] = [.general]

    @Parameter(title: "Search term", requestValueDialog: IntentDialog("What do you want to search for?"))
    var criteria: StringSearchCriteria

    init() {}

    init(term: String) {
        self.criteria = StringSearchCriteria(term: term)
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        var term = criteria.term.trimmingCharacters(in: .whitespacesAndNewlines)
        DDLogDebug("SearchWikipediaIntent perform, received term: '\(term)'")

        if term.isEmpty {
            // Siri can run the intent without a term ("Search Wiki"). Ask for it instead of only opening the app.
            let requestedCriteria = try await $criteria.requestValue(IntentDialog("What do you want to search for?"))
            term = requestedCriteria.term.trimmingCharacters(in: .whitespacesAndNewlines)
            DDLogDebug("SearchWikipediaIntent perform, requested term: '\(term)'")
        }

        SearchWikipediaNavigator.showResults(for: term)
        return .result()
    }
}

/// iOS 27 system in-app search schema. This is the route Siri and Apple Intelligence use to hand
/// a search term to an app in a single phrase ("search Wikipedia for …").
@available(iOS 27.0, *)
@AppIntent(schema: .system.searchInApp)
struct SystemSearchWikipediaIntent {
    var criteria: StringSearchCriteria

    @MainActor
    func perform() async throws -> some IntentResult {
        let term = criteria.term.trimmingCharacters(in: .whitespacesAndNewlines)
        DDLogDebug("SystemSearchWikipediaIntent perform, received term: '\(term)'")
        SearchWikipediaNavigator.showResults(for: term)
        return .result()
    }
}

enum SearchWikipediaNavigator {
    @MainActor
    static func showResults(for term: String) {
        guard !term.isEmpty else {
            NSUserActivity.wmf_navigate(to: NSUserActivity.wmf_searchView())
            return
        }

        guard let siteURL = MWKDataStore.shared().languageLinkController.appLanguage?.siteURL else {
            return
        }

        let activity = NSUserActivity.wmf_searchResultsActivitySearchSiteURL(siteURL, searchTerm: term)
        NSUserActivity.wmf_navigate(to: activity)
    }
}

struct WikipediaAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SearchWikipediaIntent(),
            phrases: [
                "Search \(.applicationName)",
                "Search in \(.applicationName)",
                "\(.applicationName) search"
            ],
            shortTitle: "Search",
            systemImageName: "magnifyingglass"
        )
    }
}
