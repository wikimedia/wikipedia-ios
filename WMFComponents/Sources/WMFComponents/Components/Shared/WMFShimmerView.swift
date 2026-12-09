import SwiftUI

/// A rounded rectangle, a little darker than the card around it, with a faint light band that sweeps across it, standing in for content that is loading.
/// The caller sets its size with `.frame`. With Reduce Motion on, it stays still.
struct WMFShimmerView: View {

    @ObservedObject var appEnvironment = WMFAppEnvironment.current
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let cornerRadius: CGFloat

    @State private var isSweeping = false

    init(cornerRadius: CGFloat = WMFCornerRadius.medium) {
        self.cornerRadius = cornerRadius
    }

    private var theme: WMFTheme {
        appEnvironment.theme
    }

    /// The dark themes' base background is much darker than their card, so it is softened there to stay a little darker.
    private var baseOpacity: Double {
        theme.name == WMFTheme.dark.name || theme.name == WMFTheme.black.name ? 0.4 : 1
    }

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(Color(theme.baseBackground).opacity(baseOpacity))
            .overlay {
                LinearGradient(
                    colors: [.clear, Color(theme.midBackground).opacity(0.5), .clear],
                    startPoint: UnitPoint(x: isSweeping ? 1 : -1, y: 0.5),
                    endPoint: UnitPoint(x: isSweeping ? 2 : 0, y: 0.5))
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) {
                    isSweeping = true
                }
            }
            .accessibilityHidden(true)
    }
}
