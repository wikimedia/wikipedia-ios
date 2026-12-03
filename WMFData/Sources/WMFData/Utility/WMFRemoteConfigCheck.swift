import Foundation

/// Decides when the app fetches its remote config again. Like Android, the app fetches after an
/// interval, and also as soon as the app version changes: the cached config can come from an earlier
/// version, which reads different keys (for example `yirv2` instead of `yirv3`).
public enum WMFRemoteConfigCheck {

    public static func shouldCheck(lastCheckTime: TimeInterval, now: TimeInterval, interval: TimeInterval, lastCheckAppVersion: String?, appVersion: String) -> Bool {
        return lastCheckAppVersion != appVersion || (now - lastCheckTime) >= interval
    }

    /// Local builds all have build number 0, so the version string is part of the value too.
    public static func appVersion(infoDictionary: [String: Any]? = Bundle.main.infoDictionary) -> String {
        let shortVersion = infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let buildNumber = infoDictionary?["CFBundleVersion"] as? String ?? ""
        return "\(shortVersion) (\(buildNumber))"
    }
}
