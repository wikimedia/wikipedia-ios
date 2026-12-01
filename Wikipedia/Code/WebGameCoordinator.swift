import UIKit
import WMF
import WMFComponents

/// Coordinator for a web game: presents it and handles leaving it for an article, the share sheet
/// or the app's sign-in flow.
@MainActor
final class WebGameCoordinator: NSObject, Coordinator {

    var navigationController: UINavigationController

    private let dataStore: MWKDataStore
    private let theme: Theme
    private let config: WMFWebGameConfig
    private weak var gameNavigationController: UINavigationController?

    init(navigationController: UINavigationController,
         dataStore: MWKDataStore,
         theme: Theme,
         config: WMFWebGameConfig) {
        self.navigationController = navigationController
        self.dataStore = dataStore
        self.theme = theme
        self.config = config
    }

    @discardableResult
    func start() -> Bool {
        let viewModel = WMFWebGameViewModel(config: config, isLoggedIn: isLoggedIn)
        viewModel.onOpenArticle = { [weak self] url in self?.openArticle(url) }
        viewModel.onShare = { [weak self] text, url in self?.share(text: text, url: url) }
        viewModel.onLogin = { [weak self] in self?.logIn() }
        viewModel.onClose = { [weak self] in self?.gameNavigationController?.dismiss(animated: true) }

        // Keep the game on screen behind the article, so back returns to the game-over screen.
        let gameNavigationController = WMFComponentNavigationController(
            rootViewController: WMFWebGameHostingController(viewModel: viewModel),
            modalPresentationStyle: .fullScreen
        )
        self.gameNavigationController = gameNavigationController
        navigationController.present(gameNavigationController, animated: true)
        return true
    }

    private var isLoggedIn: Bool {
        dataStore.authenticationManager.authStateIsPermanent
    }

    // MARK: - Sign-in

    private func logIn() {
        guard let gameNavigationController else { return }
        let loginCoordinator = LoginCoordinator(navigationController: gameNavigationController, theme: theme, loggingCategory: .game)
        loginCoordinator.loginSuccessCompletion = { [weak self] in
            self?.publishAuthState()
        }
        loginCoordinator.loginDismissedCompletion = { [weak self] in
            self?.publishAuthState()
        }
        loginCoordinator.start()
    }

    /// Tells the game whether the app is signed in, once the flow it opened has finished.
    private func publishAuthState() {
        guard let viewModel = (gameNavigationController?.viewControllers.first as? WMFWebGameHostingController)?.viewModel else {
            return
        }
        gameNavigationController?.presentedViewController?.dismiss(animated: true)
        viewModel.isLoggedIn = isLoggedIn
    }

    // MARK: - Navigation

    private func openArticle(_ url: URL) {
        guard let gameNavigationController else { return }
        // The game decides what is encyclopedic content; anything else keeps going to the browser.
        guard LinkCoordinator.destination(for: url) == .article else {
            UIApplication.shared.open(url)
            return
        }
        let articleCoordinator = ArticleCoordinator(
            navigationController: gameNavigationController,
            articleURL: url,
            dataStore: dataStore,
            theme: theme,
            source: .game,
            tabConfig: .appendArticleAndAssignCurrentTab
        )
        articleCoordinator.start()
    }

    private func share(text: String?, url: URL?) {
        var items: [Any] = []
        if let text { items.append(text) }
        if let url { items.append(url) }
        guard !items.isEmpty, let gameNavigationController else { return }

        let activityViewController = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let popover = activityViewController.popoverPresentationController {
            popover.sourceView = gameNavigationController.view
            popover.sourceRect = gameNavigationController.view.bounds
            popover.permittedArrowDirections = []
        }
        gameNavigationController.present(activityViewController, animated: true)
    }
}
