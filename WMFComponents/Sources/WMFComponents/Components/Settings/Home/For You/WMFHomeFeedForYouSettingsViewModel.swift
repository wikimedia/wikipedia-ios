import SwiftUI
import WMFNativeLocalizations
import WMFData

@MainActor
public final class WMFHomeFeedForYouSettingsViewModel: ObservableObject {

    public enum Module: CaseIterable {
        case basedOnYourInterests
        case becauseYouRead
        case continueReading
        case placesOfInterest
        case random
        case games
    }

    let title = WMFLocalizedString("home-feed-for-you-settings-title", value: "Modules", comment: "Navigation bar title for the For You modules settings screen.")
    let headerText = WMFLocalizedString("home-feed-for-you-settings-header", value: "Turning off a module hides it from your \"For you\" feed. You can re-enable it here at any time.", comment: "Header text describing what turning For You feed modules on or off does.")

    private let homeDataController: WMFHomeDataController

    @Published public var basedOnYourInterestsIsOn: Bool
    @Published public var becauseYouReadIsOn: Bool
    @Published public var continueReadingIsOn: Bool
    @Published public var placesOfInterestIsOn: Bool
    @Published public var randomIsOn: Bool
    @Published public var gamesIsOn: Bool

    public var onToggleModule: ((Module, Bool) -> Void)?
    private let logToggleModule: ((Module, Bool) -> Void)

    public private(set) var sections: [SettingsSection] = []

    public init(homeDataController: WMFHomeDataController = .shared, logToggleModule: @escaping (Module, Bool) -> Void) {
        self.homeDataController = homeDataController
        self.basedOnYourInterestsIsOn = homeDataController.forYouBasedOnInterestsIsOn()
        self.becauseYouReadIsOn = homeDataController.forYouBecauseYouReadIsOn()
        self.continueReadingIsOn = homeDataController.forYouContinueReadingIsOn()
        self.placesOfInterestIsOn = homeDataController.forYouPlacesOfInterestIsOn()
        self.randomIsOn = homeDataController.forYouRandomIsOn()
        self.gamesIsOn = homeDataController.forYouGamesIsOn()
        self.logToggleModule = logToggleModule
        self.onToggleModule = { [weak self] module, isOn in
            guard let self else { return }
            switch module {
            case .basedOnYourInterests: self.homeDataController.setForYouBasedOnInterestsIsOn(isOn)
            case .becauseYouRead: self.homeDataController.setForYouBecauseYouReadIsOn(isOn)
            case .continueReading: self.homeDataController.setForYouContinueReadingIsOn(isOn)
            case .placesOfInterest: self.homeDataController.setForYouPlacesOfInterestIsOn(isOn)
            case .random: self.homeDataController.setForYouRandomIsOn(isOn)
            case .games: self.homeDataController.setForYouGamesIsOn(isOn)
            }
            self.logToggleModule(module, isOn)
        }
        self.sections = buildSections()
    }

    private func buildSections() -> [SettingsSection] {
        let basedOnYourInterests = SettingsItem(
            image: nil,
            color: nil,
            title: WMFLocalizedString("home-feed-for-you-based-on-interests-title", value: "Based on your interests", comment: "Title for the Based on your interests module toggle."),
            subtitle: WMFLocalizedString("home-feed-for-you-based-on-interests-subtitle", value: "Articles tailored to the topics you chose.", comment: "Subtitle describing the Based on your interests module."),
            accessory: .toggle(binding(for: .basedOnYourInterests)),
            action: nil
        )

        let becauseYouRead = SettingsItem(
            image: nil,
            color: nil,
            title: WMFLocalizedString("home-feed-for-you-because-you-read-title", value: "Because you read", comment: "Title for the Because you read module toggle."),
            subtitle: WMFLocalizedString("home-feed-for-you-because-you-read-subtitle", value: "Suggestions based on a recent article from your history", comment: "Subtitle describing the Because you read module."),
            accessory: .toggle(binding(for: .becauseYouRead)),
            action: nil
        )

        let continueReading = SettingsItem(
            image: nil,
            color: nil,
            title: CommonStrings.continueReadingTitle,
            subtitle: WMFLocalizedString("home-feed-for-you-continue-reading-subtitle", value: "Jump back into articles you didn't finish", comment: "Subtitle describing the Continue reading module."),
            accessory: .toggle(binding(for: .continueReading)),
            action: nil
        )

        let placesOfInterest = SettingsItem(
            image: nil,
            color: nil,
            title: WMFLocalizedString("home-feed-for-you-places-of-interest-title", value: "Places of interest", comment: "Title for the Places of interest module toggle."),
            subtitle: WMFLocalizedString("home-feed-for-you-places-of-interest-subtitle", value: "Based on your location in Places", comment: "Subtitle describing the Places of interest module, which shows articles near the last location the reader viewed in the Places tab."),
            accessory: .toggle(binding(for: .placesOfInterest)),
            action: nil
        )

        let random = SettingsItem(
            image: nil,
            color: nil,
            title: WMFHomeLocalizedStrings.randomArticle,
            subtitle: WMFLocalizedString("home-feed-for-you-random-subtitle", value: "A new random article every day", comment: "Subtitle describing the Random article module in the For You feed settings."),
            accessory: .toggle(binding(for: .random)),
            action: nil
        )

        let games = SettingsItem(
            image: nil,
            color: nil,
            title: WMFLocalizedString("home-feed-for-you-games-title", value: "Games", comment: "Title for the Games module toggle in the For You feed settings. The module shows the first question of the day's \"Which came first?\" game."),
            subtitle: WMFLocalizedString("home-feed-for-you-games-subtitle", value: "A preview of today's game", comment: "Subtitle describing the Games module in the For You feed settings."),
            accessory: .toggle(binding(for: .games)),
            action: nil
        )

        // The order the modules are specified in: Based on your interests, Because you read,
        // Continue reading, Places of interest, Discover recommendations, Random, Games. Discover
        // recommendations goes in its place when it ships.
        // Places of interest, Random and Games are behind a developer setting. Without it they have no row.
        var items = [basedOnYourInterests, becauseYouRead, continueReading]
        if homeDataController.areNewForYouModulesAvailable() {
            items += [placesOfInterest, random, games]
        }
        return [
            SettingsSection(header: headerText, footer: nil, items: items)
        ]
    }

    private func binding(for module: Module) -> Binding<Bool> {
        Binding(
            get: { [weak self] in
                guard let self else { return false }
                switch module {
                case .basedOnYourInterests: return self.basedOnYourInterestsIsOn
                case .becauseYouRead: return self.becauseYouReadIsOn
                case .continueReading: return self.continueReadingIsOn
                case .placesOfInterest: return self.placesOfInterestIsOn
                case .random: return self.randomIsOn
                case .games: return self.gamesIsOn
                }
            },
            set: { [weak self] newValue in
                guard let self else { return }
                switch module {
                case .basedOnYourInterests: self.basedOnYourInterestsIsOn = newValue
                case .becauseYouRead: self.becauseYouReadIsOn = newValue
                case .continueReading: self.continueReadingIsOn = newValue
                case .placesOfInterest: self.placesOfInterestIsOn = newValue
                case .random: self.randomIsOn = newValue
                case .games: self.gamesIsOn = newValue
                }
                self.onToggleModule?(module, newValue)
            }
        )
    }
}
