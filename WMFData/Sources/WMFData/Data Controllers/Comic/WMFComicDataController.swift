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
    private let deviceDate: @Sendable () -> Date

    public init(developerSettingsDataController: WMFDeveloperSettingsDataController = .shared, deviceDate: @escaping @Sendable () -> Date = { Date() }) {
        self.developerSettingsDataController = developerSettingsDataController
        self.deviceDate = deviceDate
    }

    /// The time that release dates are compared against. It is the device date while the bundled
    /// content is in use. Otherwise it is the server's time from the `Date` header of the feature
    /// config response, plus the time that has passed on the device since the config was fetched. It
    /// is nil when the config has no server date, which releases nothing.
    private var now: Date? {
        if usesLocalConfig {
            return deviceDate()
        }
        return developerSettingsDataController.loadFeatureConfig()?.estimatedServerDate(now: deviceDate())
    }

    /// The episodes of the series that are released, in their original order. An episode is released
    /// once its release date is not after the current time. Without a current time nothing is released.
    public func releasedEpisodes(in series: WMFComicsConfig.Series) -> [WMFComicsConfig.Episode] {
        guard let now else {
            return []
        }
        return series.episodes.filter { $0.releaseDate <= now }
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
