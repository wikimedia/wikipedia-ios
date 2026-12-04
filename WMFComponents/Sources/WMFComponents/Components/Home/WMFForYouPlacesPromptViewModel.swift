import Foundation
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

    /// The four photographs of the card, the same Commons files as Android's.
    let collageViewModel = WMFImageCollageViewModel(
        imageURLs: [
            "https://upload.wikimedia.org/wikipedia/commons/thumb/1/16/Pyramids_of_Giza%2C_Giza%2C_GG%2C_EGY_%2846986591195%29.jpg/500px-Pyramids_of_Giza%2C_Giza%2C_GG%2C_EGY_%2846986591195%29.jpg",
            "https://upload.wikimedia.org/wikipedia/commons/thumb/2/2c/Pavillon_Sully_du_Louvre_002.jpg/500px-Pavillon_Sully_du_Louvre_002.jpg",
            "https://upload.wikimedia.org/wikipedia/commons/thumb/0/04/Rio_de_Janeiro_skyline_and_Sugarloaf_Mountain_at_sunset%2C_Brazil_3.jpg/500px-Rio_de_Janeiro_skyline_and_Sugarloaf_Mountain_at_sunset%2C_Brazil_3.jpg",
            "https://upload.wikimedia.org/wikipedia/commons/thumb/4/4f/Snowy_Mountains_In_Sky_%28Unsplash%29.jpg/500px-Snowy_Mountains_In_Sky_%28Unsplash%29.jpg"
        ].compactMap(URL.init(string:)),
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
