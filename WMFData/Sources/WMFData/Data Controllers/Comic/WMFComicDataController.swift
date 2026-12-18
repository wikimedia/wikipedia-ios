import Foundation

/// The Comic row in the profile menu (T448988). A nil entry point means the row is hidden.
public struct WMFComicEntryPoint: Equatable, Sendable {
    /// Whether the row shows its dot.
    public let showsIndicator: Bool

    public init(showsIndicator: Bool) {
        self.showsIndicator = showsIndicator
    }
}

public final class WMFComicDataController: Sendable {

    private let developerSettingsDataController: WMFDeveloperSettingsDataController

    public init(developerSettingsDataController: WMFDeveloperSettingsDataController = .shared) {
        self.developerSettingsDataController = developerSettingsDataController
    }

    /// Temporary - will be removed when remote config returns data (T449533)
    private static let bundledConfig: WMFComicsConfig? = {
        guard let url = Bundle.module.url(forResource: "wiki-comics-local", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(WMFComicsConfig.self, from: data)
    }()

    /// Whether the bundled json stands in for the remote config. Needs both the Enable Comic and the
    /// Use Local Comic Config developer settings. (T449533)
    private var usesLocalConfig: Bool {
        developerSettingsDataController.enableComic && developerSettingsDataController.useLocalComicConfig
    }

    /// Nil unless the Enable Comic developer setting is on. Then it is the bundled json while the Use
    /// Local Comic Config developer setting is on, and `iosv1.wikiComics` from the remote config
    /// otherwise. (T449533)
    public var comics: WMFComicsConfig? {
        guard developerSettingsDataController.enableComic else {
            return nil
        }
        let config = usesLocalConfig
            ? Self.bundledConfig
            : developerSettingsDataController.loadFeatureConfig()?.ios.wikiComics
        guard let config, config.enabled else {
            return nil
        }
        return config
    }

    public var entryPoint: WMFComicEntryPoint? {
        guard developerSettingsDataController.enableComic else {
            return nil
        }
        return WMFComicEntryPoint(showsIndicator: developerSettingsDataController.forceComicEntryPointIndicator)
    }
}
