import Foundation

public nonisolated protocol WMFImageViewerImageProviding: Sendable {
    func imageData(for imageID: String) async throws -> Data
}
