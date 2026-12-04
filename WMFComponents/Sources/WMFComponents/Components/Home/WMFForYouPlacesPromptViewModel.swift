import Foundation
import UIKit
import WMFNativeLocalizations

/// The Places of interest module when Places has no saved location yet. It asks the reader to
/// pick a place in Places.
@MainActor
public final class WMFForYouPlacesPromptViewModel: ObservableObject, Identifiable {

    public static let loggingId = "PlacesOfInterestLocationPromptCard"

    public let id = UUID()

    let title = WMFLocalizedString("for-you-places-prompt-title", value: "Stories from places you love", comment: "Title of the For You feed card that asks the reader to choose a location in the Places tab, so the feed can show articles about places near it.")
    let subtitle = WMFLocalizedString("for-you-places-prompt-subtitle", value: "Articles will appear based on your last viewed place. Visit the Places tab and select a location.", comment: "Text of the For You feed card that asks the reader to choose a location in the Places tab.")
    let buttonTitle = WMFLocalizedString("for-you-places-prompt-button", value: "Go to Places", comment: "Button on the For You feed card that opens the Places tab, where the reader can choose a location.")

    /// The four photographs of the card, the same Commons files as Android's, which ship with the
    /// app so the card never waits for them. All four are CC0 or public domain, so they need no
    /// credit line.
    let collageViewModel = WMFImageCollageViewModel(
        bundledImages: ["places-prompt-giza", "places-prompt-louvre", "places-prompt-rio", "places-prompt-snowy-mountains"]
            .compactMap { UIImage(named: $0, in: .module, with: nil) },
        layout: .staggered
    )

    private var didReportShown = false

    public init() {}

    /// Calls `onShow` the first time the prompt is on the screen, so the impression is logged once.
    func reportShownIfNeeded(_ onShow: (() -> Void)?) {
        guard !didReportShown else { return }
        didReportShown = true
        onShow?()
    }
}
