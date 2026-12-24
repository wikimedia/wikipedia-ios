import UIKit
import WMFComponents
import WMFData
import WMFNativeLocalizations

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
        let comicDataController = WMFComicDataController()
        let series = comicDataController.comics?.series.first
        let releasedEpisodes = series.map { comicDataController.releasedEpisodes(in: $0) } ?? []
        let episodes = releasedEpisodes.enumerated().map { WMFComicListViewModel.Episode(id: $0.offset, title: $0.element.title) }
        // TODO: Not localized, will be finished when list view is complete (T448989)
        let viewModel = WMFComicListViewModel(title: series?.title ?? "Comic", episodes: episodes)
        viewModel.didTapEpisode = { [weak self] episode in
            guard let self, releasedEpisodes.indices.contains(episode.id) else {
                return
            }
            showImageViewer(for: releasedEpisodes[episode.id], seriesTitle: series?.title)
        }
        let hostingController = WMFComicListHostingController(viewModel: viewModel)
        navigationController.pushViewController(hostingController, animated: true)
        return true
    }

    // MARK: Private

    private func showImageViewer(for episode: WMFComicsConfig.Episode, seriesTitle: String?) {
        var urls: [String: URL] = [:]
        var images: [WMFImageViewerViewModel.Image] = []
        for (index, page) in episode.pages.enumerated() {
            let id = String(index)
            urls[id] = page.imageURL
            images.append(WMFImageViewerViewModel.Image(id: id, altText: page.altText))
        }
        let strings = WMFImageViewerViewModel.LocalizedStrings(title: episode.title, subtitle: seriesTitle, closeAccessibilityLabel: CommonStrings.closeButtonAccessibilityLabel)
        let viewModel = WMFImageViewerViewModel(images: images, localizedStrings: strings, imageProvider: ComicImageProvider(urls: urls))
        viewModel.didFailToLoadImage = { error in
            // WMFServiceError has no readable description. RequestError shows the HTTP status code.
            let displayError: Error
            switch error {
            case WMFServiceError.invalidHttpResponse(let statusCode?):
                displayError = RequestError.http(statusCode)
            case is WMFServiceError:
                displayError = RequestError.unexpectedResponse
            default:
                displayError = error
            }
            WMFToastManager.sharedInstance.showErrorAlert(displayError, sticky: false, dismissPreviousToasts: true)
        }
        let hostingController = WMFImageViewerHostingController(viewModel: viewModel)
        let imageViewerNavigationController = WMFComponentNavigationController(rootViewController: hostingController, modalPresentationStyle: .fullScreen)
        hostingController.didTapClose = { [weak imageViewerNavigationController] in
            imageViewerNavigationController?.dismiss(animated: true)
        }
        navigationController.present(imageViewerNavigationController, animated: true)
    }
}

private struct ComicImageProvider: WMFImageViewerImageProviding {
    let urls: [String: URL]

    func imageData(for imageID: String) async throws -> Data {
        guard let url = urls[imageID] else {
            throw URLError(.badURL)
        }
        return try await WMFImageDataController.shared.fetchImageData(url: url)
    }
}
