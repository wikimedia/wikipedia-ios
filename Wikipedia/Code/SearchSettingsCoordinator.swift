import UIKit
import SwiftUI
import WMF
import WMFComponents
import WMFData
import CocoaLumberjackSwift

/// Pushes the Search settings screen. Settings opens it from its Search row. The search screen opens it from
/// the toast shown after the reader hides the semantic search entry point, and from the sheet of the
/// interleaved results.
@MainActor
final class SearchSettingsCoordinator: Coordinator {

    // MARK: Coordinator Protocol Properties

    internal var navigationController: UINavigationController

    // MARK: Properties

    private let dataController: WMFSettingsDataController
    private let semanticSearchDataController: WMFSemanticSearchDataController
    private let interleavedDataController: WMFSemanticSearchInterleavedDataController

    // MARK: Lifecycle

    init(
        navigationController: UINavigationController,
        dataController: WMFSettingsDataController = WMFSettingsDataController.shared,
        semanticSearchDataController: WMFSemanticSearchDataController = WMFSemanticSearchDataController.shared,
        interleavedDataController: WMFSemanticSearchInterleavedDataController = WMFSemanticSearchInterleavedDataController.shared
    ) {
        self.navigationController = navigationController
        self.dataController = dataController
        self.semanticSearchDataController = semanticSearchDataController
        self.interleavedDataController = interleavedDataController
    }

    // MARK: Coordinator Protocol Methods

    @discardableResult
    func start() -> Bool {
        let dataController = dataController
        let semanticSearchDataController = semanticSearchDataController
        let interleavedDataController = interleavedDataController

        let viewModel = WMFSearchSettingsViewModel(
            showLanguageBar: dataController.showSearchLanguageBar(),
            openAppOnSearchTab: dataController.openAppOnSearchTab(),
            showsSemanticSearchItem: semanticSearchDataController.isSettingsEntryAvailable,
            showSemanticSearchEntryPoint: !semanticSearchDataController.isEntryPointHidden,
            showsInterleavedResultsItem: interleavedDataController.isSettingsEntryAvailable,
            showInterleavedResults: !interleavedDataController.isTurnedOffInSettings,
            userDefaultsStore: WMFDataEnvironment.current.userDefaultsStore,
            onToggleShowLanguageBar: { newValue in
                dataController.setShowSearchLanguageBar(newValue)
            },
            onToggleOpenAppOnSearchTab: { newValue in
                dataController.setOpenAppOnSearchTab(newValue)
            },
            onToggleShowSemanticSearchEntryPoint: { newValue in
                SearchInstrumentation.logSettingsToggle(isOn: newValue)
                do {
                    try semanticSearchDataController.setEntryPointHidden(!newValue)
                } catch {
                    DDLogError("Updating the semantic search entry point visibility from Settings failed: \(error)")
                }
            },
            onToggleShowInterleavedResults: { newValue in
                SearchInstrumentation.logInterleavedSettingsToggle(isOn: newValue)
                do {
                    try interleavedDataController.setTurnedOffInSettings(!newValue)
                } catch {
                    DDLogError("Turning the interleaved search results on or off from Settings failed: \(error)")
                }
            }
        )

        let rootView = WMFSearchSettingsView(viewModel: viewModel)
        let hostingController = UIHostingController(rootView: rootView)
        hostingController.title = viewModel.title
        navigationController.pushViewController(hostingController, animated: true)

        return true
    }
}
