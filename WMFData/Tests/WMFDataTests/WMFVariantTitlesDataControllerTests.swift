import Foundation
import Testing
@testable import WMFData
@testable import WMFDataMocks

@Suite
struct WMFVariantTitlesDataControllerTests {

    private let taiwan = WMFProject.wikipedia(WMFLanguage(languageCode: "zh", languageVariantCode: "zh-Hant-TW"))
    private let hongKong = WMFProject.wikipedia(WMFLanguage(languageCode: "zh", languageVariantCode: "zh-Hant-HK"))

    private func makeController() -> WMFVariantTitlesDataController {
        WMFVariantTitlesDataController(basicService: WMFMockBasicService(jsonResourceName: "variant-titles-get"))
    }

    @Test
    func theVariantTitlesAreKeyedByTheTitlesAskedFor() async throws {
        let variantTitles = try await makeController().fetchVariantTitles(titles: ["软件", "计算机硬件"], project: taiwan)

        #expect(variantTitles["软件"] == "軟體")
        #expect(variantTitles["计算机硬件"] == "計算機硬體")
    }

    @Test
    func eachVariantGetsItsOwnTitle() async throws {
        let variantTitles = try await makeController().fetchVariantTitles(titles: ["软件"], project: hongKong)

        #expect(variantTitles["软件"] == "軟件")
    }

    /// Titles from Core Data have underscores, and the caller looks them up in display form.
    @Test
    func aTitleWithUnderscoresIsKeyedInDisplayForm() async throws {
        let variantTitles = try await makeController().fetchVariantTitles(titles: ["Linux_内核"], project: taiwan)

        #expect(variantTitles["Linux 内核"] == "Linux 核心")
    }

    /// The API capitalizes the first letter, so "iPhone" comes back as "IPhone".
    @Test
    func aTitleThatTheAPINormalizesIsKeyedByTheTitleAskedFor() async throws {
        let variantTitles = try await makeController().fetchVariantTitles(titles: ["iPhone"], project: taiwan)

        #expect(variantTitles["iPhone"] == "iPhone 手機")
        #expect(variantTitles["IPhone"] == nil)
    }

    @Test
    func aMissingPageHasNoVariantTitle() async throws {
        let variantTitles = try await makeController().fetchVariantTitles(titles: ["不存在的页面"], project: taiwan)

        #expect(variantTitles["不存在的页面"] == nil)
    }

    /// Without a variant the canonical title is the one to show, so nothing is fetched.
    @Test
    func aProjectWithoutAVariantNeedsNoRequest() async throws {
        let controller = WMFVariantTitlesDataController(basicService: WMFMockServiceNoInternetConnection())
        let english = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))

        let variantTitles = try await controller.fetchVariantTitles(titles: ["Cat"], project: english)

        #expect(variantTitles.isEmpty)
    }

    @Test
    func noTitlesNeedNoRequest() async throws {
        let controller = WMFVariantTitlesDataController(basicService: WMFMockServiceNoInternetConnection())

        let variantTitles = try await controller.fetchVariantTitles(titles: [], project: taiwan)

        #expect(variantTitles.isEmpty)
    }
}
