import Foundation
import Testing
@testable import WMFData
@testable import WMFDataMocks

@Suite(.serialized)
struct WMFPlacesOfInterestTests {

    private let project = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))
    private let burnaby = WMFLocationCoordinate(latitude: 49.2488, longitude: -122.9805)

    // MARK: - Fixtures

    /// A geosearch response with one page for each title, all at the given coordinate.
    private func geosearchJSON(_ titles: [String], at coordinate: WMFLocationCoordinate) -> String {
        let items = titles.enumerated().map { index, title in
            "{\"pageid\": \(index + 1), \"ns\": 0, \"title\": \"\(title)\", \"extract\": \"\(title) is a place.\", \"coordinates\": [{\"lat\": \(coordinate.latitude), \"lon\": \(coordinate.longitude), \"dist\": 0}]}"
        }
        return "{\"batchcomplete\": true, \"query\": {\"pages\": [" + items.joined(separator: ", ") + "]}}"
    }

    /// `count` results, each one about 100 m further north than the one before.
    private func nearbyResults(count: Int) -> [WMFArticleSearchResult] {
        (0..<count).map { index in
            let coordinate = WMFArticleSearchCoordinate(latitude: burnaby.latitude + Double(index + 1) * 0.0009, longitude: burnaby.longitude, type: nil, dimension: nil, distance: nil)
            return WMFArticleSearchResult(pageID: index + 1, namespace: 0, title: "Place \(index)", displayTitle: nil, description: nil, index: nil, thumbnail: nil, revisionID: nil, extract: nil, coordinate: coordinate)
        }
    }

    private func date(_ string: String) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: string)!
    }

    // MARK: - WMFLocationCoordinate

    @Test
    func distanceBetweenTwoPointsIsInMeters() {
        let vancouver = WMFLocationCoordinate(latitude: 49.2827, longitude: -123.1207)
        // About 11 km from Burnaby's centre to downtown Vancouver.
        #expect(abs(burnaby.distance(to: vancouver) - 11_000) < 1_000)
        #expect(burnaby.distance(to: burnaby) == 0)
    }

    // MARK: - WMFPlacesLocationDataController

    @Test
    func savedLocationLoadsBack() async {
        let controller = WMFPlacesLocationDataController(userDefaultsStore: WMFMockKeyValueStore())
        #expect(await controller.lastLocation() == nil)

        await controller.saveLastLocation(burnaby)

        #expect(await controller.lastLocation() == burnaby)
    }

    @Test
    func invalidLocationIsNotSaved() async {
        let controller = WMFPlacesLocationDataController(userDefaultsStore: WMFMockKeyValueStore())
        await controller.saveLastLocation(WMFLocationCoordinate(latitude: 120, longitude: 0))
        #expect(await controller.lastLocation() == nil)
    }

    @Test
    func smallMoveKeepsTheSavedLocationAndPostsNothing() async {
        let controller = WMFPlacesLocationDataController(userDefaultsStore: WMFMockKeyValueStore())
        await controller.saveLastLocation(burnaby)

        let posts = PostCounter(name: WMFNSNotification.placesLastLocationDidChange)
        // About 11 m north.
        await controller.saveLastLocation(WMFLocationCoordinate(latitude: burnaby.latitude + 0.0001, longitude: burnaby.longitude))
        #expect(await controller.lastLocation() == burnaby)
        #expect(posts.count == 0)

        // About 1.1 km north.
        let moved = WMFLocationCoordinate(latitude: burnaby.latitude + 0.01, longitude: burnaby.longitude)
        await controller.saveLastLocation(moved)
        #expect(await controller.lastLocation() == moved)
        #expect(posts.count == 1)
    }

    // MARK: - Daily selection

    @Test
    func dailyPlacesKeepsEveryCandidate() {
        let places = WMFHomeDataController.dailyPlaces(from: nearbyResults(count: 10), near: burnaby, project: project, now: date("2026-12-03 09:00"))

        // The feed takes the cards after it leaves out the articles that other modules show,
        // so the next candidate can take the place of one it leaves out.
        #expect(places.count == 10)
        #expect(Set(places.map(\.article.title)) == Set(nearbyResults(count: 10).map(\.title)))
    }

    @Test
    func dailyPlacesKeepsItsSelectionForTheWholeDay() {
        let morning = WMFHomeDataController.dailyPlaces(from: nearbyResults(count: 10), near: burnaby, project: project, now: date("2026-12-03 07:00"))
        let evening = WMFHomeDataController.dailyPlaces(from: Array(nearbyResults(count: 10).reversed()), near: burnaby, project: project, now: date("2026-12-03 22:00"))

        #expect(morning.map(\.article.title) == evening.map(\.article.title))
    }

    @Test
    func dailyPlacesRotatesAcrossDays() {
        let selections = Set((1...7).map { day in
            WMFHomeDataController.dailyPlaces(from: nearbyResults(count: 10), near: burnaby, project: project, now: date("2026-12-0\(day) 09:00"))
                .map(\.article.title)
        })

        #expect(selections.count > 1)
    }

    @Test
    func dailyPlacesShowsAllWhenFewerThanFour() {
        let places = WMFHomeDataController.dailyPlaces(from: nearbyResults(count: 2), near: burnaby, project: project, now: date("2026-12-03 09:00"))
        #expect(places.map(\.article.title).sorted() == ["Place 0", "Place 1"])
    }

    @Test
    func dailyPlacesLeavesOutResultsWithoutCoordinates() {
        let noCoordinate = WMFArticleSearchResult(pageID: 99, namespace: 0, title: "Nowhere", displayTitle: nil, description: nil, index: nil, thumbnail: nil)
        let places = WMFHomeDataController.dailyPlaces(from: nearbyResults(count: 1) + [noCoordinate], near: burnaby, project: project, now: date("2026-12-03 09:00"))
        #expect(places.map(\.article.title) == ["Place 0"])
    }

    @Test
    func dailyPlacesLeavesOutDuplicateTitles() {
        let articles = nearbyResults(count: 2) + nearbyResults(count: 1)
        let places = WMFHomeDataController.dailyPlaces(from: articles, near: burnaby, project: project, now: date("2026-12-03 09:00"))
        #expect(places.count == 2)
    }

    // MARK: - fetchPlacesOfInterest

    private func makeHomeDataController(json: String, location: WMFLocationCoordinate?) async -> WMFHomeDataController {
        let locationController = WMFPlacesLocationDataController(userDefaultsStore: WMFMockKeyValueStore())
        if let location {
            await locationController.saveLastLocation(location)
        }
        return WMFHomeDataController(
            userDefaultsStore: WMFMockKeyValueStore(),
            articleSearchDataController: WMFArticleSearchDataController(basicService: WMFMockJSONService(json: json)),
            placesLocationDataController: locationController
        )
    }

    @Test
    func withoutASavedLocationTheModuleAsksForALocation() async throws {
        let controller = await makeHomeDataController(json: geosearchJSON(["Burnaby"], at: burnaby), location: nil)

        let result = try await controller.fetchPlacesOfInterest(project: project, hasLocationPermission: true)

        guard case .needsLocation = result else {
            Issue.record("Expected needsLocation, got \(String(describing: result))")
            return
        }
    }

    /// As on Android: a saved location is not enough without location access.
    @Test
    func withoutLocationPermissionTheModuleAsksForALocation() async throws {
        let controller = await makeHomeDataController(json: geosearchJSON(["Burnaby"], at: burnaby), location: burnaby)

        let result = try await controller.fetchPlacesOfInterest(project: project, hasLocationPermission: false)

        guard case .needsLocation = result else {
            Issue.record("Expected needsLocation, got \(String(describing: result))")
            return
        }
    }

    @Test
    func withNoNearbyArticlesTheModuleIsHidden() async throws {
        let controller = await makeHomeDataController(json: geosearchJSON([], at: burnaby), location: burnaby)

        let result = try await controller.fetchPlacesOfInterest(project: project, hasLocationPermission: true)

        #expect(result == nil)
    }

    @Test
    func withNearbyArticlesTheModuleShowsThem() async throws {
        let controller = await makeHomeDataController(json: geosearchJSON(["Burnaby"], at: burnaby), location: burnaby)

        let result = try await controller.fetchPlacesOfInterest(project: project, hasLocationPermission: true)

        guard case .places(let places) = result else {
            Issue.record("Expected places, got \(String(describing: result))")
            return
        }
        #expect(places.map(\.article.title) == ["Burnaby"])
        #expect(places.first?.article.project == project)
    }

    @Test
    func placesOfInterestIsOnByDefaultAndCanBeTurnedOff() {
        let controller = WMFHomeDataController(userDefaultsStore: WMFMockKeyValueStore())
        #expect(controller.forYouPlacesOfInterestIsOn())

        controller.setForYouPlacesOfInterestIsOn(false)

        #expect(!controller.forYouPlacesOfInterestIsOn())
    }
}

/// Counts the posts of one notification while it is alive.
///
/// `@unchecked Sendable` because the observer block can run on any thread: `_count` is only read
/// and written while `lock` is held, and `observer` is only set in `init` and read in `deinit`.
private final class PostCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var _count = 0
    private var observer: NSObjectProtocol?

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return _count
    }

    init(name: Notification.Name) {
        observer = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.lock.lock()
            self._count += 1
            self.lock.unlock()
        }
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}
