import Foundation
import Testing
import UIKit
@testable import WMFComponents

@MainActor
final class WMFImageViewerViewModelTests {
    
    private actor ImageDataRecorder {
        private(set) var requestedURLs: [URL]
        
        init(requestedURLs: [URL] = []) {
            self.requestedURLs = requestedURLs
        }
        
        func imageData(for url: URL) async throws -> Data {
            requestedURLs.append(url)
            return UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }.pngData()!
        }
    }
    
    private func makeImages(count: Int) -> [WMFImageViewerViewModel.Image] {
        var images: [WMFImageViewerViewModel.Image] = []
        for i in 0..<count {
            images.append(WMFImageViewerViewModel.Image(id: String(i), url: URL(string: "https://en.wikipedia.org/wiki/\(i)")!))
        }
        return images
    }
    
    private func makeViewModel(
        imageCount: Int,
        initialImageID: String? = nil,
        recorder: ImageDataRecorder = ImageDataRecorder()
    ) -> WMFImageViewerViewModel {
        WMFImageViewerViewModel(images: makeImages(count: imageCount), initialImageID: initialImageID) { url in
            return try await recorder.imageData(for: url)
        }
    }
    
    @Test func opensOnTheInitialImage() {
        let viewModel = makeViewModel(imageCount: 3, initialImageID: "1")
        #expect(viewModel.currentImageID == "1")
        #expect(viewModel.currentIndex == 1)
    }
    
    @Test func followsCurrentImage() {
        let viewModel = makeViewModel(imageCount: 3, initialImageID: "1")
        viewModel.currentImageID = "2"
        #expect(viewModel.currentIndex == 2)
    }
    
    @Test func hasNoIndexWithoutImages() {
        let viewModel = makeViewModel(imageCount: 0)
        #expect(viewModel.currentIndex == nil)
    }
    
    @Test func opensOnTheFirstImageWhenTheInitialIDIsUnknown() {
        let viewModel = makeViewModel(imageCount: 3, initialImageID: "99")
        #expect(viewModel.currentImageID == "0")
    }
    
    @Test func loadsAnImage() async throws {
        let recorder = ImageDataRecorder()
        let viewModel = makeViewModel(imageCount: 3, recorder: recorder)
        await viewModel.loadImageIfNeeded(for: "0")
        #expect(viewModel.loadedImages["0"] != nil)
        #expect(await recorder.requestedURLs == [viewModel.images[0].url])
    }
    
    @Test func doesNotLoadAnImageItAlreadyHas() async throws {
        let recorder = ImageDataRecorder()
        let viewModel = makeViewModel(imageCount: 3, recorder: recorder)
        await viewModel.loadImageIfNeeded(for: "0")
        #expect(await recorder.requestedURLs.count == 1)
        await viewModel.loadImageIfNeeded(for: "0")
        #expect(await recorder.requestedURLs.count == 1)
    }
}
