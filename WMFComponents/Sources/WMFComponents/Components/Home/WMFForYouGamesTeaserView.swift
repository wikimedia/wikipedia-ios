import SwiftUI
import WMFData

/// The page of the For You Games module: the first question of today's "Which came first?"
/// game over the module's green, and a button into the game.
///
/// The module has one card, so it shows no page dots: the button sits where they would be.
/// On a short screen (an iPhone in landscape) the button moves up beside the title and the event
/// cards sit side by side, because two stacked cards and the button do not fit there.
struct WMFForYouGamesTeaserView: View {

    @ObservedObject var viewModel: WMFForYouGamesTeaserViewModel
    @Environment(\.forYouHeaderBottom) private var headerBottom: CGFloat
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// True when this module fills the screen.
    let isOnScreen: Bool
    let onShow: () -> Void

    @AccessibilityFocusState.Binding var focusedCardKey: String?
    let canGoToPreviousModule: Bool
    let onGoToPreviousModule: () -> Void
    let onGoToNextModule: () -> Void

    nonisolated private static let eventCardMaxHeight: CGFloat = 192
    nonisolated private static let eventCardMinHeight: CGFloat = 110
    nonisolated private static let eventCardSpacing: CGFloat = 16
    private static let background = Color(uiColor: WMFColor.green800)

    /// The event cards are dark gray, like the design, whatever theme the app uses.
    private static let eventCardBackground = WMFColor.gray700

    private var isShort: Bool { verticalSizeClass == .compact }

    private var contentBottomInset: CGFloat {
        let dotsBottomInset = WMFForYouCardMetrics.dotsBottomInset(safeAreaBottom: WMFForYouCardMetrics.windowSafeAreaBottom)
        // On a short screen the button is beside the title, so nothing sits where the dots would.
        return isShort ? dotsBottomInset : dotsBottomInset + WMFForYouCardMetrics.dotsVerticalPadding
    }

    /// The page ignores the safe area, so the content keeps clear of the Dynamic Island and the
    /// rounded corners of a phone in landscape itself.
    private var horizontalPadding: CGFloat {
        16 + WMFForYouCardMetrics.windowSafeAreaHorizontal
    }

    var body: some View {
        GeometryReader { geometry in
            // The content is laid out for a settled page, and `forYouContentBelowHeader` keeps it
            // clear of the header bar while the page scrolls, so the event cards keep their size.
            let restingTopInset = WMFForYouCardMetrics.restingContentTopInset(headerBottom: headerBottom)
            // On an iPad in landscape the cards leave space below them, down to the bottom of the
            // screen (the iPad tab bar is at the top): the button sits in the middle of that space.
            // The cards keep the size they have when the button sits right below them.
            let centersButton = !isShort && sizeClass == .regular && geometry.size.width > geometry.size.height
            let bottomInset = centersButton ? WMFForYouCardMetrics.windowSafeAreaBottom : contentBottomInset

            ZStack(alignment: .topLeading) {
                Self.background
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 16) {
                    header

                    eventCards(in: geometry.size.height - restingTopInset - contentBottomInset, pageHeight: geometry.size.height)

                    if !isShort {
                        playButton
                            .frame(maxWidth: .infinity, maxHeight: centersButton ? .infinity : nil)
                    }
                }
                // Keeps the height it has on a settled page, so the content never squeezes to fit.
                .frame(height: max(0, geometry.size.height - restingTopInset - bottomInset), alignment: .top)
                .padding(.horizontal, horizontalPadding)
                .padding(.bottom, bottomInset)
                .forYouContentBelowHeader(headerBottom: headerBottom, alignment: .top)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .forYouPageEdge()
            // The content moves to stay below the header and would otherwise draw over the
            // neighbouring page.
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
                .lineLimit(isShort ? 1 : 2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isShort {
                playButton
            }
            overflowMenu
        }
    }

    @ViewBuilder
    private func eventCards(in availableHeight: CGFloat, pageHeight: CGFloat) -> some View {
        if isShort {
            // Side by side under the header row, the cards take the height that row leaves, up to
            // their height in the design.
            GeometryReader { proxy in
                let cardHeight = min(Self.eventCardMaxHeight, proxy.size.height)
                HStack(spacing: Self.eventCardSpacing) {
                    eventCard(viewModel.eventA, height: cardHeight)
                    eventCard(viewModel.eventB, height: cardHeight)
                }
            }
        } else {
            let cardHeight = Self.eventCardHeight(
                availableHeight: availableHeight,
                pageHeight: pageHeight,
                isRegularWidth: sizeClass == .regular
            )
            VStack(spacing: Self.eventCardSpacing) {
                eventCard(viewModel.eventA, height: cardHeight)
                eventCard(viewModel.eventB, height: cardHeight)
            }
        }
    }

    /// The cards share what the title and the button leave, so the button stays above the tab bar.
    /// On a compact width they are at most their height in the design. On a regular width they
    /// are a third of the page, like the cards of the game, unless the button would not fit then
    /// (an iPad in landscape).
    nonisolated static func eventCardHeight(availableHeight: CGFloat, pageHeight: CGFloat, isRegularWidth: Bool) -> CGFloat {
        let headerAndButtonHeight: CGFloat = 140
        let fitted = (availableHeight - headerAndButtonHeight - eventCardSpacing) / 2
        let preferred = isRegularWidth ? (pageHeight - 2 * eventCardSpacing) / 3 : eventCardMaxHeight
        return max(eventCardMinHeight, min(preferred, fitted))
    }

    private func eventCard(_ card: WMFWhichCameFirstCardViewModel, height: CGFloat) -> some View {
        // The preview is never revealed, so it never reads the answer strings.
        WMFWhichCameFirstCardView(
            viewModel: card,
            correctAnswerA11y: "",
            incorrectAnswerA11y: "",
            theme: .forYou,
            background: Self.eventCardBackground,
            eventTextFont: .subheadline,
            fillsThirdOfContainerOnRegularWidth: false,
            // Short cards leave no room for the full thumbnail and its padding.
            thumbnailSide: isShort ? 72 : 100,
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
