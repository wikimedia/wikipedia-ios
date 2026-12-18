import Foundation
import SwiftUI
import WMFData

public class WMFProfileViewModel: ObservableObject {
    @Published var profileSections: [ProfileSection] = []
    @ObservedObject var appEnvironment = WMFAppEnvironment.current
    var theme: WMFTheme {
        return appEnvironment.theme
    }
    let isLoggedIn: Bool
    let isTemporaryAccount: Bool
    let localizedStrings: LocalizedStrings
    let inboxCount: Int
    /// Nil hides the Comic row.
    let comicEntryPoint: WMFComicEntryPoint?
    private var hasLoggedComicEntryPointImpression = false
    private weak var coordinatorDelegate: ProfileCoordinatorDelegate?
    public var isLoadingDonateConfigs: Bool = false {
        didSet {
            loadProfileSections()
        }
    }

    public init(isLoggedIn: Bool, isTemporaryAccount: Bool, localizedStrings: LocalizedStrings, inboxCount: Int, comicEntryPoint: WMFComicEntryPoint? = WMFComicDataController().entryPoint, coordinatorDelegate: ProfileCoordinatorDelegate?) {
        self.comicEntryPoint = comicEntryPoint
        self.isLoggedIn = isLoggedIn
        self.isTemporaryAccount = isTemporaryAccount
        self.localizedStrings = localizedStrings
        self.inboxCount = inboxCount
        self.coordinatorDelegate = coordinatorDelegate
        loadProfileSections()
    }
    
    public func isUserLoggedIn() -> Bool {
        isLoggedIn
    }

    private func loadProfileSections() {
        profileSections = ProfileState.sections(isLoggedIn: isLoggedIn, isTemporaryAccount: isTemporaryAccount, localizedStrings: localizedStrings, inboxCount: inboxCount, comicEntryPoint: comicEntryPoint, comicEntryPointDidAppear: { [weak self] in
            self?.logComicEntryPointImpressionIfNeeded()
        }, coordinatorDelegate: coordinatorDelegate, isLoadingDonateConfigs: isLoadingDonateConfigs, refreshAction: loadProfileSections)
    }

    /// The sections are built again when the donate loading state changes, which makes the row
    /// appear again. The impression is logged only the first time.
    private func logComicEntryPointImpressionIfNeeded() {
        guard let comicEntryPoint, !hasLoggedComicEntryPointImpression else {
            return
        }
        hasLoggedComicEntryPointImpression = true
        coordinatorDelegate?.handleProfileAction(.logComicEntryPointImpression(showsIndicator: comicEntryPoint.showsIndicator))
    }

    public struct LocalizedStrings {
        let pageTitle: String
        let notificationsTitle: String
        let userPageTitle: String
        let talkPageTitle: String
        let watchlistTitle: String
        let logOutTitle: String
        let donateTitle: String
        let settingsTitle: String
        let joinWikipediaTitle: String
        let joinWikipediaSubtext: String
        let donateSubtext: String
        let yearInReviewTitle: String
        let yearInReviewLoggedOutSubtext: String
        let comicTitle: String

        public init(pageTitle: String, notificationsTitle: String, userPageTitle: String, talkPageTitle: String, watchlistTitle: String, logOutTitle: String, donateTitle: String, settingsTitle: String, joinWikipediaTitle: String, joinWikipediaSubtext: String, donateSubtext: String, yearInReviewTitle: String, yearInReviewLoggedOutSubtext: String, comicTitle: String) {
            self.pageTitle = pageTitle
            self.notificationsTitle = notificationsTitle
            self.userPageTitle = userPageTitle
            self.talkPageTitle = talkPageTitle
            self.watchlistTitle = watchlistTitle
            self.logOutTitle = logOutTitle
            self.donateTitle = donateTitle
            self.settingsTitle = settingsTitle
            self.joinWikipediaTitle = joinWikipediaTitle
            self.joinWikipediaSubtext = joinWikipediaSubtext
            self.donateSubtext = donateSubtext
            self.yearInReviewTitle = yearInReviewTitle
            self.yearInReviewLoggedOutSubtext = yearInReviewLoggedOutSubtext
            self.comicTitle = comicTitle
        }
    }
}

struct ProfileListItem: Identifiable {
    var id = UUID()
    let text: String
    let image: UIImage?
    let imageColor: UIColor?
    let hasNotifications: Bool?
    var needsNotificationCount: Bool = false
    /// Puts the indicator dot directly after the title, not at the trailing edge of the row.
    var showsIndicatorNextToTitle: Bool = false
    let isDonate: Bool
    let isLoadingDonateConfigs: Bool
    let action: () -> ()?
    var accessibilityIdentifier: String? = nil
    var onAppear: (() -> Void)? = nil
}

struct ProfileSection: Identifiable {
    let id = UUID()
    let listItems: [ProfileListItem]
    let subtext: String?
}

enum ProfileState {
    static func sections(isLoggedIn: Bool, isTemporaryAccount: Bool, localizedStrings: WMFProfileViewModel.LocalizedStrings, inboxCount: Int = 0, comicEntryPoint: WMFComicEntryPoint? = nil, comicEntryPointDidAppear: @escaping () -> Void = {}, coordinatorDelegate: ProfileCoordinatorDelegate?, isLoadingDonateConfigs: Bool, refreshAction: @escaping () -> Void) -> [ProfileSection] {

        // The same in every log in state: its own section between Donate and Settings.
        var comicSections: [ProfileSection] = []
        if let comicEntryPoint {
            let comicItem = ProfileListItem(
                text: localizedStrings.comicTitle,
                image: WMFSFSymbolIcon.for(symbol: .conversationExclamationmark),
                imageColor: WMFColor.blue600,
                hasNotifications: comicEntryPoint.showsIndicator,
                showsIndicatorNextToTitle: true,
                isDonate: false,
                isLoadingDonateConfigs: false,
                action: {
                    coordinatorDelegate?.handleProfileAction(.logComicEntryPointTap(showsIndicator: comicEntryPoint.showsIndicator))
                    coordinatorDelegate?.handleProfileAction(.showComic)
                },
                accessibilityIdentifier: AccessibilityIdentifiers.Profile.comicRow,
                onAppear: comicEntryPointDidAppear
            )
            comicSections = [ProfileSection(listItems: [comicItem], subtext: nil)]
        }

        if isLoggedIn {
            let notificationsItem = ProfileListItem(
                text: localizedStrings.notificationsTitle,
                image: WMFSFSymbolIcon.for(symbol: .bellFill),
                imageColor: UIColor(Color.blue),
                hasNotifications: inboxCount > 0,
                needsNotificationCount: true,
                isDonate: false,
                isLoadingDonateConfigs: false,
                action: {
                    coordinatorDelegate?.handleProfileAction(.showNotifications)
                }
            )
            let userPageItem = ProfileListItem(
                text: localizedStrings.userPageTitle,
                image: WMFSFSymbolIcon.for(symbol: .personFilled),
                imageColor: UIColor(Color.purple),
                hasNotifications: nil,
                isDonate: false,
                isLoadingDonateConfigs: false,
                action: {
                    coordinatorDelegate?.handleProfileAction(.showUserPage)
                }
            )
            let talkPageItem = ProfileListItem(
                text: localizedStrings.talkPageTitle,
                image: WMFSFSymbolIcon.for(symbol: .chatBubbleFilled),
                imageColor: UIColor(Color.green),
                hasNotifications: nil,
                isDonate: false,
                isLoadingDonateConfigs: false,
                action: {
                    coordinatorDelegate?.handleProfileAction(.showUserTalkPage)
                }
            )
            let watchlistItem = ProfileListItem(
                text: localizedStrings.watchlistTitle,
                image: WMFSFSymbolIcon.for(symbol: .textBadgeStar),
                imageColor: UIColor(Color.orange),
                hasNotifications: nil,
                isDonate: false,
                isLoadingDonateConfigs: false,
                action: {
                    coordinatorDelegate?.handleProfileAction(.showWatchlist)
                }
            )
            let logoutItem = ProfileListItem(
                text: localizedStrings.logOutTitle,
                image: WMFSFSymbolIcon.for(symbol: .leave),
                imageColor: UIColor(Color.gray),
                hasNotifications: nil,
                isDonate: false,
                isLoadingDonateConfigs: false,
                action: {
                    coordinatorDelegate?.handleProfileAction(.logout)
                }
            )
            let donateItem = ProfileListItem(
                text: localizedStrings.donateTitle,
                image: WMFSFSymbolIcon.for(symbol: .heartFilled),
                imageColor: UIColor(Color.red),
                hasNotifications: nil,
                isDonate: true,
                isLoadingDonateConfigs: isLoadingDonateConfigs,
                action: {
                    coordinatorDelegate?.handleProfileAction(.showDonate)
                    coordinatorDelegate?.handleProfileAction(.logDonateTap)
                }
            )
            let section3Items = [donateItem]
            
            let settingsItem = ProfileListItem(
                text: localizedStrings.settingsTitle,
                image: WMFSFSymbolIcon.for(symbol: .gear),
                imageColor: UIColor(Color.gray),
                hasNotifications: nil,
                isDonate: false,
                isLoadingDonateConfigs: false,
                action: {
                    coordinatorDelegate?.handleProfileAction(.showSettings)
                },
                accessibilityIdentifier: AccessibilityIdentifiers.Profile.settingsRow
            )
            
            var settingsItems: [ProfileListItem] = [settingsItem]


            if WMFDeveloperSettingsDataController.shared.developerSettingsEnableDeveloperMode {
                let devSettingsItem = ProfileListItem(
                    text: "Developer settings",
                    image: WMFSFSymbolIcon.for(symbol: .testTubeFill),
                    imageColor: UIColor(Color.gray),
                    hasNotifications: nil,
                    isDonate: false,
                    isLoadingDonateConfigs: false,
                    action: {
                        coordinatorDelegate?.handleProfileAction(.showDevSettings)
                    }
                )
                settingsItems.append(devSettingsItem)
            }

            if WMFDeveloperSettingsDataController.shared.forceYiREntryPoint2026 {
                let yearInReviewItem = ProfileListItem(
                    text: "YIR 2026 Test",
                    image: WMFSFSymbolIcon.for(symbol: .calendar),
                    imageColor: UIColor(Color.gray),
                    hasNotifications: nil,
                    isDonate: false,
                    isLoadingDonateConfigs: false,
                    action: {
                        coordinatorDelegate?.handleProfileAction(.showYearInReview)
                    }
                )
                settingsItems.append(yearInReviewItem)
            }

            return [
                ProfileSection(
                    listItems: [
                        notificationsItem
                    ],
                    subtext: nil
                ),
                ProfileSection(
                    listItems: [
                        userPageItem,
                        talkPageItem,
                        watchlistItem,
                        logoutItem
                    ],
                    subtext: nil
                ),
                ProfileSection(
                    listItems: section3Items,
                    subtext: nil
                )
            ] + comicSections + [
                ProfileSection(
                    listItems: settingsItems,
                    subtext: nil
                )
            ]
        } else if isTemporaryAccount {
            let notificationsItem = ProfileListItem(
                text: localizedStrings.notificationsTitle,
                image: WMFSFSymbolIcon.for(symbol: .bellFill),
                imageColor: UIColor(Color.blue),
                hasNotifications: inboxCount > 0,
                needsNotificationCount: true,
                isDonate: false,
                isLoadingDonateConfigs: false,
                action: {
                    coordinatorDelegate?.handleProfileAction(.showNotifications)
                }
            )
            let userPageItem = ProfileListItem(
                text: localizedStrings.userPageTitle,
                image: WMFIcon.temp,
                imageColor: UIColor(Color.orange),
                hasNotifications: nil,
                isDonate: false,
                isLoadingDonateConfigs: false,
                action: {
                    coordinatorDelegate?.handleProfileAction(.showUserPageTempAccount)
                },
                accessibilityIdentifier: AccessibilityIdentifiers.Profile.temporaryAccountUserPageRow
            )
            let talkPageItem = ProfileListItem(
                text: localizedStrings.talkPageTitle,
                image: WMFSFSymbolIcon.for(symbol: .chatBubbleFilled),
                imageColor: UIColor(Color.green),
                hasNotifications: nil,
                isDonate: false,
                isLoadingDonateConfigs: false,
                action: {
                    coordinatorDelegate?.handleProfileAction(.showUserTalkPageTempAccount)
                }
            )
            let joinWikipediaItem = ProfileListItem(
                text: localizedStrings.joinWikipediaTitle,
                image: WMFSFSymbolIcon.for(symbol: .leave),
                imageColor: UIColor(Color.gray),
                hasNotifications: nil,
                isDonate: false,
                isLoadingDonateConfigs: false,
                action: {
                   coordinatorDelegate?.handleProfileAction(.login)

                },
                accessibilityIdentifier: AccessibilityIdentifiers.Profile.joinWikipediaRow
            )
            let donateItem = ProfileListItem(
                text: localizedStrings.donateTitle,
                image: WMFSFSymbolIcon.for(symbol: .heartFilled),
                imageColor: UIColor(Color.red),
                hasNotifications: nil,
                isDonate: true,
                isLoadingDonateConfigs: isLoadingDonateConfigs,
                action: {
                    coordinatorDelegate?.handleProfileAction(.showDonate)
                    coordinatorDelegate?.handleProfileAction(.logDonateTap)
                }
            )
            let settingsItem = ProfileListItem(
                text: localizedStrings.settingsTitle,
                image: WMFSFSymbolIcon.for(symbol: .gear),
                imageColor: UIColor(Color.gray),
                hasNotifications: nil,
                isDonate: false,
                isLoadingDonateConfigs: false,
                action: {
                   coordinatorDelegate?.handleProfileAction(.showSettings)
                },
                accessibilityIdentifier: AccessibilityIdentifiers.Profile.settingsRow
            )
            
            var settingsItems: [ProfileListItem] = [settingsItem]

            if WMFDeveloperSettingsDataController.shared.developerSettingsEnableDeveloperMode {
                let devSettingsItem = ProfileListItem(
                    text: "Developer settings",
                    image: WMFSFSymbolIcon.for(symbol: .testTubeFill),
                    imageColor: UIColor(Color.gray),
                    hasNotifications: nil,
                    isDonate: false,
                    isLoadingDonateConfigs: false,
                    action: {
                        coordinatorDelegate?.handleProfileAction(.showDevSettings)
                    }
                )
                settingsItems.append(devSettingsItem)
            }

            if WMFDeveloperSettingsDataController.shared.forceYiREntryPoint2026 {
                let yearInReviewItem = ProfileListItem(
                    text: "YIR 2026 Test",
                    image: WMFSFSymbolIcon.for(symbol: .calendar),
                    imageColor: UIColor(Color.gray),
                    hasNotifications: nil,
                    isDonate: false,
                    isLoadingDonateConfigs: false,
                    action: {
                        coordinatorDelegate?.handleProfileAction(.showYearInReview)
                    }
                )
                settingsItems.append(yearInReviewItem)
            }


            let joinSection = ProfileSection(
                listItems: [
                    userPageItem,
                    talkPageItem,
                    joinWikipediaItem
                ],
                subtext: localizedStrings.joinWikipediaSubtext
            )
            let donateSection = ProfileSection(
                listItems: [
                    donateItem
                ],
                subtext: localizedStrings.donateSubtext
            )
            let notificationsSection = ProfileSection(listItems: [notificationsItem], subtext: nil)
            let settingsSection = ProfileSection(listItems: settingsItems, subtext: nil)

            let sections = [notificationsSection, joinSection, donateSection] + comicSections + [settingsSection]
            return sections
        } else {
            let joinWikipediaItem = ProfileListItem(
                text: localizedStrings.joinWikipediaTitle,
                image: WMFSFSymbolIcon.for(symbol: .leave),
                imageColor: UIColor(Color.gray),
                hasNotifications: nil,
                isDonate: false,
                isLoadingDonateConfigs: false,
                action: {
                    coordinatorDelegate?.handleProfileAction(.login)

                },
                accessibilityIdentifier: AccessibilityIdentifiers.Profile.joinWikipediaRow
            )
            let donateItem = ProfileListItem(
                text: localizedStrings.donateTitle,
                image: WMFSFSymbolIcon.for(symbol: .heartFilled),
                imageColor: UIColor(Color.red),
                hasNotifications: nil,
                isDonate: true,
                isLoadingDonateConfigs: isLoadingDonateConfigs,
                action: {
                    coordinatorDelegate?.handleProfileAction(.showDonate)
                    coordinatorDelegate?.handleProfileAction(.logDonateTap)
                }
            )
            
            let settingsItem = ProfileListItem(
                text: localizedStrings.settingsTitle,
                image: WMFSFSymbolIcon.for(symbol: .gear),
                imageColor: UIColor(Color.gray),
                hasNotifications: nil,
                isDonate: false,
                isLoadingDonateConfigs: false,
                action: {
                    coordinatorDelegate?.handleProfileAction(.showSettings)
                },
                accessibilityIdentifier: AccessibilityIdentifiers.Profile.settingsRow
            )
            
            var settingsItems: [ProfileListItem] = [settingsItem]


            if WMFDeveloperSettingsDataController.shared.developerSettingsEnableDeveloperMode {
                let devSettingsItem = ProfileListItem(
                    text: "Developer settings",
                    image: WMFSFSymbolIcon.for(symbol: .testTubeFill),
                    imageColor: UIColor(Color.gray),
                    hasNotifications: nil,
                    isDonate: false,
                    isLoadingDonateConfigs: false,
                    action: {
                        coordinatorDelegate?.handleProfileAction(.showDevSettings)
                    }
                )
                settingsItems.append(devSettingsItem)
            }

            if WMFDeveloperSettingsDataController.shared.forceYiREntryPoint2026 {
                let yearInReviewItem = ProfileListItem(
                    text: "YIR 2026 Test",
                    image: WMFSFSymbolIcon.for(symbol: .calendar),
                    imageColor: UIColor(Color.gray),
                    hasNotifications: nil,
                    isDonate: false,
                    isLoadingDonateConfigs: false,
                    action: {
                        coordinatorDelegate?.handleProfileAction(.showYearInReview)
                    }
                )
                settingsItems.append(yearInReviewItem)
            }

            let joinSection = ProfileSection(
                listItems: [
                    joinWikipediaItem
                ],
                subtext: localizedStrings.joinWikipediaSubtext
            )
            let donateSection = ProfileSection(
                listItems: [
                    donateItem
                ],
                subtext: localizedStrings.donateSubtext
            )

            let settingsSection = ProfileSection(
                listItems: settingsItems,
                subtext: nil
            )

            let sections = [joinSection, donateSection] + comicSections + [settingsSection]
            
            return sections
        }
    }
}
