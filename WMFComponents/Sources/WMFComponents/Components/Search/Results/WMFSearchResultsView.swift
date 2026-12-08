import SwiftUI

public struct WMFSearchResultsView: View {

    @ObservedObject var appEnvironment = WMFAppEnvironment.current
    @ObservedObject var viewModel: WMFSearchResultsViewModel
    @AccessibilityFocusState private var focusedElementID: String?

    private var theme: WMFTheme {
        appEnvironment.theme
    }

    public init(viewModel: WMFSearchResultsViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ZStack {
            Color(theme.paperBackground)
                .ignoresSafeArea()
            if viewModel.isLoading {
                VStack(spacing: 0) {
                    if viewModel.showsInterleavedHeaderWhileLoading {
                        WMFSearchResultsInterleavedHeader(viewModel: viewModel)
                            // Measured against the list: its header sits this far lower than the top of the content.
                            .padding(.top, WMFSpacing.xSmall)
                    }
                    WMFSemanticSearchInterleavedResultShimmer(horizontalPadding: viewModel.horizontalPadding, isRightToLeft: viewModel.isRightToLeft, accessibilityLabel: viewModel.loadingAccessibilityLabel)
                }
                .padding(.top, viewModel.topPadding)
            } else if let emptyState = viewModel.emptyState, !viewModel.showsSemanticSearchEntryPointInsteadOfEmptyState {
                WMFEmptyView(viewModel: emptyViewModel(for: emptyState), type: .noItems, isScrollable: true)
                    .padding(.top, viewModel.topPadding)
            } else {
                resultsList
            }
        }
    }

    private func emptyViewModel(for state: WMFSearchResultsViewModel.EmptyState) -> WMFEmptyViewModel {
        switch state {
        case .noResults:
            return WMFEmptyViewModel(
                localizedStrings: WMFEmptyViewModel.LocalizedStrings(title: viewModel.localizedStrings.noResultsMessage, subtitle: "", titleFilter: nil, buttonTitle: nil, attributedFilterString: nil),
                image: nil,
                imageColor: nil,
                numberOfFilters: nil)
        case .noInternetConnection:
            return WMFEmptyViewModel(
                localizedStrings: WMFEmptyViewModel.LocalizedStrings(title: viewModel.localizedStrings.noInternetConnectionTitle, subtitle: "", titleFilter: nil, buttonTitle: nil, attributedFilterString: nil),
                image: viewModel.noInternetConnectionImage,
                imageColor: appEnvironment.theme.secondaryText,
                numberOfFilters: nil,
                imageSize: nil)
        }
    }

    private var resultsList: some View {
        List {
            if let semanticSearchEntryPointViewModel = viewModel.semanticSearchEntryPointViewModel {
                WMFSemanticSearchEntryPointView(viewModel: semanticSearchEntryPointViewModel, horizontalPadding: viewModel.horizontalPadding)
                    .environment(\.layoutDirection, viewModel.isRightToLeft ? .rightToLeft : .leftToRight)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color(theme.paperBackground))
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier(AccessibilityIdentifiers.Search.semanticSearchEntryPoint)
                    .accessibilityFocused($focusedElementID, equals: WMFSearchResultsViewModel.semanticSearchEntryPointAccessibilityID)
            }
            if viewModel.showsInterleavedHeader {
                WMFSearchResultsInterleavedHeader(viewModel: viewModel)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color(theme.paperBackground))
                    .listRowSeparator(.hidden)
            }
            ForEach(viewModel.results) { result in
                switch viewModel.rowStyle {
                case .standard:
                    WMFSearchResultRow(viewModel: viewModel, result: result, focusedElementID: $focusedElementID)
                case .interleaved:
                    WMFSearchResultInterleavedRow(viewModel: viewModel, rowViewModel: viewModel.interleavedRowViewModel(for: result), result: result, focusedElementID: $focusedElementID)
                }
            }
        }
        .listStyle(.plain)
        .onChange(of: viewModel.accessibilityFocusRequestID) { _, _ in
            focusedElementID = viewModel.firstAccessibilityElementID
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.never)
        .contentMargins(.top, viewModel.topPadding, for: .scrollContent)
    }
}
