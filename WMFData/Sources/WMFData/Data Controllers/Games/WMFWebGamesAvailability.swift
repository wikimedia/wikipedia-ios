import Foundation

/// What the app offers from the native web games feature: whether the entry point shows at all,
/// and which experiment arm it represents.
///
/// Developer settings may force availability; otherwise the remote kill switch and minimum version
/// decide. The kill switch fails closed: a missing, stale, or failed-to-fetch config, or a missing
/// kill-switch value, leaves the games off.
public enum WMFWebGamesAvailability {

    public static var isEnabled: Bool {
        let settings = WMFDeveloperSettingsDataController.shared
        return isEnabled(
            forced: settings.webGamesEnabled,
            config: settings.loadFeatureConfig()?.ios,
            currentVersion: currentVersion
        )
    }

    static func isEnabled(forced: Bool?, config: WMFFeatureConfigResponse.IOS?, currentVersion: String) -> Bool {
        if let forced {
            return forced
        }
        guard let config, config.webGamesEnabled == true else {
            return false
        }
        guard let minimum = config.webGamesMinVersion else {
            return true
        }
        return isVersion(currentVersion, atLeast: minimum)
    }

    /// The arm to present. Nothing assigns groups yet, so an unassigned build stays on the
    /// control arm, which offers no web game.
    public static var experimentGroup: WMFWebGamesExperimentGroup {
        WMFDeveloperSettingsDataController.shared.webGamesExperimentGroup ?? .control
    }

    /// The marketing version of the running app, which the minimum version is compared against.
    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Whether `version` is at least `minimum`, comparing dotted components numerically so that
    /// 7.10.0 is newer than 7.9.0. Missing components count as zero, and a component that is not a
    /// number counts as zero, which makes a malformed minimum apply no floor.
    static func isVersion(_ version: String, atLeast minimum: String) -> Bool {
        let current = version.split(separator: ".").map { Int($0) ?? 0 }
        let floor = minimum.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(current.count, floor.count) {
            let currentComponent = index < current.count ? current[index] : 0
            let floorComponent = index < floor.count ? floor[index] : 0
            if currentComponent != floorComponent {
                return currentComponent > floorComponent
            }
        }
        return true
    }
}
