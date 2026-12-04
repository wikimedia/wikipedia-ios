import Foundation
import UIKit
import Testing
@testable import WMFComponents

@MainActor
@Suite
struct WMFImageCollageViewModelTests {

    private func makeImageURLs(count: Int) -> [URL] {
        (0..<count).compactMap { URL(string: "https://upload.wikimedia.org/image-\($0).jpg") }
    }

    @Test
    func theCollageAlwaysHasSixTilesInTwoRowsOfThree() {
        let viewModel = WMFImageCollageViewModel(imageURLs: [])

        #expect(viewModel.layout == .header)
        #expect(viewModel.tiles.count == 6)
        #expect(viewModel.rows.count == 2)
        #expect(viewModel.rows.allSatisfy { $0.count == 3 })
        #expect(viewModel.rows.flatMap { $0 }.map(\.id) == [0, 1, 2, 3, 4, 5])
    }

    @Test
    func theEntryCardLayoutHasFourTilesInTwoRowsOfTwo() {
        let imageURLs = makeImageURLs(count: 6)
        let viewModel = WMFImageCollageViewModel(imageURLs: imageURLs, layout: .entryCard)

        #expect(viewModel.tiles.count == 4)
        #expect(viewModel.rows.count == 2)
        #expect(viewModel.rows.allSatisfy { $0.count == 2 })
        #expect(viewModel.tiles.map(\.imageURL) == Array(imageURLs.prefix(4)))
        #expect(viewModel.layout.tileHeight == 64)
    }

    @Test
    func hasImagesIsTrueOnlyWithAtLeastOneImage() {
        #expect(WMFImageCollageViewModel(imageURLs: []).hasImages == false)
        #expect(WMFImageCollageViewModel(imageURLs: makeImageURLs(count: 1)).hasImages)
    }

    @Test
    func theFirstSixImagesFillTheTilesInOrder() {
        let imageURLs = makeImageURLs(count: 8)
        let viewModel = WMFImageCollageViewModel(imageURLs: imageURLs)

        #expect(viewModel.tiles.map(\.imageURL) == Array(imageURLs.prefix(6)))
    }

    @Test
    func tilesWithoutAnImageStayEmpty() {
        let imageURLs = makeImageURLs(count: 2)
        let viewModel = WMFImageCollageViewModel(imageURLs: imageURLs)

        #expect(viewModel.tiles.prefix(2).map(\.imageURL) == imageURLs)
        #expect(viewModel.tiles.dropFirst(2).allSatisfy { $0.imageURL == nil })
    }

    @Test
    func theHeaderTilesAlternateTheirTonesInACheckerboard() {
        let viewModel = WMFImageCollageViewModel(imageURLs: [])

        let expectedTones: [WMFImageCollageTileViewModel.PlaceholderTone] = [
            .neutral, .neutralSubtle, .neutral,
            .neutralSubtle, .neutral, .neutralSubtle
        ]
        #expect(viewModel.tiles.map(\.placeholderTone) == expectedTones)
    }

    @Test
    func theEntryCardTilesAlternateTheirTonesInACheckerboard() {
        let viewModel = WMFImageCollageViewModel(imageURLs: [], layout: .entryCard)

        let expectedTones: [WMFImageCollageTileViewModel.PlaceholderTone] = [
            .neutral, .paper,
            .paper, .neutral
        ]
        #expect(viewModel.tiles.map(\.placeholderTone) == expectedTones)
    }

    @Test
    func theEntryCardTonesContrastWithTheCardBackground() {
        let theme = WMFTheme.light

        for tone in WMFImageCollageViewModel.Layout.entryCard.placeholderTones {
            #expect(tone.color(for: theme) != theme.midBackground)
        }
    }

    @Test
    func thePlaceholderTonesMapToTheThemeBackgrounds() {
        let theme = WMFTheme.light

        #expect(WMFImageCollageTileViewModel.PlaceholderTone.neutral.color(for: theme) == theme.baseBackground)
        #expect(WMFImageCollageTileViewModel.PlaceholderTone.neutralSubtle.color(for: theme) == theme.midBackground)
        #expect(WMFImageCollageTileViewModel.PlaceholderTone.paper.color(for: theme) == theme.paperBackground)
    }

    @Test
    func theGridLayoutsKeepNoGapsAndSquareCorners() {
        for layout in [WMFImageCollageViewModel.Layout.header, .entryCard] {
            #expect(layout.arrangement == .grid)
            #expect(layout.spacing == 0)
            #expect(layout.cornerRadius == 0)
        }
    }

    @Test
    func theStaggeredLayoutFillsItsColumnsTopToBottom() {
        let imageURLs = makeImageURLs(count: 4)
        let viewModel = WMFImageCollageViewModel(imageURLs: imageURLs, layout: .staggered)

        #expect(viewModel.columns.map { $0.map(\.imageURL) } == [
            [imageURLs[0], imageURLs[1]],
            [imageURLs[2], imageURLs[3]]
        ])
    }

    @Test
    func theStaggeredColumnsAlternateShortAndTallTiles() {
        let layout = WMFImageCollageViewModel.Layout.staggered
        // 316 points less the 16 point gap leaves 300: 30% for a short tile, 70% for a tall one.
        let first = layout.staggeredTileHeights(column: 0, totalHeight: 316)
        let second = layout.staggeredTileHeights(column: 1, totalHeight: 316)

        #expect(first.map { $0.rounded() } == [90, 210])
        #expect(second.map { $0.rounded() } == [210, 90])
    }

    @Test
    func theStaggeredTilesNeverGetANegativeHeight() {
        let heights = WMFImageCollageViewModel.Layout.staggered.staggeredTileHeights(column: 0, totalHeight: 4)
        #expect(heights.allSatisfy { $0 == 0 })
    }

    @Test
    func aGridHasNoStaggeredHeights() {
        #expect(WMFImageCollageViewModel.Layout.header.staggeredTileHeights(column: 0, totalHeight: 300).isEmpty)
    }

    @Test
    func theTranslucentToneIsTheSameInEveryTheme() {
        let tone = WMFImageCollageTileViewModel.PlaceholderTone.translucent
        #expect(tone.color(for: .light) == tone.color(for: .black))
    }

    @Test
    func bundledImagesShowAtOnceAndLoadNothing() throws {
        let image = try #require(UIImage(systemName: "star"))
        let viewModel = WMFImageCollageViewModel(bundledImages: [image, image], layout: .entryCard)

        #expect(viewModel.hasImages)
        #expect(viewModel.tiles.prefix(2).allSatisfy { $0.uiImage === image && $0.imageURL == nil })
        #expect(viewModel.tiles.dropFirst(2).allSatisfy { $0.uiImage == nil })
    }

    @Test
    func everyCollageHasItsOwnIdentity() {
        let first = WMFImageCollageViewModel(imageURLs: [], layout: .entryCard)
        let second = WMFImageCollageViewModel(imageURLs: [], layout: .entryCard)

        #expect(first.id != second.id)
    }
}
