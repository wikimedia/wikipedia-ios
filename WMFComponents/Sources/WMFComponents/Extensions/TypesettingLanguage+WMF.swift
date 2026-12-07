import SwiftUI

extension TypesettingLanguage {

    /// The typesetting language for a wiki language code. Without a code, the text follows the device language.
    public static func forLanguageCode(_ languageCode: String?) -> TypesettingLanguage {
        guard let languageCode else { return .automatic }
        return .explicit(Locale.Language(identifier: languageCode))
    }
}
