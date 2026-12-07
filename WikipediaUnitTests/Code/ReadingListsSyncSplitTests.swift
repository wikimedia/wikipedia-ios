import XCTest
import CoreData
@testable import Wikipedia
@testable import WMF

/// Covers the split of a local reading list that has more articles than the server permits in one list.
class ReadingListsSyncSplitTests: XCTestCase {

    private var dataStore: MWKDataStore!
    private var httpClient: ServerBusyHTTPClient!
    private var session: Session!
    private var readingListsController: ReadingListsController!
    private var didSplitBeforeTest = false

    override func setUp(completion: @escaping (Error?) -> Void) {
        didSplitBeforeTest = UserDefaults.standard.wmf_didSplitExistingReadingLists()
        UserDefaults.standard.wmf_setDidSplitExistingReadingLists(false)
        MWKDataStore.createTemporaryDataStore(completion: { dataStore in
            self.dataStore = dataStore
            self.makeReadingListsController()
            completion(nil)
        })
    }

    override func tearDown() {
        super.tearDown()
        UserDefaults.standard.wmf_setDidSplitExistingReadingLists(didSplitBeforeTest)
        readingListsController = nil
        session = nil
        httpClient = nil
        dataStore.removeFolderAtBasePath()
    }

    /// The server answers every request with an empty object. The split occurs before the first request.
    private func makeReadingListsController() {
        httpClient = ServerBusyHTTPClient(responder: { _, _ in
            ServerBusyHTTPClient.ScriptedResponse(statusCode: 200, headers: ["Content-Type": "application/json"], body: Data("{}".utf8))
        })
        session = Session(configuration: .current, httpClientProvider: ServerBusyHTTPClientProvider(httpClient: httpClient))
        session.permanentCache = dataStore.cacheController
        let apiController = ReadingListsAPIController(session: session, configuration: .current)
        readingListsController = ReadingListsController(dataStore: dataStore, apiController: apiController)
    }

    /// Creates a list that the server does not know, as a reader without sync does.
    private func createLocalReadingList(named name: String, articleCount: Int) throws {
        let context = dataStore.viewContext
        let articles: [WMFArticle] = try (1...articleCount).map { index in
            let articleURL = try XCTUnwrap(URL(string: "https://en.wikipedia.org/wiki/Article_\(index)"))
            return try XCTUnwrap(dataStore.fetchOrCreateArticle(with: articleURL, in: context))
        }
        let readingList = try readingListsController.createReadingList(named: name, with: articles, in: context)
        XCTAssertEqual(Int(readingList.countOfEntries), articleCount)
        XCTAssertNil(readingList.readingListID)
        try context.save()
    }

    /// Runs the local updates on a background context, as the sync operation does, and returns the entry counts of the lists that are not the default list.
    private func processLocalUpdatesInBackground() throws -> [Int] {
        let operation = ReadingListsSyncOperation(readingListsController: readingListsController)
        let finished = expectation(description: "local updates finished")
        var result: Result<[Int], Error> = .success([])
        dataStore.performBackgroundCoreDataOperation(onATemporaryContext: { context in
            result = Result {
                try operation.processLocalUpdates(in: context)
                let request: NSFetchRequest<ReadingList> = ReadingList.fetchRequest()
                request.predicate = NSPredicate(format: "isDefault == NO")
                return try context.fetch(request).map { Int($0.countOfEntries) }.sorted()
            }
            finished.fulfill()
        })
        wait(for: [finished], timeout: 30)
        return try result.get()
    }

    // MARK: - Tests

    func testSplitNotificationArrivesOnTheMainThread() throws {
        try createLocalReadingList(named: "Long list", articleCount: 12)
        dataStore.viewContext.wmf_readingListsConfigMaxEntriesPerList = 5

        var arrivedOnMainThread: Bool?
        var entryLimit: Int?
        let notificationArrived = expectation(description: "split notification arrived")
        let observer = NotificationCenter.default.addObserver(forName: ReadingListsController.readingListsWereSplitNotification, object: nil, queue: nil) { notification in
            arrivedOnMainThread = Thread.isMainThread
            entryLimit = notification.userInfo?[ReadingListsController.readingListsWereSplitNotificationEntryLimitKey] as? Int
            notificationArrived.fulfill()
        }
        defer {
            NotificationCenter.default.removeObserver(observer)
        }

        let entryCounts = try processLocalUpdatesInBackground()
        wait(for: [notificationArrived], timeout: 5)

        XCTAssertEqual(entryCounts, [2, 5, 5], "The list is split into lists that obey the limit")
        XCTAssertEqual(arrivedOnMainThread, true, "The observer shows a toast, so the notification must arrive on the main thread")
        XCTAssertEqual(entryLimit, 5)
        XCTAssertTrue(UserDefaults.standard.wmf_didSplitExistingReadingLists(), "The split must not run again on the next sync")
    }

    func testListBelowTheEntryLimitIsNotSplit() throws {
        // The limit of lists for each user is not the limit of articles in one list.
        dataStore.viewContext.wmf_readingListsConfigMaxListsPerUser = 2
        try createLocalReadingList(named: "Short list", articleCount: 4)

        let entryCounts = try processLocalUpdatesInBackground()

        XCTAssertEqual(entryCounts, [4], "A list below the entry limit stays in one piece")
        XCTAssertFalse(UserDefaults.standard.wmf_didSplitExistingReadingLists())
    }
}
