import Foundation
import Testing
@testable import WMFData

struct WMFRemoteConfigCheckTests {

    private let interval: TimeInterval = 3 * 60 * 60
    private let lastCheckTime: TimeInterval = 1_000_000

    private func shouldCheck(after elapsed: TimeInterval, lastCheckAppVersion: String?, appVersion: String) -> Bool {
        WMFRemoteConfigCheck.shouldCheck(lastCheckTime: lastCheckTime, now: lastCheckTime + elapsed, interval: interval, lastCheckAppVersion: lastCheckAppVersion, appVersion: appVersion)
    }

    @Test
    func theSameVersionWaitsForTheInterval() {
        #expect(shouldCheck(after: 60, lastCheckAppVersion: "2026.12.02 (6219)", appVersion: "2026.12.02 (6219)") == false)
        #expect(shouldCheck(after: interval - 1, lastCheckAppVersion: "2026.12.02 (6219)", appVersion: "2026.12.02 (6219)") == false)
        #expect(shouldCheck(after: interval, lastCheckAppVersion: "2026.12.02 (6219)", appVersion: "2026.12.02 (6219)"))
    }

    /// The case from the 2026.11.30 hotfix: the old version fetched minutes before the update.
    @Test
    func anUpdateChecksAtOnce() {
        #expect(shouldCheck(after: 60, lastCheckAppVersion: "2026.11.24 (6217)", appVersion: "2026.11.30 (6218)"))
    }

    /// A version that did not save its version yet, such as every version before this change.
    @Test
    func aMissingVersionChecksAtOnce() {
        #expect(shouldCheck(after: 60, lastCheckAppVersion: nil, appVersion: "2026.12.02 (6219)"))
    }

    /// For example, a TestFlight build installed over a newer local build.
    @Test
    func anOlderVersionChecksAtOnce() {
        #expect(shouldCheck(after: 60, lastCheckAppVersion: "2026.12.02 (6220)", appVersion: "2026.12.02 (6219)"))
    }

    /// A clock that moved back keeps the old behavior: no check until the interval passes.
    @Test
    func aClockThatMovedBackDoesNotCheck() {
        #expect(shouldCheck(after: -60, lastCheckAppVersion: "2026.12.02 (6219)", appVersion: "2026.12.02 (6219)") == false)
    }

    @Test
    func theAppVersionHasTheVersionAndTheBuildNumber() {
        let version = WMFRemoteConfigCheck.appVersion(infoDictionary: ["CFBundleShortVersionString": "2026.12.02", "CFBundleVersion": "6219"])

        #expect(version == "2026.12.02 (6219)")
    }

    @Test
    func eachPartOfTheAppVersionCounts() {
        let base = WMFRemoteConfigCheck.appVersion(infoDictionary: ["CFBundleShortVersionString": "2026.12.02", "CFBundleVersion": "6219"])
        let newBuild = WMFRemoteConfigCheck.appVersion(infoDictionary: ["CFBundleShortVersionString": "2026.12.02", "CFBundleVersion": "6220"])
        // Local builds all have build number 0, so only the version string changes.
        let localBuild = WMFRemoteConfigCheck.appVersion(infoDictionary: ["CFBundleShortVersionString": "2026.11.30", "CFBundleVersion": "0"])
        let newLocalBuild = WMFRemoteConfigCheck.appVersion(infoDictionary: ["CFBundleShortVersionString": "2026.12.02", "CFBundleVersion": "0"])

        #expect(base != newBuild)
        #expect(localBuild != newLocalBuild)
    }

    @Test
    func missingInfoKeysGiveAStableValue() {
        #expect(WMFRemoteConfigCheck.appVersion(infoDictionary: nil) == " ()")
        #expect(WMFRemoteConfigCheck.appVersion(infoDictionary: [:]) == WMFRemoteConfigCheck.appVersion(infoDictionary: nil))
    }
}
