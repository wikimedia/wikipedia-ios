import TipKit
import SwiftUI
import WMFNativeLocalizations

/// Presents the TipKit tip that points at the Home tab and announces the new For You modules (T444651).
///
/// This class only presents. Its owner decides whether the reader may see the tip, and says so with
/// `update(canShow:in:canPresentNow:)`. TipKit stores that the reader closed the tip, so the tip
/// never shows after that.
@MainActor
final class NewForYouModulesTipPresenter: NSObject {

    /// How long the tip waits before it shows, and before it tries again when it could not show.
    private static let waitBeforePresenting: Duration = .seconds(2)

    /// Each try that fails doubles the wait, up to this value.
    private static let longestWaitBeforePresenting: Duration = .seconds(16)

    private let tip = NewForYouModulesTip()
    private let homeTabIndex: Int

    private weak var tabBarController: UITabBarController?
    /// The last value from the owner. TipKit applies a change of its rule after a delay, so `present()` reads this.
    private var canShow = false
    private var canPresentNow: @MainActor @Sendable () -> Bool = { true }
    private var observationTask: Task<Void, Never>?
    private weak var tipViewController: TipUIPopoverViewController?

    init(homeTabIndex: Int) {
        self.homeTabIndex = homeTabIndex
        super.init()
    }

    deinit {
        observationTask?.cancel()
    }

    /// - Parameters:
    ///   - canShow: True while Home is on screen for a reader who may see the tip.
    ///   - tabBarController: The tab bar controller that presents the tip.
    ///   - canPresentNow: False while another pop-up is in the way or can still come. The tip waits and asks again.
    func update(canShow: Bool, in tabBarController: UITabBarController?, canPresentNow: @escaping @MainActor @Sendable () -> Bool) {
        self.canShow = canShow
        self.tabBarController = tabBarController
        self.canPresentNow = canPresentNow
        NewForYouModulesTip.canShow = canShow

        // The loop starts one time, and only for a reader who may see the tip.
        guard canShow, observationTask == nil else { return }

        let tip = tip
        observationTask = Task { [weak self] in
            // An update only says that the status changed. The loop reads the status again after
            // each wait, because Home can leave the screen in that time.
            for await _ in tip.statusUpdates {
                // UIKit does not tell a presenter when another pop-up closes, so the tip asks again.
                // The wait grows, and the tip stops asking when it cannot show at all. The next
                // change of status starts again.
                var wait = Self.waitBeforePresenting
                while tip.shouldDisplay, self?.tipViewController == nil {
                    try? await Task.sleep(for: wait)
                    guard let self, !Task.isCancelled else { return }
                    guard tip.shouldDisplay, present() else { break }
                    wait = min(wait * 2, Self.longestWaitBeforePresenting)
                }

                guard let self else { return }

                if !tip.shouldDisplay {
                    dismiss()
                    if case .invalidated = tip.status { return }
                }
            }
        }
    }

    /// - Returns: False when the tip cannot show at all, so another try has no use.
    private func present() -> Bool {
        guard tipViewController == nil,
              canShow,
              let tabBarController,
              tabBarController.selectedIndex == homeTabIndex,
              tabBarController.presentedViewController == nil,
              canPresentNow() else {
            return true
        }

        // Home is the selected tab here. On iOS 18 and later its `UITab` gives the popover the frame
        // of the Home button in the bottom tab bar and in the top tab bar of iPad. The `UITabBarItem`
        // has no frame in the top tab bar, so without the `UITab` the tip does not show on iPad.
        let sourceItem: any UIPopoverPresentationControllerSourceItem
        if #available(iOS 18, *), let homeTab = tabBarController.selectedTab {
            sourceItem = homeTab
        } else if #available(iOS 18, *), UIDevice.current.userInterfaceIdiom == .pad {
            return false
        } else if let homeTabBarItem = tabBarController.selectedViewController?.tabBarItem {
            sourceItem = homeTabBarItem
        } else {
            return false
        }

        // The loop in `update` closes the tip when its status changes.
        let popoverController = TipUIPopoverViewController(tip, sourceItem: sourceItem) { [tip] action in
            guard action.id == NewForYouModulesTip.gotItActionID else { return }
            tip.invalidate(reason: .actionPerformed)
        }
        // The same value as the app: fixed for a theme that the reader selected, and unspecified for the
        // default theme, so the tip follows a change between light and dark mode while it shows.
        popoverController.overrideUserInterfaceStyle = tabBarController.overrideUserInterfaceStyle

        tipViewController = popoverController
        tabBarController.present(popoverController, animated: true) { [weak self] in
            popoverController.presentationController?.delegate = self
        }
        return true
    }

    private func dismiss() {
        tipViewController?.presentationController?.delegate = nil
        tipViewController?.dismiss(animated: true)
        tipViewController = nil
    }
}

// MARK: - UIAdaptivePresentationControllerDelegate

extension NewForYouModulesTipPresenter: UIAdaptivePresentationControllerDelegate {

    /// The reader closed the tip with a tap outside it.
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        guard presentationController.presentedViewController === tipViewController else { return }
        tip.invalidate(reason: .tipClosed)
    }

    /// The tip stays a popover. Without this, a compact-width screen changes it into a sheet when a
    /// trait changes while the tip shows (for example, light to dark mode), because this delegate
    /// replaces the delegate of TipKit, which kept the popover.
    func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle {
        return .none
    }
}

// MARK: - Tip

private struct NewForYouModulesTip: Tip {

    static let gotItActionID = "new-for-you-modules-tip-got-it"

    /// True while Home is on screen for a reader who may see the tip. It is not stored, so each launch starts with false.
    @Parameter(.transient)
    static var canShow: Bool = false

    var rules: [Rule] {
        [#Rule(Self.$canShow) { $0 }]
    }

    var title: Text {
        Text(WMFLocalizedString(
            "new-for-you-modules-tip-title",
            value: "New Home Feed Modules",
            comment: "Title of the one-time tooltip that points at the Home tab. It tells readers who used Home before that the feed has new modules."
        ))
    }

    var message: Text? {
        Text(WMFLocalizedString(
            "new-for-you-modules-tip-message",
            value: "\"Random Article\", \"Games\", and \"Places of Interest\" are available in For You.",
            comment: "Message of the one-time tooltip that points at the Home tab. \"Random Article\", \"Games\" and \"Places of Interest\" are names of modules in the Home feed. \"For You\" is the name of a tab in the Home feed."
        ))
    }

    // `Tips.Action` in full, because the app has an `Action` type of its own.
    var actions: [Tips.Action] {
        [Tips.Action(id: Self.gotItActionID, title: CommonStrings.gotItButtonTitle)]
    }
}
