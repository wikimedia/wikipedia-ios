import SwiftUI

/// Lines of shimmering blocks that stand in for a paragraph of loading text. Each line is as wide as its
/// fraction of the available width, so the last lines can be shorter, as the end of a paragraph is.
struct WMFShimmerTextLines: View {

    /// A paragraph of five lines, the last two shorter.
    static let paragraphWidthFractions: [CGFloat] = [1, 1, 1, 0.6, 0.25]

    let widthFractions: [CGFloat]

    @ScaledMetric(relativeTo: .subheadline) private var lineHeight: CGFloat = 14

    init(widthFractions: [CGFloat] = WMFShimmerTextLines.paragraphWidthFractions) {
        self.widthFractions = widthFractions
    }

    var body: some View {
        VStack(alignment: .leading, spacing: WMFSpacing.small) {
            ForEach(Array(widthFractions.enumerated()), id: \.offset) { _, fraction in
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: lineHeight)
                    .overlay(alignment: .leading) {
                        GeometryReader { geometry in
                            WMFShimmerView(cornerRadius: WMFCornerRadius.small)
                                .frame(width: geometry.size.width * fraction, height: lineHeight)
                        }
                    }
            }
        }
        .accessibilityHidden(true)
    }
}
