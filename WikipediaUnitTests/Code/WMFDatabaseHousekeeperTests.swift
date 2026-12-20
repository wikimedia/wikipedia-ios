import XCTest
import WMF
@testable import Wikipedia

class WMFDatabaseHousekeeperTests: XCTestCase {

    var dataStore: MWKDataStore!

    override func setUp(completion: @escaping (Error?) -> Void) {
        MWKDataStore.createTemporaryDataStore { dataStore in
            self.dataStore = dataStore
            completion(nil)
        }
    }

    override func tearDown() {
        UserDefaults.standard.wmf_lastDatabaseHousekeepingDate = nil
    }

    // MARK: - Throttle

    func testHousekeepingRunsWhenItNeverRan() {
        UserDefaults.standard.wmf_lastDatabaseHousekeepingDate = nil
        XCTAssertTrue(UserDefaults.standard.wmf_shouldPerformDatabaseHousekeeping)
    }

    func testHousekeepingDoesNotRunAgainImmediately() {
        UserDefaults.standard.wmf_lastDatabaseHousekeepingDate = Date()
        XCTAssertFalse(UserDefaults.standard.wmf_shouldPerformDatabaseHousekeeping)
    }

    func testHousekeepingRunsAgainAfterTheInterval() {
        UserDefaults.standard.wmf_lastDatabaseHousekeepingDate = Date(timeIntervalSinceNow: -WMFDatabaseHousekeepingInterval - 1)
        XCTAssertTrue(UserDefaults.standard.wmf_shouldPerformDatabaseHousekeeping)
    }

    // MARK: - Excluded article keys

    /// A pass deletes a preview article that has no user state and no reference.
    func testUnreferencedArticleIsDeleted() throws {
        let moc = dataStore.viewContext
        let article = try XCTUnwrap(dataStore.fetchOrCreateArticle(with: URL(string: "https://en.wikipedia.org/wiki/Stale")!))
        let key = try XCTUnwrap(article.key)
        try moc.save()

        let deletedURLs = try WMFDatabaseHousekeeper().performHousekeeping(on: moc, excludedArticleKeys: [], cleanupLevel: .low)

        XCTAssertEqual(deletedURLs.count, 1)
        XCTAssertNil(dataStore.fetchArticle(withKey: key))
    }

    /// A pass keeps an article that the caller gives in the excluded keys.
    func testExcludedArticleIsNotDeleted() throws {
        let moc = dataStore.viewContext
        let article = try XCTUnwrap(dataStore.fetchOrCreateArticle(with: URL(string: "https://en.wikipedia.org/wiki/InUse")!))
        let key = try XCTUnwrap(article.key)
        try moc.save()

        let deletedURLs = try WMFDatabaseHousekeeper().performHousekeeping(on: moc, excludedArticleKeys: [key], cleanupLevel: .low)

        XCTAssertTrue(deletedURLs.isEmpty)
        XCTAssertNotNil(dataStore.fetchArticle(withKey: key))
    }

    /// A pass deletes the unreferenced article and keeps the excluded article in the same pass.
    func testOnlyUnreferencedArticleIsDeletedWhenBothExist() throws {
        let moc = dataStore.viewContext
        let excluded = try XCTUnwrap(dataStore.fetchOrCreateArticle(with: URL(string: "https://en.wikipedia.org/wiki/InUse")!))
        let stale = try XCTUnwrap(dataStore.fetchOrCreateArticle(with: URL(string: "https://en.wikipedia.org/wiki/Stale")!))
        let excludedKey = try XCTUnwrap(excluded.key)
        let staleKey = try XCTUnwrap(stale.key)
        try moc.save()

        let deletedURLs = try WMFDatabaseHousekeeper().performHousekeeping(on: moc, excludedArticleKeys: [excludedKey], cleanupLevel: .low)

        XCTAssertEqual(deletedURLs.count, 1)
        XCTAssertNotNil(dataStore.fetchArticle(withKey: excludedKey))
        XCTAssertNil(dataStore.fetchArticle(withKey: staleKey))
    }

    /// A pass keeps an article that comes in use between the two phases.
    func testArticleThatBecomesInUseBetweenPhasesIsNotDeleted() throws {
        let moc = dataStore.viewContext
        let article = try XCTUnwrap(dataStore.fetchOrCreateArticle(with: URL(string: "https://en.wikipedia.org/wiki/OpenedDuringPass")!))
        let key = try XCTUnwrap(article.key)
        try moc.save()

        let housekeeper = WMFDatabaseHousekeeper()

        // The first phase runs while no article is in use, thus it finds this article.
        let plan = try housekeeper.planHousekeeping(on: moc, excludedArticleKeys: [], cleanupLevel: .low)
        XCTAssertTrue(plan.articlesToDelete.contains { $0.key == key })

        // The user opens the article before the second phase.
        let deletedURLs = try housekeeper.deleteArticles(plan.articlesToDelete, excludedArticleKeys: [key], on: moc)

        XCTAssertTrue(deletedURLs.isEmpty)
        XCTAssertNotNil(dataStore.fetchArticle(withKey: key))
    }

    /// A pass keeps an article that the user saves between the two phases, even when the
    /// view context released it and it is not in the keys of the articles in use.
    func testArticleSavedBetweenPhasesIsNotDeleted() throws {
        let moc = dataStore.viewContext
        let article = try XCTUnwrap(dataStore.fetchOrCreateArticle(with: URL(string: "https://en.wikipedia.org/wiki/SavedDuringPass")!))
        let key = try XCTUnwrap(article.key)
        try moc.save()

        let housekeeper = WMFDatabaseHousekeeper()

        let plan = try housekeeper.planHousekeeping(on: moc, excludedArticleKeys: [], cleanupLevel: .low)
        XCTAssertTrue(plan.articlesToDelete.contains { $0.key == key })

        // The user saves the article between the phases.
        article.savedDate = Date()
        try moc.save()

        // The keys of the articles in use hold nothing, as after the view context released it.
        let deletedURLs = try housekeeper.deleteArticles(plan.articlesToDelete, excludedArticleKeys: [], on: moc)

        XCTAssertTrue(deletedURLs.isEmpty)
        XCTAssertNotNil(dataStore.fetchArticle(withKey: key))
    }

    /// The preserved keys hold an article that is realized in the view context.
    func testArticleKeysToPreserveIncludesRealizedArticles() throws {
        let article = try XCTUnwrap(dataStore.fetchOrCreateArticle(with: URL(string: "https://en.wikipedia.org/wiki/Realized")!))
        let key = try XCTUnwrap(article.key)
        try dataStore.viewContext.save()

        let keys = WMFDatabaseHousekeeper().articleKeysToPreserve(in: dataStore, navigationStateController: NavigationStateController(dataStore: dataStore))

        XCTAssertTrue(keys.contains(key))
    }
    
    func testDaysBefore() {        
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy/MM/dd HH:mm ZZZ"
        formatter.timeZone = TimeZone(abbreviation: "UTC")
        
        let localFormatter = DateFormatter()
        localFormatter.dateFormat = "yyyy/MM/dd HH:mm"
        localFormatter.timeZone = TimeZone.current

        guard let d1 = localFormatter.date(from: "2017/03/01 00:00") as NSDate? else {
            XCTFail("Failure parsing date")
            return
        }
        
        guard let d1_30 = d1.wmf_midnightUTCDateFromLocalDate(byAddingDays:-30) else {
            XCTFail("Failure parsing date")
            return
        }
        XCTAssertEqual("2017/01/30 00:00 +0000", formatter.string(from: d1_30))
    
        guard let d1_1 = d1.wmf_midnightUTCDateFromLocalDate(byAddingDays:-1) else {
            XCTFail("Failure parsing date")
            return
        }
        XCTAssertEqual("2017/02/28 00:00 +0000", formatter.string(from: d1_1))
        
        guard let d1_plus1 = d1.wmf_midnightUTCDateFromLocalDate(byAddingDays:1) else {
            XCTFail("Failure parsing date")
            return
        }
        XCTAssertEqual("2017/03/02 00:00 +0000", formatter.string(from: d1_plus1))
    }
}
