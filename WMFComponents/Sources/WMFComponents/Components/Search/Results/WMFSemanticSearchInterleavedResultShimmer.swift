import SwiftUI

/// Stands in for the list of the semantic search interleaved treatment while its first requests are out:
/// a few cards, one under the other, each drawn with the blocks of a result. The blocks and their widths are guesses at what the text will be.
struct WMFSemanticSearchInterleavedResultShimmer: View {

    @ObservedObject var appEnvironment = WMFAppEnvironment.current

    let horizontalPadding: CGFloat
    let isRightToLeft: Bool
    /// What VoiceOver says for the whole list of placeholders, which is one element.
    let accessibilityLabel: String

    private static let cardCount = 4

    @ScaledMetric(relativeTo: .subheadline) private var lineHeight: CGFloat = 14

    private var theme: WMFTheme {
        appEnvironment.theme
    }

    var body: some View {
        ScrollView {
            VStack(spacing: WMFSpacing.small) {
                ForEach(0..<Self.cardCount, id: \.self) { _ in
                    card
                }
            }
            // Measured against the list: its first card sits this far under the header, a little more than the inset of a row.
            .padding(.top, WMFSpacing.small)
        }
        .scrollDisabled(true)
        .environment(\.layoutDirection, isRightToLeft ? .rightToLeft : .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: WMFSpacing.small) {
            HStack(alignment: .top, spacing: WMFSpacing.medium) {
                VStack(alignment: .leading, spacing: WMFSpacing.xSmall) {
                    bar(widthFraction: 0.45)
                    bar(widthFraction: 0.75)
                    bar(widthFraction: 0.3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                WMFShimmerView()
                    .frame(width: WMFSearchResultInterleavedCard.thumbnailSize, height: WMFSearchResultInterleavedCard.thumbnailSize)
            }
            divider
            WMFShimmerTextLines()
            divider
            bar(widthFraction: 0.5)
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, WMFSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(theme.midBackground))
    }

    /// One line of text, as wide as `widthFraction` of the width the text has.
    private func bar(widthFraction: CGFloat) -> some View {
        WMFShimmerView(cornerRadius: WMFCornerRadius.small)
            .frame(height: lineHeight)
            .containerRelativeFrame(.horizontal, alignment: .leading) { length, _ in
                max((length - horizontalPadding * 2) * widthFraction, 0)
            }
    }

    private var divider: some View {
        Divider()
            .background(Color(theme.newBorder))
    }
}
