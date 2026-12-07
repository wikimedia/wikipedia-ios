import Foundation

struct Wikipedia: Codable {
    let languageCode: String
    let languageName: String
    let localName: String
    let altISOCode: String?
    /// A closed Wikipedia is read-only. The user cannot add its language, but a user who has the language keeps it.
    let isClosed: Bool?

    enum CodingKeys: String, CodingKey {
        case languageCode
        case languageName
        case localName
        case altISOCode
        case isClosed = "closed"
    }
}

struct WikipediaLanguageVariant: Codable {
    let languageCode: String
    let languageVariantCode: String
    let legacyLanguageVariantCode: String
    let languageName: String
    let localName: String
}
