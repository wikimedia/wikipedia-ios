import Foundation

public struct WMFArticleSummary: Decodable, Sendable {
    public let displayTitle: String
    public let description: String?
    public let extractHtml: String
    public let thumbnailURL: URL?
    public let extract: String?

    /// The plain title of the article, with spaces rather than underscores. A caller that did not
    /// know the title beforehand, such as one that asked for a random article, needs this to open
    /// the article. `displayTitle` can hold HTML, so it is no substitute.
    public let title: String?

    enum CodingKeys: String, CodingKey {
        case displayTitle = "displaytitle"
        case description = "description"
        case extractHtml = "extract_html"
        case thumbnail = "thumbnail"
        case extract = "extract"
        case title = "title"
        case titles = "titles"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        displayTitle = try container.decode(String.self, forKey: .displayTitle)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        extractHtml = try container.decode(String.self, forKey: .extractHtml)
        extract = try container.decodeIfPresent(String.self, forKey: .extract)

        // Prefer the normalized title. The top level title is the fallback for responses that
        // have no `titles` object.
        let titles = try? container.nestedContainer(keyedBy: TitlesCodingKeys.self, forKey: .titles)
        let normalizedTitle = (try? titles?.decodeIfPresent(String.self, forKey: .normalized)) ?? nil
        let topLevelTitle = (try? container.decodeIfPresent(String.self, forKey: .title)) ?? nil
        title = normalizedTitle ?? topLevelTitle

        // Decode thumbnail URL from the thumbnail object
        if let thumbnailContainer = try? container.nestedContainer(keyedBy: ThumbnailCodingKeys.self, forKey: .thumbnail) {
            let source = try thumbnailContainer.decode(String.self, forKey: .source)
            thumbnailURL = URL(string: source)
        } else {
            thumbnailURL = nil
        }
    }

    private enum ThumbnailCodingKeys: String, CodingKey {
        case source
    }

    private enum TitlesCodingKeys: String, CodingKey {
        case normalized
    }

    public init(displayTitle: String, description: String?, extractHtml: String, thumbnailURL: URL?, extract: String?, title: String? = nil) {
        self.displayTitle = displayTitle
        self.description = description
        self.extractHtml = extractHtml
        self.thumbnailURL = thumbnailURL
        self.extract = extract
        self.title = title
    }
}
