import Foundation
import Testing
@testable import WMFData

@Suite
struct URLAPITests {

    private let project = WMFProject.wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil))

    // MARK: - String.percentEncodedPageTitleForPathComponents

    @Test func percentEncodedPageTitleReplacesSpacesWithUnderscores() {
        #expect("San Francisco".percentEncodedPageTitleForPathComponents == "San_Francisco")
    }

    @Test func percentEncodedPageTitleEncodesSlash() {
        #expect("AC/DC".percentEncodedPageTitleForPathComponents == "AC%2FDC")
    }

    @Test func percentEncodedPageTitleEncodesReservedCharacters() {
        #expect("What?".percentEncodedPageTitleForPathComponents == "What%3F")
        #expect("C#".percentEncodedPageTitleForPathComponents == "C%23")
    }

    @Test func percentEncodedPageTitleComposesBeforeEncoding() {
        #expect("Beyonce\u{0301}".percentEncodedPageTitleForPathComponents == "Beyonc%C3%A9")
    }

    // MARK: - URL.mediaWikiRestAPIURL

    @Test func mediaWikiRestAPIURLKeepsSlashTitleInOneSegment() throws {
        let url = try #require(URL.mediaWikiRestAPIURL(project: project, additionalPathComponents: ["attribution", "v0-beta", "pages", "AC/DC", "signals"]))
        #expect(url.absoluteString == "https://en.wikipedia.org/w/rest.php/attribution/v0-beta/pages/AC%2FDC/signals")
    }

    @Test func mediaWikiRestAPIURLEncodesReservedCharacters() throws {
        let url = try #require(URL.mediaWikiRestAPIURL(project: project, additionalPathComponents: ["growthexperiments", "v0", "user-impact", "#123"]))
        #expect(url.absoluteString == "https://en.wikipedia.org/w/rest.php/growthexperiments/v0/user-impact/%23123")
    }

    // MARK: - URL.wikimediaRestAPIURL

    @Test(arguments: [("yue", "zh-yue"), ("be-x-old", "be-tarask"), ("mo", "ro"), ("zh-yue", "zh-yue"), ("en", "en")])
    func wikimediaRestAPIURLUsesCurrentHostForLegacyLanguageCode(languageCode: String, expectedLanguageCode: String) throws {
        let project = WMFProject.wikipedia(WMFLanguage(languageCode: languageCode, languageVariantCode: nil))
        let url = try #require(URL.wikimediaRestAPIURL(project: project, additionalPathComponents: ["page", "summary", "Test"]))
        #expect(url.absoluteString == "https://\(expectedLanguageCode).wikipedia.org/api/rest_v1/page/summary/Test")
    }

    @Test func wikimediaRestAPIURLKeepsHostOfOtherProjects() throws {
        let url = try #require(URL.wikimediaRestAPIURL(project: .commons, additionalPathComponents: ["page", "summary", "Test"]))
        #expect(url.absoluteString == "https://commons.wikimedia.org/api/rest_v1/page/summary/Test")
    }

    // MARK: - WMFLanguage.currentWikipediaHost

    @Test func currentWikipediaHostKeepsHostOutsideWikipedia() {
        #expect(WMFLanguage.currentWikipediaHost(for: "yue.wiktionary.org") == "yue.wiktionary.org")
        #expect(WMFLanguage.currentWikipediaHost(for: "wikimedia.org") == "wikimedia.org")
    }
}
