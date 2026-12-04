import Foundation
import UIKit
import WMFData

/// An image grid with no gaps. The grid shows the first images that fit its layout. The other
/// tiles show two background tones in a checkerboard.
@MainActor
final class WMFImageCollageViewModel: ObservableObject {

    /// The grid shape. The tiles keep their height on every device. Only their width follows the
    /// width the grid gets. The tones contrast with the background the grid sits on.
    struct Layout: Equatable {

        enum Arrangement: Equatable {
            /// Rows of tiles that all have `tileHeight`.
            case grid
            /// Columns that fill the height the collage gets. In each column a short tile and a
            /// tall tile take turns, and each column starts the other way round from the one
            /// before it. `shortTileFraction` is the share of the height a short tile gets.
            case staggeredColumns(shortTileFraction: CGFloat)
        }

        let columnCount: Int
        let rowCount: Int
        /// The height of every tile in a `.grid`. A `.staggeredColumns` collage ignores it.
        let tileHeight: CGFloat
        let placeholderTones: [WMFImageCollageTileViewModel.PlaceholderTone]
        let arrangement: Arrangement
        let spacing: CGFloat
        let cornerRadius: CGFloat

        init(
            columnCount: Int,
            rowCount: Int,
            tileHeight: CGFloat,
            placeholderTones: [WMFImageCollageTileViewModel.PlaceholderTone],
            arrangement: Arrangement = .grid,
            spacing: CGFloat = 0,
            cornerRadius: CGFloat = 0
        ) {
            self.columnCount = columnCount
            self.rowCount = rowCount
            self.tileHeight = tileHeight
            self.placeholderTones = placeholderTones
            self.arrangement = arrangement
            self.spacing = spacing
            self.cornerRadius = cornerRadius
        }

        var tileCount: Int { columnCount * rowCount }

        /// Three columns by two rows, the header of the Discover list screen.
        nonisolated static let header = Layout(columnCount: 3, rowCount: 2, tileHeight: 134, placeholderTones: [.neutral, .neutralSubtle])
        /// Two columns by two rows, the thumbnail on the Discover entry card in the Saved tab. The
        /// card is painted `midBackground`, so its tiles use the two other backgrounds.
        static let entryCard = Layout(columnCount: 2, rowCount: 2, tileHeight: 64, placeholderTones: [.neutral, .paper])
        /// Two columns of rounded tiles with gaps: short over tall, then tall over short. It fills
        /// the height it gets, and sits on a colored background, so its tiles are translucent.
        static let staggered = Layout(
            columnCount: 2,
            rowCount: 2,
            tileHeight: 0,
            placeholderTones: [.translucent],
            arrangement: .staggeredColumns(shortTileFraction: 0.3),
            spacing: 16,
            cornerRadius: 16
        )

        func placeholderTone(row: Int, column: Int) -> WMFImageCollageTileViewModel.PlaceholderTone {
            placeholderTones[(row + column) % placeholderTones.count]
        }

        /// The tile heights of one column of a `.staggeredColumns` collage that is `totalHeight`
        /// tall. Every column has the same total height.
        func staggeredTileHeights(column: Int, totalHeight: CGFloat) -> [CGFloat] {
            guard case .staggeredColumns(let shortTileFraction) = arrangement, rowCount > 0 else { return [] }
            let available = max(0, totalHeight - spacing * CGFloat(rowCount - 1))
            let weights = (0..<rowCount).map { row in
                (row + column) % 2 == 0 ? shortTileFraction : 1 - shortTileFraction
            }
            let totalWeight = weights.reduce(0, +)
            guard totalWeight > 0 else { return Array(repeating: available / CGFloat(rowCount), count: rowCount) }
            return weights.map { available * $0 / totalWeight }
        }
    }

    /// Changes with every instance, so a view that swaps collages rebuilds its tiles.
    let id = UUID()
    let layout: Layout
    let tiles: [WMFImageCollageTileViewModel]

    /// Images that load from the network.
    convenience init(imageURLs: [URL], layout: Layout = .header) {
        self.init(images: imageURLs.map { .remote($0) }, layout: layout)
    }

    /// Images that ship with the app. They show at once, also offline.
    convenience init(bundledImages: [UIImage], layout: Layout = .header) {
        self.init(images: bundledImages.map { .bundled($0) }, layout: layout)
    }

    private init(images: [WMFImageCollageTileViewModel.Image], layout: Layout) {
        self.layout = layout
        let visibleImages = Array(images.prefix(layout.tileCount))
        tiles = (0..<layout.tileCount).map { index in
            let image = index < visibleImages.count ? visibleImages[index] : nil
            let placeholderTone = layout.placeholderTone(row: index / layout.columnCount, column: index % layout.columnCount)
            return WMFImageCollageTileViewModel(index: index, image: image, placeholderTone: placeholderTone)
        }
    }

    /// True when at least one tile has an image to show.
    var hasImages: Bool {
        tiles.contains { $0.imageURL != nil || $0.uiImage != nil }
    }

    var rows: [[WMFImageCollageTileViewModel]] {
        stride(from: 0, to: tiles.count, by: layout.columnCount).map { start in
            Array(tiles[start..<min(start + layout.columnCount, tiles.count)])
        }
    }

    /// The tiles column by column, for `.staggeredColumns`. The images fill the first column top
    /// to bottom, then the next one.
    var columns: [[WMFImageCollageTileViewModel]] {
        stride(from: 0, to: tiles.count, by: layout.rowCount).map { start in
            Array(tiles[start..<min(start + layout.rowCount, tiles.count)])
        }
    }
}

@MainActor
final class WMFImageCollageTileViewModel: ObservableObject, Identifiable {

    /// The background tones behind the tiles. A tile with no image, or whose image has not
    /// loaded yet, shows its tone. The layout picks two of them and alternates them in a
    /// checkerboard, the way the design does.
    enum PlaceholderTone: Equatable {
        case neutral
        case neutralSubtle
        case paper
        /// A light veil over the background the collage sits on, whatever its color.
        case translucent

        func color(for theme: WMFTheme) -> UIColor {
            switch self {
            case .translucent:
                return WMFColor.white.withAlphaComponent(0.12)
            case .neutral:
                return theme.baseBackground
            case .neutralSubtle:
                return theme.midBackground
            case .paper:
                return theme.paperBackground
            }
        }
    }

    let id: Int
    let imageURL: URL?
    let placeholderTone: PlaceholderTone
    @Published var uiImage: UIImage?

    private var imageTask: Task<Void, Never>?

    enum Image {
        case remote(URL)
        case bundled(UIImage)
    }

    init(index: Int, image: Image?, placeholderTone: PlaceholderTone) {
        self.id = index
        self.placeholderTone = placeholderTone
        switch image {
        case .remote(let url):
            imageURL = url
        case .bundled(let uiImage):
            imageURL = nil
            self.uiImage = uiImage
        case nil:
            imageURL = nil
        }
    }

    func loadImageIfNeeded() {
        guard uiImage == nil, imageTask == nil, let imageURL else { return }
        imageTask = Task { [weak self] in
            guard let data = try? await WMFImageDataController.shared.fetchImageData(url: imageURL),
                  !Task.isCancelled else { return }
            self?.uiImage = UIImage(data: data)
        }
    }

    deinit {
        imageTask?.cancel()
    }
}
