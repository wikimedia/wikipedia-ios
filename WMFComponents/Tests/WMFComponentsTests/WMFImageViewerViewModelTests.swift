import Foundation
import Testing
import UIKit
@testable import WMFComponents

@MainActor
final class WMFImageViewerViewModelTests {
    
    private actor ImageDataRecorder {
        private(set) var requestedURLs: [URL]
        private var shouldFail: Bool
        
        init(requestedURLs: [URL] = [], shouldFail: Bool = false) {
            self.requestedURLs = requestedURLs
            self.shouldFail = shouldFail
        }
        
        func setShouldFail(_ shouldFail: Bool) {
            self.shouldFail = shouldFail
        }
        
        func imageData(for url: URL) async throws -> Data {
            requestedURLs.append(url)
            if shouldFail {
                throw URLError(.notConnectedToInternet)
            }
            return UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }.pngData()!
        }
    }
    
    @MainActor private final class FailureCounter {
        var count = 0
        var lastError: Error?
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
        WMFImageViewerViewModel(images: makeImages(count: imageCount), initialImageID: initialImageID, localizedStrings: .init(title: "Title", closeAccessibilityLabel: "Close")) { url in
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
    
    @Test func advancesToTheNextAndPreviousImage() {
        let viewModel = makeViewModel(imageCount: 3, initialImageID: "1")
        viewModel.advance(by: 1)
        #expect(viewModel.currentImageID == "2")
        viewModel.advance(by: -1)
        viewModel.advance(by: -1)
        #expect(viewModel.currentImageID == "0")
    }
    
    @Test func doesNotAdvancePastEitherEnd() {
        let viewModel = makeViewModel(imageCount: 2)
        viewModel.advance(by: -1)
        #expect(viewModel.currentImageID == "0")
        viewModel.advance(by: 1)
        viewModel.advance(by: 1)
        #expect(viewModel.currentImageID == "1")
    }
    
    @Test func doesNotAdvanceWithoutImages() {
        let viewModel = makeViewModel(imageCount: 0)
        viewModel.advance(by: 1)
        #expect(viewModel.currentImageID == nil)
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
    
    @Test func loadsTheCurrentAndNextImages() async throws {
        let recorder = ImageDataRecorder()
        let viewModel = makeViewModel(imageCount: 4, initialImageID: "1", recorder: recorder)
        await viewModel.loadCurrentAndNextImages()
        #expect(viewModel.loadedImages["1"] != nil)
        #expect(viewModel.loadedImages["2"] != nil)
        #expect(await recorder.requestedURLs.count == 2)
    }
    
    @Test func doesNotLoadPastTheLastImage() async throws {
        let recorder = ImageDataRecorder()
        let viewModel = makeViewModel(imageCount: 3, initialImageID: "2", recorder: recorder)
        await viewModel.loadCurrentAndNextImages()
        #expect(await recorder.requestedURLs == [viewModel.images[2].url])
    }
    
    @Test func doesNotReportAFailureToPrefetchTheNextImage() async throws {
        let viewModel = makeViewModel(imageCount: 3, recorder: ImageDataRecorder(shouldFail: true))
        let failures = FailureCounter()
        viewModel.didFailToLoadImage = { error in
            failures.count += 1
            failures.lastError = error
        }
        await viewModel.loadCurrentAndNextImages()
        #expect(failures.count == 1)
        #expect(viewModel.failedImageIDs == ["0"])
    }
    
    @Test func marksAnImageFailedWhenItCannotBeLoaded() async throws {
        let viewModel = makeViewModel(imageCount: 3, recorder: ImageDataRecorder(shouldFail: true))
        await viewModel.loadImageIfNeeded(for: "0")
        #expect(viewModel.failedImageIDs == ["0"])
        #expect(viewModel.loadedImages["0"] == nil)
    }
    
    @Test func reportsAFailureToLoadAnImage() async throws {
        let viewModel = makeViewModel(imageCount: 3, recorder: ImageDataRecorder(shouldFail: true))
        let failures = FailureCounter()
        viewModel.didFailToLoadImage = { error in
            failures.count += 1
            failures.lastError = error
        }
        await viewModel.loadImageIfNeeded(for: "0")
        #expect(failures.count == 1)
        #expect((failures.lastError as? URLError)?.code == .notConnectedToInternet)
    }
    
    @Test func loadsAFailedImageOnTheNextAttempt() async throws {
        let recorder = ImageDataRecorder(shouldFail: true)
        let viewModel = makeViewModel(imageCount: 3, recorder: recorder)
        await viewModel.loadImageIfNeeded(for: "0")
        await recorder.setShouldFail(false)
        await viewModel.loadImageIfNeeded(for: "0")
        #expect(viewModel.loadedImages["0"] != nil)
        #expect(viewModel.failedImageIDs.isEmpty)
    }
    
    @Test func doesNotAffectOtherImagesWhenOneFails() async throws {
        let viewModel = makeViewModel(imageCount: 3, recorder: ImageDataRecorder(shouldFail: true))
        await viewModel.loadImageIfNeeded(for: "0")
        #expect(!viewModel.failedImageIDs.contains("1"))
    }
}
