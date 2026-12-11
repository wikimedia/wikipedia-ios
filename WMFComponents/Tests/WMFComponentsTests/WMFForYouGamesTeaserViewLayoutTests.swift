import XCTest
@testable import WMFComponents

final class WMFForYouGamesTeaserViewLayoutTests: XCTestCase {

    // Spacing 16, title and button 140, min 110, max 192 on a compact width.

    func testCompactWidthKeepsTheDesignHeightWhenThereIsRoom() {
        let height = WMFForYouGamesTeaserView.eventCardHeight(availableHeight: 700, pageHeight: 852, isRegularWidth: false)
        XCTAssertEqual(height, 192)
    }

    func testCompactWidthShrinksSoTheButtonFits() {
        // (500 - 140 - 16) / 2 = 172
        let height = WMFForYouGamesTeaserView.eventCardHeight(availableHeight: 500, pageHeight: 667, isRegularWidth: false)
        XCTAssertEqual(height, 172)
    }

    func testRegularWidthPortraitUsesAThirdOfThePage() {
        // Third: (1133 - 32) / 3 = 367; fitted: (1000 - 156) / 2 = 422
        let height = WMFForYouGamesTeaserView.eventCardHeight(availableHeight: 1000, pageHeight: 1133, isRegularWidth: true)
        XCTAssertEqual(height, 367, accuracy: 0.5)
    }

    func testRegularWidthLandscapeShrinksSoTheButtonFits() {
        // Third: (744 - 32) / 3 = 237; fitted: (600 - 156) / 2 = 222
        let height = WMFForYouGamesTeaserView.eventCardHeight(availableHeight: 600, pageHeight: 744, isRegularWidth: true)
        XCTAssertEqual(height, 222)
    }

    func testNeverSmallerThanTheMinimum() {
        let height = WMFForYouGamesTeaserView.eventCardHeight(availableHeight: 200, pageHeight: 300, isRegularWidth: true)
        XCTAssertEqual(height, 110)
    }
}
