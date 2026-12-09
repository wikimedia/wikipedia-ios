import SwiftUI

/// A grid of images, edge to edge and with no gaps. A list screen can show it as the header
/// behind a transparent navigation bar, and a card can show a smaller grid as its thumbnail.
struct WMFImageCollageView: View {

    @ObservedObject var appEnvironment = WMFAppEnvironment.current
    @ObservedObject var viewModel: WMFImageCollageViewModel

    private var layout: WMFImageCollageViewModel.Layout { viewModel.layout }

    var body: some View {
        Group {
            switch layout.arrangement {
            case .grid:
                grid
            case .staggeredColumns:
                staggeredColumns
            }
        }
        .id(viewModel.id)
        .accessibilityHidden(true)
    }

    private var grid: some View {
        VStack(spacing: layout.spacing) {
            ForEach(viewModel.rows, id: \.first?.id) { row in
                HStack(spacing: layout.spacing) {
                    ForEach(row) { tile in
                        tileView(tile, height: layout.tileHeight)
                    }
                }
            }
        }
    }

    /// Fills the height it gets, so the container decides how tall it is.
    private var staggeredColumns: some View {
        GeometryReader { geometry in
            HStack(alignment: .top, spacing: layout.spacing) {
                ForEach(Array(viewModel.columns.enumerated()), id: \.offset) { column, tiles in
                    let heights = layout.staggeredTileHeights(column: column, totalHeight: geometry.size.height)
                    VStack(spacing: layout.spacing) {
                        ForEach(Array(tiles.enumerated()), id: \.element.id) { row, tile in
                            tileView(tile, height: heights.indices.contains(row) ? heights[row] : 0)
                        }
                    }
                }
            }
        }
    }

    private func tileView(_ tile: WMFImageCollageTileViewModel, height: CGFloat) -> some View {
        WMFImageCollageTileView(viewModel: tile, tileHeight: height, cornerRadius: layout.cornerRadius, theme: appEnvironment.theme)
    }
}

private struct WMFImageCollageTileView: View {

    @ObservedObject var viewModel: WMFImageCollageTileViewModel
    let tileHeight: CGFloat
    let cornerRadius: CGFloat
    let theme: WMFTheme

    var body: some View {
        Color(uiColor: viewModel.placeholderTone.color(for: theme))
            .frame(maxWidth: .infinity)
            .frame(height: tileHeight)
            .overlay {
                if let uiImage = viewModel.uiImage {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .onAppear {
                viewModel.loadImageIfNeeded()
            }
    }
}

#Preview("Six images") {
    WMFImageCollageView(viewModel: WMFImageCollageViewModel(imageURLs: WMFImageCollagePreviewData.imageURLs))
}

#Preview("Two images") {
    WMFImageCollageView(viewModel: WMFImageCollageViewModel(imageURLs: Array(WMFImageCollagePreviewData.imageURLs.prefix(2))))
}

#Preview("No images") {
    WMFImageCollageView(viewModel: WMFImageCollageViewModel(imageURLs: []))
}

#Preview("Entry card") {
    WMFImageCollageView(viewModel: WMFImageCollageViewModel(imageURLs: WMFImageCollagePreviewData.imageURLs, layout: .entryCard))
        .frame(width: 128)
}

#Preview("Staggered") {
    WMFImageCollageView(viewModel: WMFImageCollageViewModel(imageURLs: WMFImageCollagePreviewData.imageURLs, layout: .staggered))
        .frame(height: 320)
        .padding()
        .background(Color(uiColor: WMFColor.green800))
}

private enum WMFImageCollagePreviewData {
    static let imageURLs: [URL] = [
        "https://upload.wikimedia.org/wikipedia/commons/thumb/4/4d/Cat_November_2010-1a.jpg/960px-Cat_November_2010-1a.jpg",
        "https://upload.wikimedia.org/wikipedia/commons/thumb/3/3a/Cat03.jpg/960px-Cat03.jpg",
        "https://upload.wikimedia.org/wikipedia/commons/thumb/b/b6/Felis_catus-cat_on_snow.jpg/960px-Felis_catus-cat_on_snow.jpg",
        "https://upload.wikimedia.org/wikipedia/commons/thumb/6/68/Orange_tabby_cat_sitting_on_fallen_leaves-Hisashi-01A.jpg/960px-Orange_tabby_cat_sitting_on_fallen_leaves-Hisashi-01A.jpg",
        "https://upload.wikimedia.org/wikipedia/commons/thumb/1/15/Cat_August_2010-4.jpg/960px-Cat_August_2010-4.jpg",
        "https://upload.wikimedia.org/wikipedia/commons/thumb/b/b2/Van_kitten.jpg/960px-Van_kitten.jpg"
    ].compactMap(URL.init(string:))
}
