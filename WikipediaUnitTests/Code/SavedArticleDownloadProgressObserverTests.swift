import XCTest
@testable import Wikipedia
import WMFComponents

@MainActor
final class SavedArticleDownloadProgressObserverTests: XCTestCase {

    private var viewModel: WMFSavedProgressViewModel!
    private var observer: SavedArticleDownloadProgressObserver!
    private var initialSyncIsPending = false
    private var serverIsBusy = false

    override func setUp() async throws {
        ProgressContainer.shared.articleFetcherProgress = nil
        initialSyncIsPending = false
        serverIsBusy = false
        viewModel = WMFSavedProgressViewModel()
        observer = makeObserver()
    }

    override func tearDown() async throws {
        observer = nil
        ProgressContainer.shared.articleFetcherProgress = nil
    }

    /// Mirrors `SavedArticlesFetcher`: a fresh progress has `totalUnitCount == -1` until the
    /// first fetch starts.
    private func startBatch(of count: Int64) -> Progress {
        let progress = Progress.discreteProgress(totalUnitCount: -1)
        ProgressContainer.shared.articleFetcherProgress = progress
        progress.totalUnitCount = count
        progress.completedUnitCount = 0
        return progress
    }

    private func wait(seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    /// Waits for a change of the pill. A fixed wait fails on a slow CI runner, where the observer's
    /// timer can fire after the wait ends. Use the fixed wait only before a check that nothing changed.
    private func waitUntil(
        _ description: String,
        timeout: Double = 5,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else {
                XCTFail("Timed out after \(timeout) seconds: \(description)", file: file, line: line)
                return
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    private func makeObserver() -> SavedArticleDownloadProgressObserver {
        SavedArticleDownloadProgressObserver(
            viewModel: viewModel,
            isInitialSyncPending: { [unowned self] in self.initialSyncIsPending },
            isServerBusy: { [unowned self] in self.serverIsBusy }
        )
    }

    private func postSyncDidStart() {
        NotificationCenter.default.post(name: ReadingListsController.syncDidStartNotification, object: nil)
    }

    private func postSyncDidFinish(error: Error? = nil) {
        var userInfo: [AnyHashable: Any] = [:]
        if let error {
            userInfo[ReadingListsController.syncDidFinishErrorKey] = error
        }
        NotificationCenter.default.post(name: ReadingListsController.syncDidFinishNotification, object: nil, userInfo: userInfo)
    }

    func testPillShowsOnlyAfterTheMinimumDuration() async {
        let progress = startBatch(of: 3)
        await wait(seconds: 0.5)
        XCTAssertFalse(viewModel.isVisible, "too early")

        await waitUntil("a download still running after the minimum duration shows the pill") { viewModel.isVisible }

        progress.completedUnitCount = 2
        await waitUntil("the bar shows two of three articles") { abs(viewModel.fractionCompleted - 2.0 / 3.0) < 0.001 }
        XCTAssertTrue(viewModel.isVisible)

        progress.completedUnitCount = 3
        await waitUntil("a finished download hides the pill") { !viewModel.isVisible }
    }

    func testPillStaysHiddenWhenTheDownloadFinishesEarly() async {
        let progress = startBatch(of: 1)
        await wait(seconds: 0.3)
        progress.completedUnitCount = 1
        await wait(seconds: WMFMinProgressDurationBeforeShowingProgressUI + 0.3)
        XCTAssertFalse(viewModel.isVisible)
    }

    func testANewProgressObjectHidesThePillAndRestartsTheClock() async {
        _ = startBatch(of: 2)
        await waitUntil("a running download shows the pill") { viewModel.isVisible }

        ProgressContainer.shared.articleFetcherProgress = Progress.discreteProgress(totalUnitCount: -1)
        await waitUntil("the fetcher resets its progress when a batch ends") { !viewModel.isVisible }
    }

    // MARK: - First reading list sync

    func testPillShowsWithAnEmptyBarWhileTheFirstSyncRuns() async {
        initialSyncIsPending = true
        observer = makeObserver()
        await wait(seconds: 0.5)
        XCTAssertFalse(viewModel.isVisible, "too early")

        await waitUntil("a pending first sync shows the pill without a download") { viewModel.isVisible }
        XCTAssertEqual(viewModel.fractionCompleted, 0)
    }

    func testBarStaysEmptyUntilTheFirstSyncEnds() async {
        initialSyncIsPending = true
        observer = makeObserver()
        let progress = startBatch(of: 4)
        progress.completedUnitCount = 2
        await waitUntil("a pending first sync shows the pill") { viewModel.isVisible }
        XCTAssertEqual(viewModel.fractionCompleted, 0, "the total still grows while the sync creates articles")

        initialSyncIsPending = false
        postSyncDidFinish()
        await waitUntil("the bar shows the download after the first sync") { abs(viewModel.fractionCompleted - 0.5) < 0.001 }
        XCTAssertTrue(viewModel.isVisible, "the download keeps the pill")
    }

    func testPillHidesWhenTheFirstSyncEndsWithoutADownload() async {
        initialSyncIsPending = true
        observer = makeObserver()
        await waitUntil("a pending first sync shows the pill") { viewModel.isVisible }

        initialSyncIsPending = false
        postSyncDidFinish()
        await waitUntil("the first sync ends without a download, so the pill hides") { !viewModel.isVisible }
    }

    func testPillStaysWhenTheFirstSyncStopsForABusyServer() async {
        initialSyncIsPending = true
        serverIsBusy = true
        observer = makeObserver()
        await waitUntil("a pending first sync shows the pill") { viewModel.isVisible }

        postSyncDidFinish(error: URLError(.unknown))
        await wait(seconds: 0.1)
        XCTAssertTrue(viewModel.isVisible, "the sync runs again on its own, so the pill stays")
    }

    func testPillHidesWhenTheFirstSyncFailsForAnotherReasonUntilTheNextSync() async {
        initialSyncIsPending = true
        observer = makeObserver()
        await waitUntil("a pending first sync shows the pill") { viewModel.isVisible }

        postSyncDidFinish(error: URLError(.notConnectedToInternet))
        await waitUntil("an offline sync waits for the next sync") { !viewModel.isVisible }

        postSyncDidStart()
        await waitUntil("the next sync shows the pill again") { viewModel.isVisible }
    }
}
