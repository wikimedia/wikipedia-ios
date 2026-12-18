import SwiftUI

public final class WMFImageViewerHostingController: WMFComponentHostingController<WMFImageViewerView>, WMFNavigationBarConfiguring {
    
    public var didTapClose: (@MainActor @Sendable () -> Void)?
    
    private let viewModel: WMFImageViewerViewModel
    
    public init(viewModel: WMFImageViewerViewModel) {
        self.viewModel = viewModel
        super.init(rootView: WMFImageViewerView(viewModel: viewModel))
    }
    
    @MainActor public required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func appEnvironmentDidChange() {
        super.appEnvironmentDidChange()
        configureNavigationBar()
    }
    
    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        
        configureNavigationBar()
    }
    
    private func configureNavigationBar() {
        let strings = viewModel.localizedStrings
        let titleView = WMFImageViewerTitleView(title: strings.title, subtitle: strings.subtitle)
        let titleConfig = WMFNavigationBarTitleConfig(title: strings.title, customView: titleView, alignment: .centerCompact)
        let closeConfig = WMFLargeCloseButtonConfig(
            imageType: .plainX,
            target: self,
            action: #selector(tappedClose),
            alignment: .leading
        )
        configureNavigationBar(
            titleConfig: titleConfig,
            closeButtonConfig: closeConfig,
            profileButtonConfig: nil,
            tabsButtonConfig: nil,
            searchBarConfig: nil,
            hideNavigationBarOnScroll: false
        )
        navigationItem.leftBarButtonItem?.accessibilityLabel = strings.closeAccessibilityLabel
    }
    
    @objc private func tappedClose() {
        didTapClose?()
    }
    
}
