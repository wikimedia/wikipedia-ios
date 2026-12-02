import SwiftUI
import WMFData
import WMFNativeLocalizations

// MARK: - Types

public enum AccessoryType {
    case none
    case toggle(Binding<Bool>)
    case icon(UIImage?)
    case chevron(label: String?)
}

public struct SettingsItem: Identifiable {
    public let id = UUID()
    let image: UIImage?
    let color: UIColor?
    let title: String
    let subtitle: String?
    let showsBetaBadge: Bool
    let accessory: AccessoryType
    let action: (() -> Void)?
    let accessibilityIdentifier: String?

    public init(
        image: UIImage?,
        color: UIColor?,
        title: String,
        subtitle: String?,
        showsBetaBadge: Bool = false,
        accessory: AccessoryType,
        accessibilityIdentifier: String? = nil,
        action: (() -> Void)?
    ) {
        self.image = image
        self.color = color
        self.title = title
        self.subtitle = subtitle
        self.showsBetaBadge = showsBetaBadge
        self.accessory = accessory
        self.accessibilityIdentifier = accessibilityIdentifier
        self.action = action
    }
}

public struct SettingsSection: Identifiable {
    public let id = UUID()
    let header: String?
    let footer: String?
    var items: [SettingsItem]

    public init(header: String?, footer: String?, items: [SettingsItem]) {
        self.header = header
        self.footer = footer
        self.items = items
    }
}

@MainActor
final public class WMFSettingsViewModel: ObservableObject {

    // MARK: - Nested Types

    public struct LocalizedStrings {
        let settingTitle: String
        let doneButtonTitle: String
        let cancelButtonTitle: String
        let accountTitle: String
        let logInTitle: String
        let myLanguagesTitle: String
        let searchTitle: String
        let exploreFeedTitle: String
        let homeFeedTitle: String
        let onTitle: String
        let offTitle: String
        let yirTitle: String
        let pushNotificationsTitle: String
        let readingpreferences: String
        let articleSyncing: String
        let databasePopulation: String
        let clearCacheTitle: String
        let privacyHeader: String
        let privacyPolicyTitle: String
        let termsOfUseTitle: String
        let rateTheAppTitle: String
        let helpTitle: String
        let aboutTitle: String
        let safetyTitle: String

        let donationsHeader = WMFLocalizedString("settings-donations-header", value: "Donations", comment: "Header of the donations section on the settings screen.")
        let recommendationsHeader = WMFLocalizedString("settings-recommendations-header", value: "Recommendations", comment: "Header of the recommendations section on the settings screen. The section holds the Discover reading list row.")
        let donationRemindersTitle = CommonStrings.donationRemindersTitle
        let donationRemindersSubtitleFormat = WMFLocalizedString("settings-donation-reminders-subtitle", value: "Wikipedia will remind you to donate %1$@ every %2$@ articles you read.", comment: "Subtitle of the donation reminders row on the settings screen. %1$@ is the donation amount, %2$@ is the number of articles.")
        let clearDonationHistoryTitle = WMFLocalizedString("settings-clear-donation-history", value: "Clear donation history", comment: "Title of the row on the settings screen that deletes the locally saved donation history.")

        public init(
            settingTitle: String,
            doneButtonTitle: String,
            cancelButtonTitle: String,
            accountTitle: String,
            logInTitle: String,
            myLanguagesTitle: String,
            searchTitle: String,
            exploreFeedTitle: String,
            homeFeedTitle: String,
            onTitle: String,
            offTitle: String,
            yirTitle: String,
            pushNotificationsTitle: String,
            readingpreferences: String,
            articleSyncing: String,
            databasePopulation: String,
            clearCacheTitle: String,
            privacyHeader: String,
            privacyPolicyTitle: String,
            termsOfUseTitle: String,
            rateTheAppTitle: String,
            helpTitle: String,
            aboutTitle: String,
            safetyTitle: String
        ) {
            self.settingTitle = settingTitle
            self.doneButtonTitle = doneButtonTitle
            self.cancelButtonTitle = cancelButtonTitle
            self.accountTitle = accountTitle
            self.logInTitle = logInTitle
            self.myLanguagesTitle = myLanguagesTitle
            self.searchTitle = searchTitle
            self.exploreFeedTitle = exploreFeedTitle
            self.homeFeedTitle = homeFeedTitle
            self.onTitle = onTitle
            self.offTitle = offTitle
            self.yirTitle = yirTitle
            self.pushNotificationsTitle = pushNotificationsTitle
            self.readingpreferences = readingpreferences
            self.articleSyncing = articleSyncing
            self.databasePopulation = databasePopulation
            self.clearCacheTitle = clearCacheTitle
            self.privacyHeader = privacyHeader
            self.privacyPolicyTitle = privacyPolicyTitle
            self.termsOfUseTitle = termsOfUseTitle
            self.rateTheAppTitle = rateTheAppTitle
            self.helpTitle = helpTitle
            self.aboutTitle = aboutTitle
            self.safetyTitle = safetyTitle
        }
    }

    // MARK: - Properties

    @Published private(set) var sections: [SettingsSection] = []

    let URLTerms = "https://foundation.wikimedia.org/wiki/Terms_of_Use/en"

    let localizedStrings: LocalizedStrings
    private var username: String?
    private var tempUsername: String?
    private var isTempAccount: Bool
    private var mainLanguage: String
    private var readingPreferenceTheme: String
    public weak var coordinatorDelegate: SettingsCoordinatorDelegate?
    private let dataController: WMFSettingsDataController
    private var yearInReviewObserverTask: Task<Void, Never>?

    // MARK: - Lifecycle

    public init(localizedStrings: LocalizedStrings, username: String?, tempUsername: String?, isTempAccount: Bool, primaryLanguage: String, readingPreferenceTheme: String, coordinatorDelegate: SettingsCoordinatorDelegate? = nil, dataController: WMFSettingsDataController) async {
        self.localizedStrings = localizedStrings
        self.username = username
        self.tempUsername = tempUsername
        self.isTempAccount = isTempAccount
        self.mainLanguage = primaryLanguage
        self.readingPreferenceTheme = readingPreferenceTheme
        self.coordinatorDelegate = coordinatorDelegate
        self.dataController = dataController
        observeYearInReviewChanges()
        await buildSections()
    }

    /// Synchronous initializer for Objective-C compatibility
    /// Sections will be empty initially and must be populated by calling refreshSections()
    public static func __createSynchronously(
        localizedStrings: LocalizedStrings,
        username: String?,
        tempUsername: String?,
        isTempAccount: Bool,
        primaryLanguage: String,
        readingPreferenceTheme: String,
        coordinatorDelegate: SettingsCoordinatorDelegate?,
        dataController: WMFSettingsDataController
    ) -> WMFSettingsViewModel {
        let viewModel = WMFSettingsViewModel.__createWithoutBuilding(
            localizedStrings: localizedStrings,
            username: username,
            tempUsername: tempUsername,
            isTempAccount: isTempAccount,
            primaryLanguage: primaryLanguage,
            readingPreferenceTheme: readingPreferenceTheme,
            coordinatorDelegate: coordinatorDelegate,
            dataController: dataController
        )
        return viewModel
    }

    /// Private initializer without building sections
    private init(
        localizedStrings: LocalizedStrings,
        username: String?,
        tempUsername: String?,
        isTempAccount: Bool,
        primaryLanguage: String,
        readingPreferenceTheme: String,
        coordinatorDelegate: SettingsCoordinatorDelegate?,
        dataController: WMFSettingsDataController,
        buildSections: Bool
    ) {
        self.localizedStrings = localizedStrings
        self.username = username
        self.tempUsername = tempUsername
        self.isTempAccount = isTempAccount
        self.mainLanguage = primaryLanguage
        self.readingPreferenceTheme = readingPreferenceTheme
        self.coordinatorDelegate = coordinatorDelegate
        self.dataController = dataController
        observeYearInReviewChanges()
    }

    private static func __createWithoutBuilding(
        localizedStrings: LocalizedStrings,
        username: String?,
        tempUsername: String?,
        isTempAccount: Bool,
        primaryLanguage: String,
        readingPreferenceTheme: String,
        coordinatorDelegate: SettingsCoordinatorDelegate?,
        dataController: WMFSettingsDataController
    ) -> WMFSettingsViewModel {
        return WMFSettingsViewModel(
            localizedStrings: localizedStrings,
            username: username,
            tempUsername: tempUsername,
            isTempAccount: isTempAccount,
            primaryLanguage: primaryLanguage,
            readingPreferenceTheme: readingPreferenceTheme,
            coordinatorDelegate: coordinatorDelegate,
            dataController: dataController,
            buildSections: false
        )
    }

    // MARK: - Private methods

    /// The Year in Review row depends on the remote config, which can arrive after the rows are built.
    private func observeYearInReviewChanges() {
        yearInReviewObserverTask?.cancel()
        yearInReviewObserverTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: WMFNSNotification.yearInReviewEntryPointNeedsUpdate) {
                guard let self else { return }
                await self.refreshSections()
            }
        }
    }

    deinit {
        yearInReviewObserverTask?.cancel()
    }

    private func buildSections() async {
        var newSections = await [getAccountSection(), getMainSection()]
        if let recommendationsSection = await getRecommendationsSection() {
            newSections.append(recommendationsSection)
        }
        if let donationsSection = await getDonationsSection() {
            newSections.append(donationsSection)
        }
        newSections.append(await getTermsSection())
        newSections.append(getHelpSection())
        sections = newSections
    }

    public func refreshSections() async {
        await buildSections()
    }

    /// Updates the authentication state and rebuilds sections
    /// - Parameters:
    ///   - username: The permanent username, if logged in
    ///   - tempUsername: The temporary username, if using a temp account
    ///   - isTempAccount: Whether the current user has a temporary account
    public func updateAuthenticationState(username: String?, tempUsername: String?, isTempAccount: Bool) async {
        self.username = username
        self.tempUsername = tempUsername
        self.isTempAccount = isTempAccount
        await refreshSections()
    }

    /// Updates the language and reading theme synchronously
    /// by patching the affected items directly in the existing sections array.
    public func updateDynamicValues(primaryLanguage: String, readingPreferenceTheme: String) {
        self.mainLanguage = primaryLanguage
        self.readingPreferenceTheme = readingPreferenceTheme

        // Find the main section (the one that has no header and contains the myLanguages item).
        // We identify items by their title so we don't rely on fragile index arithmetic.
        for sectionIndex in sections.indices {
            for itemIndex in sections[sectionIndex].items.indices {
                let title = sections[sectionIndex].items[itemIndex].title
                let existing = sections[sectionIndex].items[itemIndex]

                if title == localizedStrings.myLanguagesTitle {
                    sections[sectionIndex].items[itemIndex] = SettingsItem(
                        image: existing.image, color: existing.color,
                        title: existing.title, subtitle: existing.subtitle,
                        accessory: .chevron(label: primaryLanguage),
                        action: existing.action)

                } else if title == localizedStrings.readingpreferences {
                    sections[sectionIndex].items[itemIndex] = SettingsItem(
                        image: existing.image, color: existing.color,
                        title: existing.title, subtitle: existing.subtitle,
                        accessory: .chevron(label: readingPreferenceTheme),
                        action: existing.action)

                } else if title == WMFEditingPreferencesCopy.title {
                    sections[sectionIndex].items[itemIndex] = SettingsItem(
                        image: existing.image, color: existing.color,
                        title: existing.title, subtitle: existing.subtitle,
                        accessory: .chevron(label: WMFSettingsDataController.shared.defaultEditMode().localizedShortTitle),
                        action: existing.action)
                }
            }
        }
    }

    private func getMainSection() async -> SettingsSection {
        let myLanguages = SettingsItem(image: WMFIcon.settingsLanguage, color: WMFColor.blue300, title: localizedStrings.myLanguagesTitle, subtitle: nil, accessory: .chevron(label: mainLanguage), action: {
            self.coordinatorDelegate?.handleSettingsAction(.myLanguages)
        })

        let search = SettingsItem(image: WMFSFSymbolIcon.for(symbol: .magnifyingGlass), color: WMFColor.green600, title: localizedStrings.searchTitle, subtitle: nil, accessory: .chevron(label: nil), action: {
            self.coordinatorDelegate?.handleSettingsAction(.search)
        })

        var feedItems: [SettingsItem] = []
        if WMFDeveloperSettingsDataController.shared.enableHomePhase2 {
            // Phase 2: the reworked community feed ships inside the Home tab, so a single Home
            // feed row covers customization for both segments.
            feedItems.append(SettingsItem(image: WMFSFSymbolIcon.for(symbol: .house), color: WMFColor.blue300, title: localizedStrings.homeFeedTitle, subtitle: nil, accessory: .chevron(label: nil), accessibilityIdentifier: AccessibilityIdentifiers.Settings.homeFeedRow, action: {
                self.coordinatorDelegate?.handleSettingsAction(.homeFeed)
            }))
        } else {
            // Phase 1: the row is titled after the For You segment, since the legacy Explore feed
            // powers the Community segment and its settings stay reachable here relabeled as Community.
            feedItems.append(SettingsItem(image: WMFSFSymbolIcon.for(symbol: .house), color: WMFColor.blue300, title: CommonStrings.forYouTabTitle, subtitle: nil, accessory: .chevron(label: nil), accessibilityIdentifier: AccessibilityIdentifiers.Settings.homeFeedRow, action: {
                self.coordinatorDelegate?.handleSettingsAction(.homeFeed)
            }))
            feedItems.append(SettingsItem(image: WMFIcon.settingsExplore, color: WMFColor.blue300, title: CommonStrings.communityFeedTitle, subtitle: nil, accessory: .chevron(label: nil), action: {
                self.coordinatorDelegate?.handleSettingsAction(.exploreFeed)
            }))
        }

        let label = await dataController.yirIsActive() == true ? localizedStrings.onTitle : localizedStrings.offTitle

        let yearInReview = SettingsItem(image: WMFSFSymbolIcon.for(symbol: .calendar), color: WMFColor.blue700, title: localizedStrings.yirTitle, subtitle: nil, accessory: .chevron(label: label), action: {
            self.coordinatorDelegate?.handleSettingsAction(.yearInReview)
        })

        let pushNotifications = SettingsItem(image: WMFSFSymbolIcon.for(symbol: .appBadge), color: WMFColor.red600, title: localizedStrings.pushNotificationsTitle, subtitle: nil, accessory: .chevron(label: nil)) {
            self.coordinatorDelegate?.handleSettingsAction(.notifications)
        }

        let readingPrefs = SettingsItem(image: WMFIcon.settingsPreferences, color: WMFColor.black, title: localizedStrings.readingpreferences, subtitle: nil, accessory: .chevron(label: readingPreferenceTheme), action: {
            self.coordinatorDelegate?.handleSettingsAction(.readingPreferences)
        })

        let articleStorage = SettingsItem(image: WMFSFSymbolIcon.for(symbol: .bookmarkFill), color: WMFColor.blue600, title: localizedStrings.articleSyncing, subtitle: nil, accessory: .chevron(label: nil), action: {
            self.coordinatorDelegate?.handleSettingsAction(.articleSyncing)
        })

        let dangerZone = SettingsItem(image: WMFSFSymbolIcon.for(symbol: .handRaisedFill), color: WMFColor.blue700, title: localizedStrings.databasePopulation, subtitle: nil, accessory: .chevron(label: Self.databasePopulationLabel), action: {
            self.coordinatorDelegate?.handleSettingsAction(.databasePopulation)
        })

        let clearCache = SettingsItem(image: WMFIcon.settingsClearCache, color: WMFColor.yellow600, title: localizedStrings.clearCacheTitle, subtitle: nil, accessory: .none, action: {
            self.coordinatorDelegate?.handleSettingsAction(.clearCachedData)
        })

        var mainItems: [SettingsItem] = [pushNotifications, readingPrefs, articleStorage]

        if WMFDeveloperSettingsDataController.shared.isVisualEditorEnabled {
            mainItems.append(editingPreferencesItem())
        }

        var section = SettingsSection(header: nil, footer: nil, items: [myLanguages, search] + feedItems + mainItems + [clearCache])

        if await dataController.shouldShowYiRSettingsItem() {
            section.items.insert(yearInReview, at: 2 + feedItems.count)
        }

        if showsDatabasePopulation {
            // Anchored to Clear cached data rather than a fixed offset, since the rows above it are conditional.
            let clearCacheIndex = section.items.firstIndex { $0.title == localizedStrings.clearCacheTitle } ?? section.items.count
            section.items.insert(dangerZone, at: clearCacheIndex)
        }
        return section
    }

    /// The row is for developers only, so the label is not translated.
    private static let databasePopulationLabel = "Dev mode"

    /// Always on in Xcode builds. TestFlight builds show the row only with developer mode on, so
    /// the Experimental app can also seed its database.
    private var showsDatabasePopulation: Bool {
#if DEBUG
        return true
#else
        return WMFDeveloperSettingsDataController.shared.developerSettingsEnableDeveloperMode
#endif
    }

    /// Only shown while the remote feature config enables the visual editor journey. The value
    /// reflects the mode the user last picked, either here or in the choose editor sheet.
    private func editingPreferencesItem() -> SettingsItem {
        SettingsItem(image: WMFSFSymbolIcon.for(symbol: .pencil), color: WMFColor.green600, title: WMFEditingPreferencesCopy.title, subtitle: nil, accessory: .chevron(label: WMFSettingsDataController.shared.defaultEditMode().localizedShortTitle), action: {
            self.coordinatorDelegate?.handleSettingsAction(.editingPreferences)
        })
    }

    /// The Discover row shows only to group B of the experiment. The control group does not see
    /// it. See `WMFDiscoverDataController.isAvailableToReader`.
    private func getRecommendationsSection() async -> SettingsSection? {
        guard WMFDiscoverDataController.shared.isAvailableToReader else {
            return nil
        }

        let isDiscoverOn = await WMFDiscoverReadingListDataController.shared.settings.isEnabled
        let stateLabel = isDiscoverOn ? localizedStrings.onTitle : localizedStrings.offTitle
        let discover = SettingsItem(image: WMFSFSymbolIcon.for(symbol: .listBulletRectanglePortrait), color: WMFColor.blue600, title: WMFDiscoverSettingsViewModel.discoverReadingListTitle, subtitle: nil, accessory: .chevron(label: stateLabel), action: {
            self.coordinatorDelegate?.handleSettingsAction(.discover)
        })
        return SettingsSection(header: localizedStrings.recommendationsHeader, footer: nil, items: [discover])
    }

    private func getDonationsSection() async -> SettingsSection? {
        var items: [SettingsItem] = []

        if WMFDonationReminderDataController.shared.isReminderSettingsEntryAvailable() {
            let reminder = WMFDonationReminderDataController.shared.loadReminder()
            let isReminderOn = reminder?.isEnabled == true
            let stateLabel = isReminderOn ? localizedStrings.onTitle : localizedStrings.offTitle

            var subtitle: String?
            if let reminder, reminder.isEnabled, case .articlesRead(let articleCount) = reminder.trigger {
                let formatter = NumberFormatter.wmfCurrencyFormatter
                formatter.currencyCode = reminder.currencyCode
                let formattedAmount = formatter.string(from: reminder.amount as NSNumber) ?? "\(reminder.amount)"
                subtitle = String.localizedStringWithFormat(localizedStrings.donationRemindersSubtitleFormat, formattedAmount, "\(articleCount)")
            }

            items.append(SettingsItem(image: WMFSFSymbolIcon.for(symbol: .heartFilled), color: WMFColor.red600, title: localizedStrings.donationRemindersTitle, subtitle: subtitle, accessory: .chevron(label: stateLabel), action: {
                self.coordinatorDelegate?.handleSettingsAction(.donationReminders)
            }))
        }

        if await dataController.hasLocalDonations() {
            items.append(SettingsItem(image: WMFSFSymbolIcon.for(symbol: .trash), color: WMFColor.yellow600, title: localizedStrings.clearDonationHistoryTitle, subtitle: nil, accessory: .none, action: {
                self.coordinatorDelegate?.handleSettingsAction(.deleteDonationHistory)
            }))
        }

        guard !items.isEmpty else {
            return nil
        }

        return SettingsSection(header: localizedStrings.donationsHeader, footer: nil, items: items)
    }

    private func getTermsSection() async -> SettingsSection {
        let privacy = SettingsItem(image: WMFIcon.settingsPrivacy, color: WMFColor.purple600, title: localizedStrings.privacyPolicyTitle, subtitle: nil, accessory: .icon( WMFIcon.externalLink), action: {
            self.coordinatorDelegate?.handleSettingsAction(.privacyPolicy)
        })
        let terms = SettingsItem(image: WMFSFSymbolIcon.for(symbol: .textJustify), color: WMFColor.gray300, title: localizedStrings.termsOfUseTitle, subtitle: nil, accessory: .icon(WMFIcon.externalLink), action: {
            self.coordinatorDelegate?.handleSettingsAction(.termsOfUse)
        })
        
        let safety = SettingsItem(image: WMFSFSymbolIcon.for(symbol: .infoCircleFill), color: WMFColor.blue300, title: localizedStrings.safetyTitle, subtitle: nil, accessory: .icon(WMFIcon.externalLink), action: {
            self.coordinatorDelegate?.handleSettingsAction(.legalAndSafety)
        })

        return SettingsSection(header: localizedStrings.privacyHeader, footer: nil, items: [privacy, terms, safety])
    }

    func getHelpSection() -> SettingsSection {
        let rateTheApp = SettingsItem(image: WMFSFSymbolIcon.for(symbol: .starFill), color: WMFColor.orange600, title: localizedStrings.rateTheAppTitle, subtitle: nil, accessory: .icon(WMFIcon.externalLink), action: {
            self.coordinatorDelegate?.handleSettingsAction(.rateTheApp)
        })

        let help = SettingsItem(image: WMFSFSymbolIcon.for(symbol: .lifePreserver), color: WMFColor.red600, title: localizedStrings.helpTitle, subtitle: nil, accessory: .chevron(label: nil), action: {
            self.coordinatorDelegate?.handleSettingsAction(.helpAndFeedback)
        })

        let about = SettingsItem(image: WMFIcon.wikipediaW, color: WMFColor.black, title: localizedStrings.aboutTitle, subtitle: nil, accessory: .chevron(label: nil), action: {
            self.coordinatorDelegate?.handleSettingsAction(.about)
        })

        return SettingsSection(header: nil, footer: nil, items: [rateTheApp, help, about])
    }

    private func getAccountSection() -> SettingsSection {
        let item: SettingsItem
        if let username {
            item = SettingsItem(
                image: WMFSFSymbolIcon.for(symbol: .personFilled),
                color: WMFColor.orange600,
                title: localizedStrings.accountTitle,
                subtitle: nil,
                accessory: .chevron(label: username),
                action: {
                    self.coordinatorDelegate?.handleSettingsAction(.account)
                }
            )

        } else if isTempAccount, let tempUsername {
            item = SettingsItem(
                image: WMFIcon.temp,
                color: WMFColor.orange600,
                title: localizedStrings.accountTitle,
                subtitle: nil,
                accessory: .chevron(label: tempUsername),
                action: {
                    self.coordinatorDelegate?.handleSettingsAction(.tempAccount)
                }
            )

        } else {
            item = SettingsItem(
                image: WMFSFSymbolIcon.for(symbol: .personFilled),
                color: WMFColor.gray300,
                title: localizedStrings.logInTitle,
                subtitle: nil,
                accessory: .chevron(label: nil),
                action: {
                    self.coordinatorDelegate?.handleSettingsAction(.logIn)
                }
            )

        }
        return SettingsSection(header: nil, footer: nil, items: [item])
    }

}
