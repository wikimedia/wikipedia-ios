import SwiftUI

/// The Places of interest module when the feed has no location to use. A page of the vertical
/// paging stack, like the end of feed card: no three dot menu, no page dots, no reason label.
struct WMFForYouPlacesPromptView: View {

    @ObservedObject var viewModel: WMFForYouPlacesPromptViewModel

    /// The For You palette, which stays dark whatever theme the app uses (`WMFTheme.forYou`).
    let theme: WMFTheme
    let isOnScreen: Bool
    let onTapGoToPlaces: () -> Void
    let onShow: () -> Void

    /// Owned by the feed, so a module action can move VoiceOver onto this page.
    @AccessibilityFocusState.Binding var focusedKey: String?

    /// The `focusedKey` value of the prompt. A card key never takes this form.
    static let accessibilityFocusKey = "places-of-interest-location-prompt"

    private static let collageMinHeight: CGFloat = 120

    @Environment(\.forYouHeaderBottom) private var headerBottom: CGFloat
    @Environment(\.dynamicTypeSize) private var systemDynamicTypeSize

    /// A fixed page of a paging feed cannot grow, so the largest text sizes are capped, as on the
    /// end of feed card. `WMFFont` ignores the `.dynamicTypeSize` modifier, so the fonts take the
    /// capped size directly.
    private var dynamicTypeSize: DynamicTypeSize {
        min(systemDynamicTypeSize, .accessibility2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            // Keeps a real height when large text fills the card: the text below gives way
            // and truncates instead.
            WMFImageCollageView(viewModel: viewModel.collageViewModel)
                .frame(minHeight: Self.collageMinHeight, maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 16) {
                Text(viewModel.title)
                    .font(Font(WMFFont.for(.georgiaTitle1, sized: dynamicTypeSize)))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($focusedKey, equals: Self.accessibilityFocusKey)
                Text(viewModel.subtitle)
                    .font(Font(WMFFont.for(.body, sized: dynamicTypeSize)))
            }
            .foregroundStyle(Color(uiColor: theme.text))
            .frame(maxWidth: .infinity, alignment: .leading)

            goToPlacesButton
                .frame(maxWidth: .infinity)
                .layoutPriority(1)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, WMFForYouCardMetrics.contentBottomInset(safeAreaBottom: WMFForYouCardMetrics.windowSafeAreaBottom))
        // `.leading` centres the block down the card and keeps it against the leading edge.
        // The two insets are inside the block, so it settles between the header bar and the
        // tab bar rather than in the middle of the screen.
        .forYouContentBelowHeader(headerBottom: headerBottom, alignment: .leading)
        .background(Color(uiColor: WMFColor.green800))
        .forYouPageEdge()
        // The content moves to stay below the header and would otherwise draw over the
        // neighbouring page.
        .clipped()
        .ignoresSafeArea()
        .onAppear {
            reportShownIfOnScreen()
        }
        .onChange(of: isOnScreen) { _, _ in
            reportShownIfOnScreen()
        }
    }

    private func reportShownIfOnScreen() {
        guard isOnScreen else { return }
        viewModel.reportShownIfNeeded(onShow)
    }

    private var goToPlacesButton: some View {
        Button(action: onTapGoToPlaces) {
            HStack(spacing: 8) {
                // The same cap as the title beside it.
                if let image = WMFSFSymbolIcon.for(symbol: .mappinAndEllipse, font: .body, compatibleWith: dynamicTypeSize.wmfTraitCollection) {
                    Image(uiImage: image)
                        .accessibilityHidden(true)
                }
                Text(viewModel.buttonTitle)
                    .font(Font(WMFFont.for(.body, sized: dynamicTypeSize)))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
        }
        .buttonStyle(
            CapsuleButtonStyle(
                kind: .outlined,
                layout: .hug,
                theme: theme,
                // Large text and translations on two lines make the title taller than the default height.
                growsWithContent: true,
                // The For You palette, not the link color: the card is always green.
                forceForegroundColor: theme.text
            )
        )
        .accessibilityIdentifier(AccessibilityIdentifiers.ForYou.placesPromptButton)
    }
}
