import SwiftUI
import WMFData

// MARK: - Random Article Card

/// The card of the Random article module: the random article of the day, with a Shuffle button
/// that opens the randomizer.
///
/// The layout follows the image-backed card of `WMFForYouArticleCardView`: the article's image
/// fills the card, and the text sits on a gradient at the bottom. It differs in two ways, so it
/// is a layout of its own rather than another variant there:
/// - With no image, the card shows a gradient instead of turning into the text-focused card.
/// - The Shuffle button sits under the reason label.
///
/// "Hide this card" hides this article only: the hidden card key holds the article's title, so
/// the next random article, after a pull to refresh or on the next day, shows again. "Hide module"
/// hides the module for the rest of the day. Neither turns the module off in settings.
struct WMFForYouRandomArticleCardView: View {

    @ObservedObject var viewModel: WMFForYouArticleCardViewModel
    let onHideCard: () -> Void
    let onHideModule: () -> Void
    let onCustomizeInterests: () -> Void
    let onTapCard: () -> Void
    let onSaveCard: () -> Void
    let onUnsaveCard: () -> Void
    let onShareCard: () -> Void
    let onShuffle: () -> Void

    /// Shown while the image loads, and for good when the article has none.
    private var fallbackGradient: LinearGradient {
        LinearGradient(
            colors: [Color(uiColor: WMFColor.blue700), Color(uiColor: WMFColor.purple800)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var cardColor: Color {
        viewModel.sampledColor ?? Color(uiColor: WMFColor.blue700)
    }

    /// The same gradient as the image-backed cards of the feed: it rises above the first line of
    /// text, so every line sits on its full strength.
    private var textGradient: some View {
        GeometryReader { block in
            let fadeHeight = WMFForYouCardMetrics.gradientFadeHeight
            let totalHeight = block.size.height + fadeHeight
            let stop = WMFContrast.stop(for: cardColor)

            LinearGradient(
                stops: [
                    .init(color: stop.color.opacity(0), location: 0),
                    .init(color: stop.color.opacity(stop.opacity), location: fadeHeight / totalHeight),
                    .init(color: Color(uiColor: WMFColor.black), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(width: block.size.width, height: totalHeight)
            .offset(y: -fadeHeight)
        }
        .allowsHitTesting(false)
    }

    private func toggleSaved() {
        viewModel.toggleSaved()
        if viewModel.isSaved {
            onSaveCard()
        } else {
            onUnsaveCard()
        }
    }

    private var menu: some View {
        Menu {
            Button {
                toggleSaved()
            } label: {
                Label {
                    Text(viewModel.isSaved ? viewModel.unsaveTitle : viewModel.saveTitle)
                } icon: {
                    Image(uiImage: WMFSFSymbolIcon.for(symbol: viewModel.isSaved ? .bookmarkFill : .bookmark) ?? UIImage())
                }
            }
            Button { onShareCard() } label: {
                Label {
                    Text(viewModel.shareTitle)
                } icon: {
                    Image(uiImage: WMFSFSymbolIcon.for(symbol: .squareAndArrowUp) ?? UIImage())
                }
            }
            Button(role: .destructive, action: onHideCard) {
                Label {
                    Text(viewModel.hideCardTitle)
                } icon: {
                    Image(uiImage: WMFSFSymbolIcon.for(symbol: .eyeSlash) ?? UIImage())
                }
            }
            Button(role: .destructive, action: onHideModule) {
                Label {
                    Text(viewModel.hideModuleTitle)
                } icon: {
                    Image(uiImage: WMFSFSymbolIcon.for(symbol: .xmarkCircle) ?? UIImage())
                }
            }
            Button(action: onCustomizeInterests) {
                Label {
                    Text(viewModel.customizeInterestsTitle)
                } icon: {
                    Image(uiImage: WMFSFSymbolIcon.for(symbol: .sliderHorizontal3) ?? UIImage())
                }
            }
        } label: {
            Image(uiImage: WMFSFSymbolIcon.for(symbol: .ellipsis) ?? UIImage())
                .foregroundStyle(Color(uiColor: WMFColor.white))
                .shadow(radius: 2)
                .padding(12)
                .background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel(WMFHomeLocalizedStrings.moreOptions)
    }

    private var shuffleButton: some View {
        Button(action: onShuffle) {
            HStack(spacing: 8) {
                if let dice = WMFSFSymbolIcon.for(symbol: .diceFill, font: .callout) {
                    Image(uiImage: dice)
                        .renderingMode(.template)
                }
                Text(viewModel.shuffleTitle)
                    .font(Font(WMFFont.for(.callout)))
            }
            .foregroundStyle(Color(uiColor: WMFColor.gray800))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(uiColor: WMFColor.blue300), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottomLeading) {

                // 1. Background: the article's image, or a gradient when it has none.
                Group {
                    if let uiImage = viewModel.uiImage {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        fallbackGradient
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .ignoresSafeArea()

                // 2. Content
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 12) {
                        Text(viewModel.title)
                            .font(Font(WMFFont.for(.georgiaTitle1)))
                            .foregroundStyle(Color(uiColor: WMFColor.white))
                            .shadow(color: cardColor.opacity(0.8), radius: 4)
                            .lineLimit(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        menu
                    }

                    if let bodyText = viewModel.extract ?? viewModel.description {
                        Spacer().frame(height: 12)
                        Text(bodyText)
                            .font(Font(WMFFont.for(.body)))
                            .foregroundStyle(Color(uiColor: WMFColor.white).opacity(0.9))
                            .shadow(color: cardColor.opacity(0.8), radius: 4)
                            .lineLimit(5)
                    }

                    Spacer().frame(height: 16)
                    WMFForYouHeaderLabelView(headerLabel: viewModel.headerLabel)
                        .shadow(color: cardColor.opacity(0.8), radius: 4)

                    Spacer().frame(height: 16)
                    shuffleButton
                }
                .padding(.horizontal, 20)
                // The module shows no page dots, so the Shuffle button takes their place above the
                // tab bar rather than leaving room for them.
                .padding(.bottom, WMFForYouCardMetrics.dotsBottomInset(safeAreaBottom: WMFForYouCardMetrics.windowSafeAreaBottom) + WMFForYouCardMetrics.dotsVerticalPadding)
                .frame(width: geometry.size.width, alignment: .leading)
                .background {
                    textGradient
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .ignoresSafeArea()
            .clipped()
            .environment(\.layoutDirection, viewModel.project.isRTL ? .rightToLeft : .leftToRight)
            .contentShape(Rectangle())
            .onTapGesture { onTapCard() }
            .onAppear { viewModel.load() }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(viewModel.accessibilityLabel)
            .accessibilityAction { onTapCard() }
            .accessibilityAction(named: Text(viewModel.shuffleTitle)) { onShuffle() }
            .accessibilityAction(named: Text(viewModel.isSaved ? viewModel.unsaveTitle : viewModel.saveTitle)) { toggleSaved() }
            .accessibilityAction(named: Text(viewModel.shareTitle)) { onShareCard() }
            .accessibilityAction(named: Text(viewModel.hideCardTitle)) { onHideCard() }
            .accessibilityAction(named: Text(viewModel.hideModuleTitle)) { onHideModule() }
            .accessibilityAction(named: Text(viewModel.customizeInterestsTitle)) { onCustomizeInterests() }
            // Fades the photograph and its sampled colour in when the card finishes loading.
            .animation(.easeOut(duration: 0.2), value: viewModel.loadState == .loading)
        }
    }
}
