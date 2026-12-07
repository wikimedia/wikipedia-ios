import Foundation
import Network
import Testing
@testable import WMF

/// A `PathMonitoring` standing in for one `NWPathMonitor`. Like the real monitor, an
/// instance is started at most once and is dead after `cancel()`.
private final class FakePathMonitor: PathMonitoring {

    private(set) var isStarted = false
    private(set) var isCancelled = false

    /// The handler the notifier registered, kept so a test can fire it after cancel.
    private(set) var registeredHandler: (@Sendable (Bool) -> Void)?

    func start(onUpdate: @escaping @Sendable (Bool) -> Void) {
        isStarted = true
        registeredHandler = onUpdate
    }

    func cancel() {
        isCancelled = true
        registeredHandler = nil
    }

    /// Simulates the system reporting a new network path.
    func send(reachable: Bool) {
        registeredHandler?(reachable)
    }
}

/// Hands out `FakePathMonitor`s and records how many sessions were created.
private final class FakeMonitorFactory {

    private(set) var created: [FakePathMonitor] = []

    var createdCount: Int { created.count }
    var latest: FakePathMonitor? { created.last }

    func make() -> any PathMonitoring {
        let fake = FakePathMonitor()
        created.append(fake)
        return fake
    }
}

/// Collects the values the notifier delivers, and lets a test suspend until a given
/// number have arrived.
///
/// `wait(forValueCount:)` is event-driven rather than polling, so a test never depends
/// on how many times the main actor happens to be yielded.
@MainActor
private final class CallbackRecorder {

    private(set) var values: [Bool] = []
    private var waiter: (count: Int, continuation: CheckedContinuation<Void, Never>)?

    func record(_ value: Bool) {
        values.append(value)

        if let waiter, values.count >= waiter.count {
            resumeWaiter()
        }
    }

    /// Returns when `count` values have arrived. If they never do, fails the test instead
    /// of suspending it forever. The timeout is only for that failure: a passing test
    /// never waits for it.
    func wait(forValueCount count: Int, sourceLocation: SourceLocation = #_sourceLocation) async {
        guard values.count < count else {
            return
        }
        // A second waiter would replace the first one, which would then never resume.
        precondition(waiter == nil, "Only one wait at a time")

        let timeout = Task {
            try await Task.sleep(for: .seconds(10))
            try Task.checkCancellation()
            resumeWaiter()
        }
        await withCheckedContinuation { continuation in
            waiter = (count, continuation)
        }
        timeout.cancel()

        if values.count < count {
            Issue.record("Timed out waiting for \(count) values, got \(values)", sourceLocation: sourceLocation)
        }
    }

    private func resumeWaiter() {
        let continuation = waiter?.continuation
        waiter = nil
        continuation?.resume()
    }
}

@MainActor
struct ReachabilityNotifierTests {

    private func makeSUT() -> (ReachabilityNotifier, FakeMonitorFactory, CallbackRecorder) {
        let factory = FakeMonitorFactory()
        let recorder = CallbackRecorder()
        let notifier = ReachabilityNotifier(makeMonitor: { factory.make() }) { reachable in
            recorder.record(reachable)
        }
        return (notifier, factory, recorder)
    }

    // MARK: - Initial state

    @Test("Reachability is optimistic before monitoring starts, so nothing is gated on an unknown state")
    func isReachableIsTrueBeforeStart() {
        let (notifier, factory, _) = makeSUT()

        #expect(notifier.isReachable)
        #expect(factory.createdCount == 0)
    }

    @Test("Reachability stays optimistic between start and the first path update")
    func isReachableIsTrueAfterStartBeforeFirstUpdate() {
        let (notifier, factory, _) = makeSUT()

        notifier.start()

        // A caller reading `isReachable` right after `start()` — which several view
        // controllers do in `viewDidAppear` — must not see a false offline.
        #expect(notifier.isReachable)
        #expect(factory.createdCount == 1)
    }

    @Test("The first path update sets reachability, which previously never changed")
    func firstUpdateSetsIsReachable() async {
        let (notifier, factory, recorder) = makeSUT()

        notifier.start()
        factory.latest?.send(reachable: false)
        await recorder.wait(forValueCount: 1)

        #expect(notifier.isReachable == false)
    }

    // MARK: - Connectivity transitions

    @Test("A session that starts online delivers nothing until connectivity changes")
    func initialOnlineUpdateIsNotDelivered() async {
        let (notifier, factory, recorder) = makeSUT()

        notifier.start()
        let monitor = factory.latest

        // The trailing change is what makes this deterministic: were the initial online
        // update delivered, it would arrive before it.
        monitor?.send(reachable: true)
        monitor?.send(reachable: false)
        await recorder.wait(forValueCount: 1)

        #expect(recorder.values == [false])
    }

    @Test("A session that starts offline delivers that immediately")
    func initialOfflineUpdateIsDelivered() async {
        let (notifier, factory, recorder) = makeSUT()

        notifier.start()
        factory.latest?.send(reachable: false)
        await recorder.wait(forValueCount: 1)

        #expect(recorder.values == [false])
    }

    @Test("Going offline and back online delivers each transition in order")
    func transitionsAreDelivered() async {
        let (notifier, factory, recorder) = makeSUT()

        notifier.start()
        let monitor = factory.latest

        // The initial online update is not a transition.
        monitor?.send(reachable: true)

        monitor?.send(reachable: false)
        await recorder.wait(forValueCount: 1)
        #expect(notifier.isReachable == false)

        monitor?.send(reachable: true)
        await recorder.wait(forValueCount: 2)
        #expect(notifier.isReachable)

        #expect(recorder.values == [false, true])
    }

    @Test("Repeated updates with the same state are not redelivered")
    func unchangedUpdatesAreNotRedelivered() async {
        let (notifier, factory, recorder) = makeSUT()

        notifier.start()
        let monitor = factory.latest

        monitor?.send(reachable: false)
        await recorder.wait(forValueCount: 1)

        // An interface change that does not change connectivity — Wi-Fi to cellular,
        // say — must not re-trigger the caller's offline/online handling. The trailing
        // change is what makes this deterministic: were the duplicates delivered, they
        // would arrive before it.
        monitor?.send(reachable: false)
        monitor?.send(reachable: false)
        monitor?.send(reachable: true)
        await recorder.wait(forValueCount: 2)

        #expect(recorder.values == [false, true])
    }

    // MARK: - Monitor lifecycle

    @Test("Starting twice creates one monitor")
    func startIsIdempotent() {
        let (notifier, factory, _) = makeSUT()

        notifier.start()
        notifier.start()

        #expect(factory.createdCount == 1)
    }

    @Test("Stopping cancels the monitor")
    func stopCancelsMonitor() {
        let (notifier, factory, _) = makeSUT()

        notifier.start()
        notifier.stop()

        #expect(factory.latest?.isCancelled == true)
    }

    @Test("Stopping without starting does nothing")
    func stopWithoutStartDoesNothing() {
        let (notifier, factory, _) = makeSUT()

        notifier.stop()

        #expect(factory.createdCount == 0)
    }

    @Test("Stopping keeps the last known state")
    func stopKeepsLastKnownState() async {
        let (notifier, factory, recorder) = makeSUT()

        notifier.start()
        factory.latest?.send(reachable: false)
        await recorder.wait(forValueCount: 1)
        notifier.stop()

        #expect(notifier.isReachable == false)
    }

    @Test("Restarting builds a fresh monitor, because a cancelled one cannot be reused")
    func restartCreatesNewMonitor() async {
        let (notifier, factory, recorder) = makeSUT()

        notifier.start()
        let first = factory.latest
        notifier.stop()
        notifier.start()
        let second = factory.latest

        #expect(factory.createdCount == 2)
        #expect(first !== second)
        #expect(first?.isCancelled == true)
        #expect(second?.isCancelled == false)
        #expect(second?.isStarted == true)

        second?.send(reachable: false)
        await recorder.wait(forValueCount: 1)
        #expect(recorder.values == [false])
    }

    @Test("Restarting returns reachability to optimistic rather than reusing a stale state")
    func restartDoesNotReuseStaleState() async {
        let (notifier, factory, recorder) = makeSUT()

        notifier.start()
        factory.latest?.send(reachable: false)
        await recorder.wait(forValueCount: 1)
        notifier.stop()

        // Connectivity may have changed while monitoring was stopped, so the old state
        // must not be reported to a caller reading `isReachable` on the next appearance.
        notifier.start()
        #expect(notifier.isReachable)

        // The same offline state in a new session is delivered again.
        factory.latest?.send(reachable: false)
        await recorder.wait(forValueCount: 2)
        #expect(notifier.isReachable == false)
        #expect(recorder.values == [false, false])
    }

    @Test("Restarting online delivers nothing, even when the last session ended offline")
    func restartOnlineIsNotDelivered() async {
        let (notifier, factory, recorder) = makeSUT()

        notifier.start()
        factory.latest?.send(reachable: false)
        await recorder.wait(forValueCount: 1)
        notifier.stop()

        notifier.start()
        factory.latest?.send(reachable: true)
        factory.latest?.send(reachable: false)
        await recorder.wait(forValueCount: 2)

        #expect(recorder.values == [false, false])
    }

    @Test("A callback already queued when stop() runs is not delivered")
    func queuedCallbackIsDroppedWhenStoppedBeforeDelivery() async {
        let (notifier, factory, recorder) = makeSUT()

        notifier.start()

        // `send` hands the update to the notifier but returns before the main-actor hop
        // runs, so stopping here races exactly the way a view controller disappearing
        // mid-update does.
        factory.latest?.send(reachable: false)
        notifier.stop()

        // Were the dropped value delivered, the next session's initial online update would
        // be a transition too, and the values would be [false, true, false].
        notifier.start()
        factory.latest?.send(reachable: true)
        factory.latest?.send(reachable: false)
        await recorder.wait(forValueCount: 1)

        #expect(recorder.values == [false])
    }

    @Test("An update in flight from the previous monitor is not credited to the new one")
    func inFlightUpdateFromPreviousMonitorIsRejected() async {
        let (notifier, factory, recorder) = makeSUT()

        notifier.start()
        // Capture the handler the first session registered, before it is cancelled.
        let staleHandler = factory.latest?.registeredHandler

        notifier.stop()
        notifier.start()

        // The first monitor fires an update that was already on its way when it was
        // cancelled. It carries the previous generation, so it must be discarded even
        // though a session is active again.
        staleHandler?(false)

        // Were it credited to this session, the initial online update would be a
        // transition too, and the values would be [false, true, false].
        factory.latest?.send(reachable: true)
        factory.latest?.send(reachable: false)
        await recorder.wait(forValueCount: 1)

        #expect(recorder.values == [false])
    }

    @Test("Releasing the notifier cancels the monitor")
    func deinitCancelsMonitor() {
        let factory = FakeMonitorFactory()

        var notifier: ReachabilityNotifier? = ReachabilityNotifier(makeMonitor: { factory.make() }) { _ in }
        notifier?.start()
        #expect(factory.latest?.isCancelled == false)

        // The last reference is released on the main actor, which `isolated deinit` is
        // already isolated to, so teardown runs before this returns.
        notifier = nil

        #expect(factory.latest?.isCancelled == true)
    }
}

/// Covers `NWPathMonitor`'s conformance to `PathMonitoring`.
@MainActor
struct NWPathMonitorConformanceTests {

    @Test("A real monitor reports a state on start, without waiting for a change")
    func realMonitorReportsOnStart() async {
        let monitor = NWPathMonitor()
        let recorder = CallbackRecorder()

        monitor.start { reachable in
            Task { @MainActor in
                recorder.record(reachable)
            }
        }
        await recorder.wait(forValueCount: 1)
        monitor.cancel()
    }
}
