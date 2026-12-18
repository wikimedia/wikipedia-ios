import UIKit
import WMFComponents
import WMFData

/// Opens the Revision History Comic (T445639).
@MainActor
final class ComicCoordinator: Coordinator {

    /// How the reader got to the comic. The comic open event needs it (T448984).
    enum Source {
        /// The Comic row in the profile menu (T448988).
        case profile
    }

    // MARK: Coordinator Protocol Properties

    var navigationController: UINavigationController

    // MARK: Properties

    private let source: Source

    // MARK: Lifecycle

    init(navigationController: UINavigationController, source: Source) {
        self.navigationController = navigationController
        self.source = source
    }

    // MARK: Coordinator Protocol Methods

    @discardableResult
    func start() -> Bool {
        let series = WMFComicDataController().comics?.series.first
        let episodes = (series?.episodes ?? []).enumerated().map { WMFComicListViewModel.Episode(id: $0.offset, title: $0.element.title) }
        // TODO: Not localized, will be finished when list view is complete (T448989)
        let viewModel = WMFComicListViewModel(title: series?.title ?? "Comic", episodes: episodes)
        let hostingController = WMFComicListHostingController(viewModel: viewModel)
        navigationController.pushViewController(hostingController, animated: true)
        return true
    }
}
