import UIKit
import WMFComponents
import WMFData
import WMFNativeLocalizations

/// Presents the image viewer with sample images. Developer Settings uses it until a real feature does.
final class ImageViewerDemoCoordinator: Coordinator {

    let navigationController: UINavigationController

    init(navigationController: UINavigationController) {
        self.navigationController = navigationController
    }

    @discardableResult
    func start() -> Bool {
        let urls: [String: URL] = [
            "skulls": URL(string: "https://upload.wikimedia.org/wikipedia/commons/2/21/Wild-domestic-hybrid_cat_skulls.png")!,
            "tomb": URL(string: "https://upload.wikimedia.org/wikipedia/commons/9/9e/Tomb_of_Nakht_%287%29.jpg")!,
            "anatomy": URL(string: "https://thumb.wikimedia.org/wikipedia/commons/thumb/5/5a/Scheme_cat_anatomy.svg/960px-Scheme_cat_anatomy.svg.png")!
        ]
        let images: [WMFImageViewerViewModel.Image] = [
            WMFImageViewerViewModel.Image(id: "skulls", altText: "Cat skulls"),
            WMFImageViewerViewModel.Image(id: "tomb", altText: "Cat tomb"),
            WMFImageViewerViewModel.Image(id: "anatomy", altText: "Cat anatomy")
        ]
        let viewModel = WMFImageViewerViewModel(images: images, localizedStrings: .init(title: "Title", subtitle: "Subtitle", closeAccessibilityLabel: CommonStrings.closeButtonAccessibilityLabel), imageProvider: DemoImageProvider(urls: urls))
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
        return true
    }
}

private struct DemoImageProvider: WMFImageViewerImageProviding {
    let urls: [String: URL]

    func imageData(for imageID: String) async throws -> Data {
        guard let url = urls[imageID] else {
            throw URLError(.badURL)
        }
        return try await WMFImageDataController.shared.fetchImageData(url: url)
    }
}
