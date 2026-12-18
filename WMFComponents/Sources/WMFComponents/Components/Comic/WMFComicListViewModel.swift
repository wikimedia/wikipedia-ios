import Foundation

/// A purposely mocked list of the comic's episodes, until the real list UI is built (T448989).
@MainActor
public final class WMFComicListViewModel: ObservableObject {

    public struct Episode: Identifiable, Equatable, Sendable {
        public let id: Int
        public let title: String

        public init(id: Int, title: String) {
            self.id = id
            self.title = title
        }
    }

    public let title: String
    public let episodes: [Episode]

    public var didTapEpisode: (@MainActor @Sendable (Episode) -> Void)?

    public init(title: String, episodes: [Episode]) {
        self.title = title
        self.episodes = episodes
    }

    public func tap(_ episode: Episode) {
        didTapEpisode?(episode)
    }
}
