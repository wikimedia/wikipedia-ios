import Foundation
import Testing
import UIKit
@testable import Wikipedia

/// The tests run one at a time. Each test makes a temporary data store. When the tests ran in
/// parallel, the save of the article scroll position sometimes caused a crash of the test host.
@Suite(.serialized)
struct ArticleViewControllerTests {

    @Test
    func webContentProcessRecoveryNavigationPolicy() {
        #expect(ArticleViewController.shouldAllowNavigation(type: .backForward))
        #expect(ArticleViewController.shouldAllowNavigation(type: .reload))
        #expect(ArticleViewController.shouldAllowNavigation(type: .other))
        #expect(!ArticleViewController.shouldAllowNavigation(type: .linkActivated))
        #expect(!ArticleViewController.shouldAllowNavigation(type: .formSubmitted))
        #expect(!ArticleViewController.shouldAllowNavigation(type: .formResubmitted))
    }

    @MainActor
    @Test
    func articleVCAccessesSchemeHandler() async throws {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            ArticleTestHelpers.setupWithNetworkFixtures {
                continuation.resume()
            }
        }
        defer {
            ArticleTestHelpers.tearDownNetworkFixtures()
        }

        // test that articleVC converts articleURL to proper scheme and sets up SchemeHandler to ensure it is accessed during a load
        let dataStore = await withCheckedContinuation { (continuation: CheckedContinuation<MWKDataStore, Never>) in
            MWKDataStore.createTemporaryDataStore { result in
                continuation.resume(returning: result)
            }
        }

        let theme = Theme.light
        let url = try #require(URL(string: "https://en.wikipedia.org/wiki/Dog"))
        let schemeHandler = MockSchemeHandler(scheme: "app", session: dataStore.session)
        let articleVC = try #require(ArticleViewController(articleURL: url, dataStore: dataStore, theme: theme, source: .undefined, schemeHandler: schemeHandler))
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            articleVC.initialSetupCompletion = {
                continuation.resume()
            }

            UIApplication.shared.workaroundKeyWindow?.rootViewController = articleVC
        }

        #expect(schemeHandler.accessed, "SchemeHandler was not accessed during article load.")

        UIApplication.shared.workaroundKeyWindow?.rootViewController = nil
        // `viewWillDisappear` saves the scroll position in the completion of a JavaScript call.
        // The web view completes its JavaScript calls in order. Wait for a second call, so that
        // the save completes before the data store goes away.
        _ = try? await articleVC.webView.evaluateJavaScript("0")
        dataStore.clearTemporaryCache()
        dataStore.session.teardown()
    }

    /// An article view controller whose view is not loaded, so nothing loads from the network.
    @MainActor
    private func makeArticleViewController() async throws -> (ArticleViewController, MWKDataStore) {
        let dataStore = await withCheckedContinuation { (continuation: CheckedContinuation<MWKDataStore, Never>) in
            MWKDataStore.createTemporaryDataStore { result in
                continuation.resume(returning: result)
            }
        }
        let url = try #require(URL(string: "https://en.wikipedia.org/wiki/Dog#History"))
        let articleViewController = try #require(ArticleViewController(articleURL: url, dataStore: dataStore, theme: .light, source: .undefined))
        return (articleViewController, dataStore)
    }

    @MainActor
    private func tearDown(_ dataStore: MWKDataStore) {
        dataStore.clearTemporaryCache()
        dataStore.session.teardown()
    }

    @MainActor
    @Test
    func hiddenWebViewShowsTheLoadingIndicator() async throws {
        let (articleViewController, dataStore) = try await makeArticleViewController()
        defer { tearDown(dataStore) }

        articleViewController.setWebViewHidden(true, animated: false)
        #expect(articleViewController.isWebViewHidden)
        #expect(articleViewController.loadingIndicator.isAnimating)

        articleViewController.setWebViewHidden(false, animated: false)
        #expect(!articleViewController.isWebViewHidden)
        #expect(!articleViewController.loadingIndicator.isAnimating)
    }

    @MainActor
    @Test
    func loadFailureShowsTheHiddenWebView() async throws {
        let (articleViewController, dataStore) = try await makeArticleViewController()
        defer { tearDown(dataStore) }

        articleViewController.setWebViewHidden(true, animated: false)
        articleViewController.handleArticleLoadFailure(with: RequestError.unknown, showEmptyView: false)

        #expect(!articleViewController.isWebViewHidden)
        #expect(!articleViewController.loadingIndicator.isAnimating)
    }
}
