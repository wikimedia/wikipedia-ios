import Foundation
import Network

/// One monitoring session.
///
/// An instance is started at most once and is dead after `cancel()`, which is why
/// `ReachabilityNotifier` builds a new one per session. `NWPathMonitor` conforms
/// directly; tests substitute their own.
///
/// Deliberately not `Sendable`: instances are created, started and cancelled only on
/// the main actor, and only `onUpdate` crosses threads.
protocol PathMonitoring: AnyObject {

    /// Calls `onUpdate` with the current state shortly after this call, and again
    /// whenever that state changes. `onUpdate` may be called on any thread.
    func start(onUpdate: @escaping @Sendable (Bool) -> Void)

    func cancel()
}

extension NWPathMonitor: PathMonitoring {

    private static let updateQueue = DispatchQueue(label: "org.wikimedia.reachability.path-monitor")

    func start(onUpdate: @escaping @Sendable (Bool) -> Void) {
        pathUpdateHandler = { path in
            // Anything but `.unsatisfied` counts as reachable. `.requiresConnection` has
            // no route yet, but attempting one brings it up — an on-demand VPN, say.
            onUpdate(path.status != .unsatisfied)
        }

        // The handler is called with the current path on start, so it always fires once
        // without waiting for a change.
        start(queue: Self.updateQueue)
    }
}

/// Observes whether the device has a usable route to the network and reports changes.
@MainActor
public final class ReachabilityNotifier {

    private let makeMonitor: () -> any PathMonitoring
    private let callback: (Bool) -> Void

    private var monitor: (any PathMonitoring)?

    /// Bumped by `start()` and `stop()`. Each session's update closure captures the
    /// value it was registered with, so an update still in flight from a cancelled
    /// monitor is never credited to the current session.
    private var generation: UInt64 = 0

    /// The last state the current session reported, or `nil` if it has not reported yet.
    ///
    /// `start()` resets it and `nil` counts as online, so each session starts optimistic
    /// instead of reusing the state of the last one. `stop()` keeps it.
    private var lastReachable: Bool?

    /// Whether the device has a usable route to the network.
    ///
    /// A hint for user-facing state — offline toasts, offline empty states — and
    /// nothing more. It must not gate a request: connectivity can change between the
    /// check and the request, and the check can be wrong in both directions. Attempt
    /// the request and handle its error instead.
    public var isReachable: Bool {
        lastReachable ?? true
    }

    /// - Parameter callback: Called with the new state when it changes. Each session is
    ///   assumed to start online: if it does, there is no initial call, and if it starts
    ///   offline, the callback gets `false` shortly after `start()`.
    public convenience init(callback: @escaping (Bool) -> Void) {
        self.init(makeMonitor: { NWPathMonitor() }, callback: callback)
    }

    /// - Parameter makeMonitor: Called once per `start()`, since a cancelled monitor
    ///   cannot be restarted. Injectable for testing.
    init(
        makeMonitor: @escaping () -> any PathMonitoring,
        callback: @escaping (Bool) -> Void
    ) {
        self.makeMonitor = makeMonitor
        self.callback = callback
    }

    isolated deinit {
        monitor?.cancel()
    }

    /// Begins monitoring. Does nothing if already monitoring.
    public func start() {
        guard monitor == nil else {
            return
        }

        generation &+= 1
        lastReachable = nil

        let generation = self.generation
        let monitor = makeMonitor()
        self.monitor = monitor

        monitor.start { [weak self] reachable in
            Task { @MainActor in
                self?.handle(reachable, generation: generation)
            }
        }
    }

    /// Stops monitoring. Does nothing if not monitoring.
    public func stop() {
        guard let monitor else {
            return
        }

        self.monitor = nil
        generation &+= 1
        monitor.cancel()
    }

    private func handle(_ reachable: Bool, generation: UInt64) {
        guard generation == self.generation else {
            return
        }

        let previous = lastReachable ?? true
        lastReachable = reachable

        guard reachable != previous else {
            return
        }

        callback(reachable)
    }
}
