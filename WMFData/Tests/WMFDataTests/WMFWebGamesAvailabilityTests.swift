import Foundation
import Testing
@testable import WMFData

@Suite
final class WMFWebGamesAvailabilityTests {

    private func config(webGamesEnabled: Bool?, minimumVersion: String? = nil) -> WMFFeatureConfigResponse.IOS {
        WMFFeatureConfigResponse.IOS(
            hCaptcha: nil,
            webGamesEnabled: webGamesEnabled,
            webGamesMinVersion: minimumVersion
        )
    }

    @Test func gamesAreDisabledWithoutAConfig() {
        #expect(!WMFWebGamesAvailability.isEnabled(forced: nil, config: nil, currentVersion: "7.9.0"))
    }

    @Test func gamesRequireAnExplicitRemoteTrue() {
        #expect(!WMFWebGamesAvailability.isEnabled(forced: nil, config: config(webGamesEnabled: nil), currentVersion: "7.9.0"))
        #expect(!WMFWebGamesAvailability.isEnabled(forced: nil, config: config(webGamesEnabled: false), currentVersion: "7.9.0"))
        #expect(WMFWebGamesAvailability.isEnabled(forced: nil, config: config(webGamesEnabled: true), currentVersion: "7.9.0"))
    }

    @Test func developerOverrideTakesPrecedence() {
        #expect(WMFWebGamesAvailability.isEnabled(forced: true, config: nil, currentVersion: "7.9.0"))
        #expect(!WMFWebGamesAvailability.isEnabled(forced: false, config: config(webGamesEnabled: true), currentVersion: "7.9.0"))
    }

    @Test func remoteMinimumVersionStillAppliesWhenEnabled() {
        #expect(!WMFWebGamesAvailability.isEnabled(forced: nil, config: config(webGamesEnabled: true, minimumVersion: "8.0.0"), currentVersion: "7.9.0"))
        #expect(WMFWebGamesAvailability.isEnabled(forced: nil, config: config(webGamesEnabled: true, minimumVersion: "7.9.0"), currentVersion: "7.9.0"))
    }

    @Test func equalVersionsAreSupported() {
        #expect(WMFWebGamesAvailability.isVersion("7.9.0", atLeast: "7.9.0"))
    }

    @Test func newerVersionIsSupported() {
        #expect(WMFWebGamesAvailability.isVersion("7.9.1", atLeast: "7.9.0"))
        #expect(WMFWebGamesAvailability.isVersion("7.10.0", atLeast: "7.9.0"))
        #expect(WMFWebGamesAvailability.isVersion("8.0.0", atLeast: "7.9.0"))
    }

    @Test func olderVersionIsNotSupported() {
        #expect(!WMFWebGamesAvailability.isVersion("7.8.9", atLeast: "7.9.0"))
        #expect(!WMFWebGamesAvailability.isVersion("7.9", atLeast: "7.10.0"))
        #expect(!WMFWebGamesAvailability.isVersion("6.9.9", atLeast: "7.0.0"))
    }

    @Test func missingComponentsCountAsZero() {
        #expect(WMFWebGamesAvailability.isVersion("7.9", atLeast: "7.9.0"))
        #expect(WMFWebGamesAvailability.isVersion("7.9.0.0", atLeast: "7.9"))
        #expect(!WMFWebGamesAvailability.isVersion("7.9", atLeast: "7.9.1"))
    }

    @Test func malformedMinimumAppliesNoFloor() {
        #expect(WMFWebGamesAvailability.isVersion("7.9.0", atLeast: "not-a-version"))
        #expect(WMFWebGamesAvailability.isVersion("1.0", atLeast: ""))
    }
}
