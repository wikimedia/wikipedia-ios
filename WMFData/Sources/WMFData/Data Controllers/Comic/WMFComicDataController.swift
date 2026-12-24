import Foundation

/// The Comic row in the profile menu (T448988). A nil entry point means the row is hidden.
public struct WMFComicEntryPoint: Equatable, Sendable {
    /// Whether the row shows its dot.
    public let showsIndicator: Bool

    public init(showsIndicator: Bool) {
        self.showsIndicator = showsIndicator
    }
}

/// Decides what the app shows of the Revision History Comic (T445639), so that callers do not
/// need to know where the answer comes from.
///
/// For now the developer settings are the only source. The episode manifest (T448982) will add
/// the kill switch, which hides the entry point for everyone, and the real trigger for the dot.
public final class WMFComicDataController: Sendable {

    private let developerSettingsDataController: WMFDeveloperSettingsDataController

    public init(developerSettingsDataController: WMFDeveloperSettingsDataController = .shared) {
        self.developerSettingsDataController = developerSettingsDataController
    }

    public var entryPoint: WMFComicEntryPoint? {
        guard developerSettingsDataController.enableComic else {
            return nil
        }
        return WMFComicEntryPoint(showsIndicator: developerSettingsDataController.forceComicEntryPointIndicator)
    }
}
