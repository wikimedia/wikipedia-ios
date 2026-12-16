import SwiftUI

public final class WMFImageViewerHostingController: WMFComponentHostingController<WMFImageViewerView>, WMFNavigationBarConfiguring {
    
    public var didTapClose: (@MainActor () -> Void)?
    
    public init(viewModel: WMFImageViewerViewModel) {
        super.init(rootView: WMFImageViewerView(viewModel: viewModel))
    }
    
    @MainActor public required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        
        configureNavigationBar()
    }
    
    private func configureNavigationBar() {
        let titleConfig = WMFNavigationBarTitleConfig(title: "", customView: nil, alignment: .hidden)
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
    }
    
    @objc private func tappedClose() {
        didTapClose?()
    }
    
}
