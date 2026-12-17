import UIKit
import WMFData

@MainActor
public final class WMFImageViewerViewModel: ObservableObject {
    
    // MARK: - Nested Types
    
    public struct LocalizedStrings: Sendable {
        public let title: String
        public let subtitle: String?
        public let closeAccessibilityLabel: String
        
        public init(title: String, subtitle: String? = nil, closeAccessibilityLabel: String) {
            self.title = title
            self.subtitle = subtitle
            self.closeAccessibilityLabel = closeAccessibilityLabel
        }
    }
    
    public struct Image: Identifiable, Sendable {
        public let id: String
        public let url: URL
        public let altText: String?
        
        public init(id: String = UUID().uuidString, url: URL, altText: String? = nil) {
            self.id = id
            self.url = url
            self.altText = altText
        }
    }
    
    // MARK: - Properties
    
    public let localizedStrings: LocalizedStrings
    public let images: [Image]
    
    @Published public var currentImageID: String?
    @Published public private(set) var loadedImages: [String: UIImage]
    @Published public private(set) var failedImageIDs: Set<String> = []
    
    public var didFailToLoadImage: (@MainActor @Sendable (Error) -> Void)?
    
    private let fetchImageData: @Sendable (URL) async throws -> Data
    
    public var currentIndex: Int? {
        images.firstIndex { $0.id == currentImageID }
    }
    
    // MARK: - Lifecycle
    
    public init(
        images: [Image],
        initialImageID: String? = nil,
        localizedStrings: LocalizedStrings,
        fetchImageData: @escaping @Sendable (URL) async throws -> Data) {
            self.images = images
            self.localizedStrings = localizedStrings
            self.currentImageID = images.contains { $0.id == initialImageID } ? initialImageID : images.first?.id
            self.fetchImageData = fetchImageData
            self.loadedImages = [:]
    }
    
    /// Moves to the image `offset` away from the current one. Does nothing past either end.
    public func advance(by offset: Int) {
        guard let currentIndex, images.indices.contains(currentIndex + offset) else {
            return
        }
        currentImageID = images[currentIndex + offset].id
    }
    
    /// Loads the current image, and the one after it so the next swipe lands on a loaded image.
    public func loadCurrentAndNextImages() async {
        guard let currentIndex else {
            return
        }
        
        async let current: Void = loadImageIfNeeded(for: images[currentIndex].id)
        if images.indices.contains(currentIndex + 1) {
            await loadImageIfNeeded(for: images[currentIndex + 1].id, reportsFailure: false)
        }
        await current
    }
    
    func loadImageIfNeeded(for imageID: String, reportsFailure: Bool = true) async {
        guard loadedImages[imageID] == nil else {
            return
        }
        
        guard let image = images.first(where: { $0.id == imageID }) else {
            return
        }
        
        if failedImageIDs.contains(imageID) {
            failedImageIDs.remove(imageID)
        }
        
        do {
            let imageData = try await fetchImageData(image.url)
            guard let uiImage = UIImage(data: imageData) else {
                if reportsFailure {
                    markFailed(imageID, error: WMFServiceError.unexpectedResponse)
                }
                return
            }
            loadedImages[imageID] = uiImage
        } catch {
            guard !Task.isCancelled, reportsFailure else {
                return
            }
            markFailed(imageID, error: error)
        }
    }
    
    private func markFailed(_ imageID: String, error: Error) {
        failedImageIDs.insert(imageID)
        didFailToLoadImage?(error)
    }
    
}
