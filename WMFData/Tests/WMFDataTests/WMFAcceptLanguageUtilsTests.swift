import XCTest
@testable import WMFData

final class WMFAcceptLanguageUtilsTests: XCTestCase {

    func testTraditionalChineseTaiwanSendsLegacyCodeFirst() {
        XCTAssertEqual(WMFAcceptLanguageUtils.acceptLanguageHeaderValue(forLanguageVariantCode: "zh-Hant-TW"), "zh-tw,zh-Hant-TW;q=0.9")
    }

    func testSimplifiedChineseMainlandSendsLegacyCodeFirst() {
        XCTAssertEqual(WMFAcceptLanguageUtils.acceptLanguageHeaderValue(forLanguageVariantCode: "zh-Hans-CN"), "zh-cn,zh-Hans-CN;q=0.9")
    }

    func testChineseScriptOnlyVariantSendsOnlyBCP47Code() {
        XCTAssertEqual(WMFAcceptLanguageUtils.acceptLanguageHeaderValue(forLanguageVariantCode: "zh-Hant"), "zh-Hant")
    }

    func testSerbianLatinSendsOnlyBCP47Code() {
        XCTAssertEqual(WMFAcceptLanguageUtils.acceptLanguageHeaderValue(forLanguageVariantCode: "sr-Latn"), "sr-Latn")
    }

    func testLanguageCodesWithoutVariantsAreUnchanged() {
        for languageCode in ["en", "de", "zh"] {
            XCTAssertEqual(WMFAcceptLanguageUtils.acceptLanguageHeaderValue(forLanguageVariantCode: languageCode), languageCode)
        }
    }

    // MARK: - MediaWiki variant codes

    func testMediaWikiCodesOfTheChineseVariants() {
        XCTAssertEqual(WMFAcceptLanguageUtils.mediaWikiLanguageVariantCode(forLanguageVariantCode: "zh-Hant-TW"), "zh-tw")
        XCTAssertEqual(WMFAcceptLanguageUtils.mediaWikiLanguageVariantCode(forLanguageVariantCode: "zh-Hans-CN"), "zh-cn")
        XCTAssertEqual(WMFAcceptLanguageUtils.mediaWikiLanguageVariantCode(forLanguageVariantCode: "zh-Hant-HK"), "zh-hk")
        XCTAssertEqual(WMFAcceptLanguageUtils.mediaWikiLanguageVariantCode(forLanguageVariantCode: "zh-Hans"), "zh-hans")
    }

    func testMediaWikiCodesOfTheSerbianVariants() {
        XCTAssertEqual(WMFAcceptLanguageUtils.mediaWikiLanguageVariantCode(forLanguageVariantCode: "sr-Cyrl"), "sr-ec")
        XCTAssertEqual(WMFAcceptLanguageUtils.mediaWikiLanguageVariantCode(forLanguageVariantCode: "sr-Latn"), "sr-el")
    }

    func testMediaWikiCodesOfOtherVariantsAreLowercase() {
        XCTAssertEqual(WMFAcceptLanguageUtils.mediaWikiLanguageVariantCode(forLanguageVariantCode: "kk-Cyrl"), "kk-cyrl")
        XCTAssertEqual(WMFAcceptLanguageUtils.mediaWikiLanguageVariantCode(forLanguageVariantCode: "zh-tw"), "zh-tw")
    }

    // MARK: - Variant titles

    /// The API keys `varianttitles` by MediaWiki codes, and the app stores BCP 47 codes.
    func testTheVariantTitleIsFoundByTheAppVariantCode() {
        let variantTitles = ["zh-hans": "计算机硬件", "zh-hant": "計算機硬件", "zh-tw": "計算機硬體"]
        XCTAssertEqual(WMFAcceptLanguageUtils.variantTitle(in: variantTitles, languageVariantCode: "zh-Hant-TW"), "計算機硬體")
        XCTAssertEqual(WMFAcceptLanguageUtils.variantTitle(in: variantTitles, languageVariantCode: "zh-Hans"), "计算机硬件")
        XCTAssertEqual(WMFAcceptLanguageUtils.variantTitle(in: variantTitles, languageVariantCode: "zh-tw"), "計算機硬體")
    }

    func testThereIsNoVariantTitleWithoutAMatch() {
        XCTAssertNil(WMFAcceptLanguageUtils.variantTitle(in: ["zh-hans": "软件"], languageVariantCode: "zh-Hant-TW"))
        XCTAssertNil(WMFAcceptLanguageUtils.variantTitle(in: ["zh-tw": ""], languageVariantCode: "zh-Hant-TW"))
        XCTAssertNil(WMFAcceptLanguageUtils.variantTitle(in: ["zh-tw": "軟體"], languageVariantCode: nil))
        XCTAssertNil(WMFAcceptLanguageUtils.variantTitle(in: nil, languageVariantCode: "zh-Hant-TW"))
    }
}
