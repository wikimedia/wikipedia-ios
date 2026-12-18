import Foundation


public struct WMFComicsConfig: Codable, Sendable, Equatable {

    public let enabled: Bool
    public let version: Int
    public let series: [Series]

    public struct Series: Codable, Sendable, Equatable {
        public let id: String
        public let title: String
        public let subtitle: String?
        public let description: String?
        public let about: String?
        public let coverImageURL: URL
        public let episodes: [Episode]

        enum CodingKeys: String, CodingKey {
            case id, title, subtitle, description, about, episodes
            case coverImageURL = "coverImageUrl"
        }

        public init(id: String, title: String, subtitle: String? = nil, description: String? = nil, about: String? = nil, coverImageURL: URL, episodes: [Episode]) {
            self.id = id
            self.title = title
            self.subtitle = subtitle
            self.description = description
            self.about = about
            self.coverImageURL = coverImageURL
            self.episodes = episodes
        }

    }

    public struct Episode: Codable, Sendable, Equatable {
        /// When the episode is released. In the config it is a string such as `2026-11-04T00:00:00Z`.
        /// An episode whose date cannot be read fails to decode.
        public let releaseDate: Date
        public let title: String
        public let description: String
        public let overview: String?
        public let transcript: String?
        public let thumbnailURL: URL?
        public let pages: [Page]

        enum CodingKeys: String, CodingKey {
            case releaseDate, title, description, overview, transcript, pages
            case thumbnailURL = "thumbnailUrl"
        }

        public init(releaseDate: Date, title: String, description: String, overview: String? = nil, transcript: String? = nil, thumbnailURL: URL? = nil, pages: [Page]) {
            self.releaseDate = releaseDate
            self.title = title
            self.description = description
            self.overview = overview
            self.transcript = transcript
            self.thumbnailURL = thumbnailURL
            self.pages = pages
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let releaseDateString = try container.decode(String.self, forKey: .releaseDate)
            guard let releaseDate = DateFormatter.mediaWikiAPIDateFormatter.date(from: releaseDateString) else {
                throw DecodingError.dataCorruptedError(forKey: .releaseDate, in: container, debugDescription: "Expected a date like 2026-11-04T00:00:00Z.")
            }
            self.releaseDate = releaseDate
            title = try container.decode(String.self, forKey: .title)
            description = try container.decode(String.self, forKey: .description)
            overview = try container.decodeIfPresent(String.self, forKey: .overview)
            transcript = try container.decodeIfPresent(String.self, forKey: .transcript)
            thumbnailURL = try container.decodeIfPresent(URL.self, forKey: .thumbnailURL)
            pages = try container.decode([Page].self, forKey: .pages)
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(DateFormatter.mediaWikiAPIDateFormatter.string(from: releaseDate), forKey: .releaseDate)
            try container.encode(title, forKey: .title)
            try container.encode(description, forKey: .description)
            try container.encodeIfPresent(overview, forKey: .overview)
            try container.encodeIfPresent(transcript, forKey: .transcript)
            try container.encodeIfPresent(thumbnailURL, forKey: .thumbnailURL)
            try container.encode(pages, forKey: .pages)
        }

    }

    public struct Page: Codable, Sendable, Equatable {
        public let imageURL: URL
        public let altText: String?

        enum CodingKeys: String, CodingKey {
            case altText
            case imageURL = "imageUrl"
        }

        public init(imageURL: URL, altText: String? = nil) {
            self.imageURL = imageURL
            self.altText = altText
        }
    }

    public init(enabled: Bool, version: Int, series: [Series]) {
        self.enabled = enabled
        self.version = version
        self.series = series
    }

}
