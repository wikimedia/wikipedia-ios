import Foundation
import WMFData

/// Loads the Places of interest module of the For You feed, and knows when it must load again.
/// `WMFHomeViewModel` owns one and puts what it loads into the feed on screen.
@MainActor
final class WMFForYouPlacesOfInterestLoader {

    /// True when the reader allows the app to use their location. The coordinator sets it, because
    /// the permission lives app-side.
    var hasLocationPermission: @MainActor @Sendable () -> Bool = { false }

    /// True while the feed is on screen. A location that Places saves then (its search answered
    /// after the reader came back) loads at once.
    var isFeedOnScreen = false

    private let dataController: WMFHomeDataController
    private var loadTask: Task<Void, Never>?

    /// The permission that the module on screen was loaded with. Nil while the module is off.
    private var loadedPermission: Bool?

    /// True when Places saved a new location after the module on screen loaded.
    private var locationDidChange = false

    /// True when the last nearby search failed, for example offline. The module is hidden, and it
    /// loads again the next time the feed comes back on screen or the app becomes active.
    private var lastLoadFailed = false

    /// The last module that loaded, and the language of its feed.
    private var lastLoaded: (language: WMFLanguage, placesOfInterest: WMFForYouPlacesOfInterest?)?

    init(dataController: WMFHomeDataController) {
        self.dataController = dataController
    }

    /// A new feed starts with the last module of its language, and then a load refreshes it.
    /// Without this the module would be gone until the nearby search answers: the reader on it
    /// would be moved, and a feed of Places only would look empty for a moment.
    func placesOfInterestForNewFeed(language: WMFLanguage?) -> WMFForYouPlacesOfInterest? {
        guard let lastLoaded, lastLoaded.language == language else { return nil }
        return lastLoaded.placesOfInterest
    }

    /// True when the module on screen is out of date: its load failed, or Places saved a new
    /// location, or the reader allowed or denied location access, after it loaded.
    var needsReload: Bool {
        guard let loadedPermission else { return false }
        return lastLoadFailed || locationDidChange || hasLocationPermission() != loadedPermission
    }

    func placesLocationDidChange() {
        locationDidChange = true
    }

    /// Loads the module of the feed in `language`, then calls `apply` with it, unless a newer load
    /// or `cancel()` came first. While the reader has the module off, there is no nearby search:
    /// `apply` gets nil at once, so nothing of an old module stays.
    func load(language: WMFLanguage, apply: @escaping @MainActor (WMFForYouPlacesOfInterest?) -> Void) {
        cancel()

        guard dataController.isForYouPlacesOfInterestVisible() else {
            loadedPermission = nil
            lastLoadFailed = false
            lastLoaded = nil
            apply(nil)
            return
        }

        locationDidChange = false
        let project = WMFProject.wikipedia(language)
        let hasLocationPermission = hasLocationPermission()
        loadedPermission = hasLocationPermission
        let dataController = dataController
        loadTask = Task { [weak self] in
            // A failure hides the module, as on Android: the rest of the feed still shows.
            let places: WMFForYouPlacesOfInterest?
            let didFail: Bool
            do {
                places = try await dataController.fetchPlacesOfInterest(project: project, hasLocationPermission: hasLocationPermission)
                didFail = false
            } catch {
                places = nil
                didFail = true
            }
            guard let self, !Task.isCancelled else { return }
            self.lastLoadFailed = didFail
            self.lastLoaded = (language, places)
            apply(places)
        }
    }

    func cancel() {
        loadTask?.cancel()
        loadTask = nil
    }
}
