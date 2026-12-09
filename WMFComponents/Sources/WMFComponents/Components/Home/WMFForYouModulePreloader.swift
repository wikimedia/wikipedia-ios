import Foundation
import WMFData

/// Loads the data for the module that comes after the one on the screen.
@MainActor
final class WMFForYouModulePreloader {
    
    private nonisolated struct CardInput: Sendable {
        let project: WMFProject
        let title: String
    }

    private let summaryDataController: WMFArticleSummaryDataControlling & Sendable

    private let preloadsImages: Bool

    /// By card, not by page: the Places of interest page keeps its id when its cards change.
    private var preloadedCardKeys: Set<String> = []
    private var tasks: [Task<Void, Never>] = []

    init(
        summaryDataController: WMFArticleSummaryDataControlling & Sendable = WMFArticleSummaryDataController.shared,
        preloadsImages: Bool = true
    ) {
        self.summaryDataController = summaryDataController
        self.preloadsImages = preloadsImages
    }

    /// Pages with no article cards, such as the Places prompt and the Games card, have nothing to
    /// preload, so they do not take one of the two places.
    func preloadInitialModules(in pages: [WMFForYouPageViewModel], hiddenCardKeys: Set<String> = []) {
        preload(pages: Array(pages.filter { !$0.articleViewModels.isEmpty }.prefix(2)), hiddenCardKeys: hiddenCardKeys)
    }

    /// Preloads the next page with article cards after `moduleID`.
    func preloadModule(after moduleID: UUID?, in pages: [WMFForYouPageViewModel], hiddenCardKeys: Set<String> = []) {
        guard let moduleID,
              let index = pages.firstIndex(where: { $0.id == moduleID }),
              let nextPage = pages[(index + 1)...].first(where: { !$0.articleViewModels.isEmpty }) else {
            return
        }
        preload(pages: [nextPage], hiddenCardKeys: hiddenCardKeys)
    }

    /// Preloads one page, such as the page on the screen when its cards change.
    func preload(page: WMFForYouPageViewModel, hiddenCardKeys: Set<String> = []) {
        preload(pages: [page], hiddenCardKeys: hiddenCardKeys)
    }

    private func preload(pages: [WMFForYouPageViewModel], hiddenCardKeys: Set<String>) {
        for page in pages {
            let cards = page.articleViewModels
                .filter { !hiddenCardKeys.contains($0.cardUniqueKey) && preloadedCardKeys.insert($0.cardUniqueKey).inserted }
                .map { CardInput(project: $0.project, title: $0.title) }
            guard !cards.isEmpty else { continue }

            let summaryDataController = self.summaryDataController
            let preloadsImages = self.preloadsImages
            let task = Task {
                await withTaskGroup(of: Void.self) { group in
                    for card in cards {
                        group.addTask {
                            await Self.preloadCard(card, summaryDataController: summaryDataController, preloadsImages: preloadsImages)
                        }
                    }
                }
            }
            tasks.append(task)
        }
    }

    /// Does the same fetches as `WMFForYouArticleCardViewModel.load()`, in the same sequence. Each
    /// URL and cache key must be equal to what the card requests.
    private nonisolated static func preloadCard(
        _ card: CardInput,
        summaryDataController: WMFArticleSummaryDataControlling & Sendable,
        preloadsImages: Bool
    ) async {
        guard let summary = try? await summaryDataController.fetchArticleSummary(project: card.project, title: card.title) else {
            return
        }
        guard preloadsImages, let thumbnailURL = summary.thumbnailURL else {
            return
        }

        let data: Data
        if let largeURL = await WMFForYouArticleCardViewModel.upsizedThumbnailURL(from: thumbnailURL),
           let largeData = try? await WMFImageDataController.shared.fetchImageData(url: largeURL) {
            data = largeData
        } else if let originalData = try? await WMFImageDataController.shared.fetchImageData(url: thumbnailURL) {
            data = originalData
        } else {
            return
        }

        _ = await WMFImageColorSampler.shared.sampledColor(from: data)
    }

    /// Lets a test wait until all preload tasks are complete.
    func waitForAllPreloadTasks() async {
        for task in tasks {
            await task.value
        }
    }

    deinit {
        tasks.forEach { $0.cancel() }
    }
}
