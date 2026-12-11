import TipKit
import SwiftUI
import WMFComponents
import WMFData
import WMFNativeLocalizations

/// Wrapper class to call TipKit APIs from Objective-C
@MainActor
@objc class WMFAppViewControllerTipWrapper: NSObject {
    
    fileprivate var tip = HistoryInSearchTip()
    fileprivate var tipObservationTask: Task<Void, Never>?
    weak var tooltipVC: TipUIPopoverViewController?

    fileprivate let newForYouModulesTip = NewForYouModulesTip()
    fileprivate var newForYouModulesTipObservationTask: Task<Void, Never>?
    fileprivate weak var newForYouModulesTipVC: TipUIPopoverViewController?
    fileprivate var homePopUpsArePending: (() -> Bool)?
    
    lazy var tabSearchTargetViewIPad: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = .clear
        return view
    }()
    
    private var tooltipEndDate: Date? {
        var dateComponents = DateComponents()
        dateComponents.month = 5
        dateComponents.day = 1
        dateComponents.year = 2026
        return Calendar.current.date(from: dateComponents)
    }
    
    @objc func listenForTooltips(appViewController: WMFAppViewController) {
        
        guard let endDate = tooltipEndDate,
              Date.now < endDate,
        (appViewController.viewControllers?.count ?? 0) == 5,
        let searchTabBarItem = appViewController.viewControllers?[4].tabBarItem else {
            return
        }
        
        // Only display on Explore
        guard appViewController.selectedIndex == 0,
        (appViewController.currentTabNavigationController?.viewControllers.count ?? 0) == 1 else {
            return
        }
        
        // It seems like tabBarItem does not have a recognizable frame on iPad for TipUIPopoverViewController to point to. We are going to add a fake view that is about the area of the center of the tab bar, and remove the popover arrows.

        var targetViewIPad: UIView? = nil
        if #available(iOS 18, *) {
            if UIDevice.current.userInterfaceIdiom == .pad {
                if tabSearchTargetViewIPad.superview == nil {
                    appViewController.view.addSubview(tabSearchTargetViewIPad)
                    NSLayoutConstraint.activate([
                        appViewController.view.centerXAnchor.constraint(equalTo: tabSearchTargetViewIPad.centerXAnchor, constant: 0),
                        appViewController.view.topAnchor.constraint(equalTo: tabSearchTargetViewIPad.topAnchor, constant: -150),
                        tabSearchTargetViewIPad.widthAnchor.constraint(equalToConstant: 1),
                        tabSearchTargetViewIPad.heightAnchor.constraint(equalToConstant: 1)
                    ])
                    targetViewIPad = tabSearchTargetViewIPad
                } else {
                    return
                }
            }
        }

        tipObservationTask =  Task { @MainActor [weak self, weak appViewController] in
            guard let self, let appViewController else { return }
            
            for await status in tip.statusUpdates {
                if status == .available {
                    
                    guard appViewController.presentedViewController == nil else { return }
                    
                    let popoverController = TipUIPopoverViewController(tip, sourceItem: targetViewIPad ?? searchTabBarItem)
                    popoverController.overrideUserInterfaceStyle = appViewController.theme.isDark ? .dark : .light
                    
                    if #available(iOS 18, *) {
                        if UIDevice.current.userInterfaceIdiom == .pad {
                            popoverController.view.tintColor = appViewController.theme.colors.secondaryText
                            popoverController.popoverPresentationController?.permittedArrowDirections = []
                        }
                    }
                    
                    self.tooltipVC = popoverController
                    appViewController.present(popoverController, animated: true) {
                        popoverController.presentationController?.delegate = self
                    }
                } else if case .invalidated = status {
                    tooltipVC?.presentationController?.delegate = nil
                    tooltipVC?.dismiss(animated: true)
                    tooltipVC = nil
                    self.tipObservationTask = nil
                    break
                }
            }
        }
    }
}

// MARK: - UIAdaptivePresentationControllerDelegate

extension WMFAppViewControllerTipWrapper: UIAdaptivePresentationControllerDelegate {
    public func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        if presentationController.presentedViewController is TipUIPopoverViewController {
            if presentationController.presentedViewController === newForYouModulesTipVC {
                newForYouModulesTip.invalidate(reason: .tipClosed)
            } else {
                tip.invalidate(reason: .tipClosed)
            }
        }
    }

    /// The tip stays a popover. Without this, a compact-width screen changes it into a sheet when a
    /// trait changes while the tip shows (for example, light to dark mode), because this delegate
    /// replaces the delegate of TipKit, which kept the popover.
    public func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle {
        return .none
    }
}


fileprivate struct HistoryInSearchTip: Tip {
    
    var title: Text {
        Text(WMFLocalizedString(
            "tip-history-in-search-title",
            value: "History moved to Search",
            comment: "Title for one-time tooltip informing users history has moved to search."
        ))
    }
    
    var message: Text? {
        Text(WMFLocalizedString(
            "tip-history-in-search-subtitle",
            value: "Find your reading history in the Search tab.",
            comment: "Subtitle for one-time tooltip informing users history has moved to search."
        ))
    }
    
    var image: SwiftUI.Image? {
        if #available(iOS 18, *) {
            if UIDevice.current.userInterfaceIdiom == .pad,
            let iconName = WMFSFSymbolIcon.magnifyingGlass.name {
                return Image(systemName: iconName)
            } else {
                return nil
            }
        }
        return nil
    }
}

// MARK: - New For You modules tip

extension WMFAppViewControllerTipWrapper {

    /// How long the tip waits before it shows. The other pop-ups of Home start in this time, and they go first.
    private static let newForYouModulesTipDelay: Duration = .seconds(2)

    /// Home calls this when it comes on screen and when it leaves.
    ///
    /// The tip points at the Home tab and announces the new For You modules (T444651). Its rule lets
    /// it show only while Home is on screen, to a reader who has the modules and used Home before
    /// them. TipKit stores that the reader closed the tip, so the tip never shows after that.
    ///
    /// - Parameter popUpsArePending: True while Home can still decide to show a pop-up of its own.
    func homeIsOnScreenDidChange(_ isOnScreen: Bool, appViewController: WMFAppViewController, popUpsArePending: @escaping () -> Bool) {
        homePopUpsArePending = popUpsArePending
        NewForYouModulesTip.canShow = isOnScreen && WMFHomeDataController.shared.isEligibleForNewForYouModulesTooltip()

        // The loop starts one time, and only for a reader who can see the tip.
        guard NewForYouModulesTip.canShow, newForYouModulesTipObservationTask == nil else { return }

        let tip = newForYouModulesTip
        newForYouModulesTipObservationTask = Task { [weak self, weak appViewController] in
            // An update only says that the status changed. The loop reads the status again after
            // each wait, because Home can leave the screen in that time.
            for await _ in tip.statusUpdates {
                // The tip tries again while a pop-up of Home is in the way.
                while tip.shouldDisplay, self?.newForYouModulesTipVC == nil {
                    try? await Task.sleep(for: Self.newForYouModulesTipDelay)
                    guard let self, let appViewController else { return }
                    guard tip.shouldDisplay else { break }
                    presentNewForYouModulesTip(tip, appViewController: appViewController)
                }

                guard let self else { return }

                if !tip.shouldDisplay {
                    dismissNewForYouModulesTip()
                    if case .invalidated = tip.status { return }
                }
            }
        }
    }

    /// Does nothing when the tip is on screen already, or when a pop-up of Home is in the way or can
    /// still come. The loop in `homeIsOnScreenDidChange` tries again.
    private func presentNewForYouModulesTip(_ tip: NewForYouModulesTip, appViewController: WMFAppViewController) {
        let homeIndex = WMFAppTabType.main.rawValue

        guard newForYouModulesTipVC == nil,
              appViewController.selectedIndex == homeIndex,
              (appViewController.currentTabNavigationController?.viewControllers.count ?? 0) == 1,
              appViewController.presentedViewController == nil,
              homePopUpsArePending?() != true,
              let viewControllers = appViewController.viewControllers,
              viewControllers.indices.contains(homeIndex) else {
            return
        }

        // Home is the selected tab here. On iOS 18 and later its `UITab` gives the popover the frame
        // of the Home button in the bottom tab bar and in the top tab bar of iPad. The `UITabBarItem`
        // has no frame in the top tab bar, so without the `UITab` the tip does not show on iPad.
        let sourceItem: any UIPopoverPresentationControllerSourceItem
        if #available(iOS 18, *), let homeTab = appViewController.selectedTab {
            sourceItem = homeTab
        } else if #available(iOS 18, *), UIDevice.current.userInterfaceIdiom == .pad {
            return
        } else {
            sourceItem = viewControllers[homeIndex].tabBarItem
        }

        // The loop above closes the tip when its status changes.
        let popoverController = TipUIPopoverViewController(tip, sourceItem: sourceItem) { action in
            guard action.id == NewForYouModulesTip.gotItActionID else { return }
            tip.invalidate(reason: .actionPerformed)
        }
        // The same value as the app: fixed for a theme that the reader selected, and unspecified for the
        // default theme, so the tip follows a change between light and dark mode while it shows.
        popoverController.overrideUserInterfaceStyle = appViewController.overrideUserInterfaceStyle

        newForYouModulesTipVC = popoverController
        appViewController.present(popoverController, animated: true) { [weak self] in
            popoverController.presentationController?.delegate = self
        }
    }

    private func dismissNewForYouModulesTip() {
        newForYouModulesTipVC?.presentationController?.delegate = nil
        newForYouModulesTipVC?.dismiss(animated: true)
        newForYouModulesTipVC = nil
    }
}

fileprivate struct NewForYouModulesTip: Tip {

    static let gotItActionID = "new-for-you-modules-tip-got-it"

    /// True while Home is on screen for a reader who can see the tip. It is not stored, so each launch starts with false.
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
