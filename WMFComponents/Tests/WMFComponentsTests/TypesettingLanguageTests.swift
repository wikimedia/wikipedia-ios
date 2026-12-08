import SwiftUI
import XCTest
@testable import WMFComponents

final class TypesettingLanguageTests: XCTestCase {

    func testLanguageCodeGivesAnExplicitLanguage() {
        XCTAssertEqual(TypesettingLanguage.forLanguageCode("ja"), TypesettingLanguage.explicit(Locale.Language(identifier: "ja")))
    }

    func testNoLanguageCodeGivesTheAutomaticLanguage() {
        XCTAssertEqual(TypesettingLanguage.forLanguageCode(nil), TypesettingLanguage.automatic)
    }
}
