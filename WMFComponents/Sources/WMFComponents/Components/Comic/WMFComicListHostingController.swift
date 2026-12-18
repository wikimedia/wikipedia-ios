import SwiftUI

public final class WMFComicListHostingController: WMFComponentHostingController<WMFComicListView>, WMFNavigationBarConfiguring {

    private let viewModel: WMFComicListViewModel

    public init(viewModel: WMFComicListViewModel) {
        self.viewModel = viewModel
        super.init(rootView: WMFComicListView(viewModel: viewModel))
        configureHidesBottomBarWhenPushed()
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
        let titleConfig = WMFNavigationBarTitleConfig(title: viewModel.title, customView: nil, alignment: .centerCompact)
        configureNavigationBar(
            titleConfig: titleConfig,
            closeButtonConfig: nil,
            profileButtonConfig: nil,
            tabsButtonConfig: nil,
            searchBarConfig: nil,
            hideNavigationBarOnScroll: false
        )
    }
}
