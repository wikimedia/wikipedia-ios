import SwiftUI
import WMFData

/// The page of the For You Games module: the first question of today's "Which came first?"
/// game over the module's green, and a button into the game.
///
/// The module has one card, so it shows no page dots: the button sits where they would be.
struct WMFForYouGamesTeaserView: View {

    @ObservedObject var viewModel: WMFForYouGamesTeaserViewModel
    @Environment(\.forYouHeaderBottom) private var headerBottom: CGFloat

    /// True when this module fills the screen.
    let isOnScreen: Bool
    let onShow: () -> Void

    @AccessibilityFocusState.Binding var focusedCardKey: String?
    let canGoToPreviousModule: Bool
    let onGoToPreviousModule: () -> Void
    let onGoToNextModule: () -> Void

    private static let eventCardMaxHeight: CGFloat = 192
    private static let eventCardMinHeight: CGFloat = 110
    private static let eventCardSpacing: CGFloat = 16
    private static let background = Color(uiColor: WMFColor.green800)

    /// The event cards are dark gray, like the design, whatever theme the app uses.
    private static let eventCardBackground = WMFColor.gray700

    private var contentBottomInset: CGFloat {
        WMFForYouCardMetrics.dotsBottomInset(safeAreaBottom: WMFForYouCardMetrics.windowSafeAreaBottom) + WMFForYouCardMetrics.dotsVerticalPadding
    }

    var body: some View {
        GeometryReader { geometry in
            // The live inset keeps the content clear of the header bar while the page scrolls under
            // it. The event cards are sized from the resting inset instead, so they keep their size
            // mid-scroll.
            let topInset = WMFForYouCardMetrics.contentTopInset(headerBottom: headerBottom, cardTop: geometry.frame(in: .global).minY)
            let restingTopInset = WMFForYouCardMetrics.restingContentTopInset(headerBottom: headerBottom)

            ZStack(alignment: .topLeading) {
                Self.background
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 16) {
                    header

                    eventCards(in: geometry.size.height - restingTopInset - contentBottomInset)

                    playButton
                        .frame(maxWidth: .infinity)
                }
                // Keeps the height it has on a settled page when the live inset leaves less room,
                // so the content runs on under the next page rather than squeezing to fit.
                .frame(height: max(0, geometry.size.height - restingTopInset - contentBottomInset), alignment: .top)
                .padding(.horizontal, 16)
                .padding(.top, topInset)
                .padding(.bottom, contentBottomInset)
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .forYouPageEdge(cardTop: geometry.frame(in: .global).minY)
            // The content is pinned under the header while the page scrolls, so it would otherwise
            // draw over the neighbouring page.
            .clipped()
            .ignoresSafeArea()
            .environment(\.layoutDirection, viewModel.project.isRTL ? .rightToLeft : .leftToRight)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(viewModel.accessibilityLabel)
            .accessibilityHint(viewModel.buttonTitle)
            .accessibilityIdentifier(AccessibilityIdentifiers.ForYou.gamesCard)
            .accessibilityFocused($focusedCardKey, equals: viewModel.cardUniqueKey)
            .accessibilityAction { viewModel.onPlay?(viewModel) }
            .accessibilityActions {
                if viewModel.canShare {
                    Button(viewModel.shareTitle) { viewModel.onShare?(viewModel) }
                }
                Button(viewModel.hideCardTitle) { viewModel.onHideCard?(viewModel) }
                Button(viewModel.hideModuleTitle) { viewModel.onHideModule?(viewModel) }
                Button(WMFHomeLocalizedStrings.nextModule) { onGoToNextModule() }
                if canGoToPreviousModule {
                    Button(WMFHomeLocalizedStrings.previousModule) { onGoToPreviousModule() }
                }
            }
        }
        .onAppear {
            if isOnScreen { onShow() }
        }
        .onChange(of: isOnScreen) { _, isOnScreen in
            if isOnScreen { onShow() }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(viewModel.title)
                .font(Font(WMFFont.for(.georgiaTitle1)))
                .foregroundStyle(Color(uiColor: WMFColor.white))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            overflowMenu
        }
    }

    private func eventCards(in availableHeight: CGFloat) -> some View {
        // The cards share what the title and the button leave, up to their height in the design,
        // so a small phone keeps the button above the tab bar.
        let headerAndButtonHeight: CGFloat = 140
        let fitted = (availableHeight - headerAndButtonHeight - Self.eventCardSpacing) / 2
        let cardHeight = min(Self.eventCardMaxHeight, max(Self.eventCardMinHeight, fitted))

        return VStack(spacing: Self.eventCardSpacing) {
            eventCard(viewModel.eventA, height: cardHeight)
            eventCard(viewModel.eventB, height: cardHeight)
        }
    }

    private func eventCard(_ card: WMFWhichCameFirstCardViewModel, height: CGFloat) -> some View {
        // The preview is never revealed, so it never reads the answer strings.
        WMFWhichCameFirstCardView(
            viewModel: card,
            correctAnswerA11y: "",
            incorrectAnswerA11y: "",
            theme: .forYou,
            background: Self.eventCardBackground,
            cardHeight: height,
            onTap: { viewModel.onPlay?(viewModel) }
        )
    }

    private var playButton: some View {
        Button {
            viewModel.onPlay?(viewModel)
        } label: {
            Text(viewModel.buttonTitle)
                .font(Font(WMFFont.for(.body)))
                .foregroundStyle(Color(uiColor: WMFColor.white))
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .overlay(Capsule().strokeBorder(Color(uiColor: WMFColor.white), lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(AccessibilityIdentifiers.ForYou.gamesPlayButton)
    }

    private var overflowMenu: some View {
        Menu {
            if viewModel.canShare {
                Button { viewModel.onShare?(viewModel) } label: {
                    Label {
                        Text(viewModel.shareTitle)
                    } icon: {
                        Image(uiImage: WMFSFSymbolIcon.for(symbol: .squareAndArrowUp) ?? UIImage())
                    }
                }
                .accessibilityIdentifier(AccessibilityIdentifiers.ForYou.menuShareItem)
            }
            Button(role: .destructive) { viewModel.onHideCard?(viewModel) } label: {
                Label {
                    Text(viewModel.hideCardTitle)
                } icon: {
                    Image(uiImage: WMFSFSymbolIcon.for(symbol: .eyeSlash) ?? UIImage())
                }
            }
            .accessibilityIdentifier(AccessibilityIdentifiers.ForYou.menuHideCardItem)
            Button(role: .destructive) { viewModel.onHideModule?(viewModel) } label: {
                Label {
                    Text(viewModel.hideModuleTitle)
                } icon: {
                    Image(uiImage: WMFSFSymbolIcon.for(symbol: .xmarkCircle) ?? UIImage())
                }
            }
            .accessibilityIdentifier(AccessibilityIdentifiers.ForYou.menuHideModuleItem)
        } label: {
            Image(uiImage: WMFSFSymbolIcon.for(symbol: .ellipsis) ?? UIImage())
                .foregroundStyle(Color(uiColor: WMFColor.white))
                .shadow(radius: 2)
                .padding(12)
                .background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel(WMFHomeLocalizedStrings.moreOptions)
        .accessibilityIdentifier(AccessibilityIdentifiers.ForYou.cardMenuButton)
    }
}
