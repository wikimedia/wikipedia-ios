import Foundation
import Testing
@testable import WMFData

@Suite
final class WMFWebGamesAvailabilityTests {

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
