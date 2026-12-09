import Foundation

/// Keeps the last location the reader looked at in Places. The For You feed's Places of interest
/// module reads it, so the feed follows the map rather than live GPS. An actor, so that two saves
/// cannot both read the old location and both post.
public actor WMFPlacesLocationDataController {

    public static let shared = WMFPlacesLocationDataController()

    private let userDefaultsStore: WMFKeyValueStore?

    public init(userDefaultsStore: WMFKeyValueStore? = WMFDataEnvironment.current.userDefaultsStore) {
        self.userDefaultsStore = userDefaultsStore
    }

    public func lastLocation() -> WMFLocationCoordinate? {
        guard let location: WMFLocationCoordinate = try? userDefaultsStore?.load(key: WMFUserDefaultsKey.placesLastLocation.rawValue),
              location.isValid else {
            return nil
        }
        return location
    }

    /// Saves the location and posts `placesLastLocationDidChange`. Places searches again on every
    /// significant map move, so a location within `minimumChangeMeters` of the saved one is ignored:
    /// the feed would only fetch the same articles again.
    public func saveLastLocation(_ location: WMFLocationCoordinate) async {
        guard location.isValid else { return }
        if let saved = lastLocation(), saved.distance(to: location) < Self.minimumChangeMeters {
            return
        }
        try? userDefaultsStore?.save(key: WMFUserDefaultsKey.placesLastLocation.rawValue, value: location)
        // On the main actor, because the view model that listens is main actor isolated.
        await MainActor.run {
            NotificationCenter.default.post(name: WMFNSNotification.placesLastLocationDidChange, object: location)
        }
    }

    /// Internal for tests.
    static let minimumChangeMeters: Double = 100
}
