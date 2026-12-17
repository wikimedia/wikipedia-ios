import UIKit
import WMFNativeLocalizations

/// Opens the Revision History Comic (T445639).
///
/// The comic reader is not ready yet (T448987), so for now `start()` shows a placeholder alert.
/// When the reader is ready, only the body of `start()` changes.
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
        // Not localized: the alert is a placeholder that only shows behind the developer setting.
        let alertController = UIAlertController(title: "Comic", message: "The comic reader is not ready yet (T448987). Opened from: \(source).", preferredStyle: .alert)
        alertController.addAction(UIAlertAction(title: CommonStrings.okTitle, style: .default))
        navigationController.present(alertController, animated: true)
        return true
    }
}
