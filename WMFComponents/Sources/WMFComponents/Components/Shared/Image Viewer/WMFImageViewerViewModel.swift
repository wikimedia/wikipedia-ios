import UIKit
import WMFData

@MainActor
public final class WMFImageViewerViewModel: ObservableObject {
    
    // MARK: - Nested Types
    
    public struct Image: Identifiable, Sendable {
        public let id: String
        public let url: URL
        
        public init(id: String = UUID().uuidString, url: URL) {
            self.id = id
            self.url = url
        }
    }
    
    // MARK: - Properties
    
    public let images: [Image]
    
    @Published public var currentImageID: String?
    @Published public private(set) var loadedImages: [String: UIImage]
    @Published public private(set) var failedImageIDs: Set<String> = []
    
    public var didFailToLoadImage: (@MainActor (Error) -> Void)?
    
    private let fetchImageData: @Sendable (URL) async throws -> Data
    
    public var currentIndex: Int? {
        images.firstIndex { $0.id == currentImageID }
    }
    
    // MARK: - Lifecycle
    
    public init(
        images: [Image],
        initialImageID: String? = nil,
        fetchImageData: @escaping @Sendable (URL) async throws -> Data) {
            self.images = images
            self.currentImageID = images.contains { $0.id == initialImageID } ? initialImageID : images.first?.id
            self.fetchImageData = fetchImageData
            self.loadedImages = [:]
    }
    
    public func loadImageIfNeeded(for imageID: String) async {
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
                markFailed(imageID, error: WMFServiceError.unexpectedResponse)
                return
            }
            loadedImages[imageID] = uiImage
        } catch {
            guard !Task.isCancelled else {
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
