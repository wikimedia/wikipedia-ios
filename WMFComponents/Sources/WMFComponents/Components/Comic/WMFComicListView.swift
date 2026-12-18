import SwiftUI

/// A purposely mocked screen. The real list UI is T448989.
public struct WMFComicListView: View {

    @ObservedObject var appEnvironment = WMFAppEnvironment.current
    @ObservedObject var viewModel: WMFComicListViewModel

    public init(viewModel: WMFComicListViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        List {
            Section {
                Text("TODO: finish list UI, T448989")
                    .font(Font(WMFFont.for(.boldTitle1)))
                    .foregroundColor(Color(uiColor: appEnvironment.theme.destructive))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 24)
            }
            Section {
                ForEach(viewModel.episodes) { episode in
                    Button(episode.title) {
                        viewModel.tap(episode)
                    }
                    .font(Font(WMFFont.for(.body)))
                    .foregroundColor(Color(uiColor: appEnvironment.theme.link))
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: appEnvironment.theme.paperBackground).ignoresSafeArea())
    }
}
