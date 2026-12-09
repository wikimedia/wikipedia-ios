import XCTest
import WMFData
@testable import Wikipedia

/// While the new For You modules are on, the Community feed leaves out the cards they replace:
/// Random (Random article module) and Places (Places of interest module).
final class WMFContentGroupKindFeedCustomizationTests: XCTestCase {

    private let replacedKinds: Set<WMFContentGroupKind> = [.random, .location, .locationPlaceholder]

    func testCommunityKeepsRandomAndPlacesWithoutTheNewModules() {
        let settingsKinds = WMFContentGroupKind.communityFeedCardKinds(newForYouModulesAreAvailable: false)
        XCTAssertTrue(settingsKinds.contains(.random))
        XCTAssertTrue(settingsKinds.contains(.location))

        let excludedKinds = WMFContentGroupKind.kindsExcludedFromCommunityFeed(newForYouModulesAreAvailable: false)
        XCTAssertEqual(excludedKinds, [.relatedPages])
    }

    func testCommunityLeavesOutRandomAndPlacesWithTheNewModules() {
        let settingsKinds = WMFContentGroupKind.communityFeedCardKinds(newForYouModulesAreAvailable: true)
        XCTAssertTrue(Set(settingsKinds).isDisjoint(with: replacedKinds))
        XCTAssertTrue(settingsKinds.contains(.news), "The other cards stay")

        let excludedKinds = Set(WMFContentGroupKind.kindsExcludedFromCommunityFeed(newForYouModulesAreAvailable: true))
        XCTAssertEqual(excludedKinds, replacedKinds.union([.relatedPages]))
    }
}
