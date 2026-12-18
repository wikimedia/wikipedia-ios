import SwiftUI

public class WMFProfileViewTargetRects: ObservableObject {
    public init(donateButtonFrame: CGRect = .zero) {
        self.donateButtonFrame = donateButtonFrame
    }
    
    @Published public var donateButtonFrame: CGRect = .zero
}

public struct WMFProfileView: View {
    @ObservedObject var appEnvironment = WMFAppEnvironment.current
    @EnvironmentObject var targetRects: WMFProfileViewTargetRects

    var theme: WMFTheme {
        return appEnvironment.theme
    }

    @ObservedObject var viewModel: WMFProfileViewModel

    public init(viewModel: WMFProfileViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        Group {
            List {
                ForEach(0..<viewModel.profileSections.count, id: \.self) { sectionIndex in
                    sectionView(items: viewModel.profileSections[sectionIndex])
                }
            }
            .background(Color(uiColor: theme.midBackground))
            .scrollContentBackground(.hidden)
            Spacer()
        }
        .ignoresSafeArea(.keyboard)
        .background(Color(uiColor: theme.midBackground))
        .environment(\.colorScheme, theme.preferredColorScheme)
    }

    private func sectionView(items: ProfileSection) -> some View {
        Section {
            ForEach(items.listItems, id: \.id) { item in
                profileBarItem(item: item)
                    .listRowBackground(Color(uiColor: theme.chromeBackground))
            }
        } footer: {
            if let subtext = items.subtext {
                Text(subtext)
                    .font(Font(WMFFont.for(.subheadline)))
                    .foregroundStyle(Color(uiColor: theme.secondaryText))
            }
        }
        .listRowSeparator(.hidden)
    }

    @ViewBuilder
    private var indicatorDot: some View {
        if let image = WMFSFSymbolIcon.for(symbol: .circleFill, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)) {
            Image(uiImage: image)
                .foregroundStyle(Color(uiColor: theme.destructive))
                .frame(width: 10, height: 10)
        }
    }

    private func profileBarItem(item: ProfileListItem) -> some View {
        Button(action: {
            Task { @MainActor in
                item.action()
            }
        }) {
            HStack {
                if let image = item.image {
                    Image(uiImage: image)
                        .frame(width: 16, height: 16)
                        .foregroundStyle(Color(uiColor: theme.chromeBackground))
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(uiColor: item.imageColor ?? theme.border))
                                .frame(width: 32, height: 32)
                                .padding(0)
                        )
                        .padding(.trailing, 16)
                        .padding(.leading, 8)
                }
                
                Text(item.text)
                    .frame(maxWidth: item.showsIndicatorNextToTitle ? nil : .infinity, alignment: .leading)
                    .font(Font(WMFFont.for(.headline)))
                    .foregroundStyle(Color(uiColor: theme.text))

                if item.showsIndicatorNextToTitle {
                    if item.hasNotifications == true {
                        indicatorDot
                            .padding(.leading, 8)
                    }
                    Spacer(minLength: 0)
                } else if let hasNotifications = item.hasNotifications, hasNotifications {
                    HStack(spacing: 10) {
                        if item.needsNotificationCount {
                            Text("\(viewModel.inboxCount)")
                                .foregroundStyle(Color(uiColor: theme.secondaryText))
                                .font(Font(WMFFont.for(.headline)))
                        }
                        indicatorDot
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                
                if item.isDonate && item.isLoadingDonateConfigs {
                    ProgressView()
                }
            }
        }
        .accessibilityIdentifier(item.accessibilityIdentifier ?? "")
        .onAppear {
            item.onAppear?()
        }
        .background(content: {
            GeometryReader { geometry in
                Color.clear
                    .onAppear {
                        if item.isDonate {
                            let insideFrame = geometry.frame(in: .global)
                            targetRects.donateButtonFrame = insideFrame
                        }
                    }
            }
        })
    }
}
