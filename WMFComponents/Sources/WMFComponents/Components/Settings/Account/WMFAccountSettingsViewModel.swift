import SwiftUI
import WMFData

@MainActor
public final class WMFAccountSettingsViewModel: ObservableObject {

    public struct LocalizedStrings {
        public let title: String
        public let accountGroupTitle: String
        public let vanishAccountTitle: String
        public let twoFactorAuthenticationTitle: String
        public let autoSignDiscussionsTitle: String
        public let talkPagePreferencesTitle: String
        public let talkPagePreferencesFooter: String

        public init(title: String, accountGroupTitle: String, vanishAccountTitle: String, twoFactorAuthenticationTitle: String, autoSignDiscussionsTitle: String, talkPagePreferencesTitle: String, talkPagePreferencesFooter: String) {
            self.title = title
            self.accountGroupTitle = accountGroupTitle
            self.vanishAccountTitle = vanishAccountTitle
            self.twoFactorAuthenticationTitle = twoFactorAuthenticationTitle
            self.autoSignDiscussionsTitle = autoSignDiscussionsTitle
            self.talkPagePreferencesTitle = talkPagePreferencesTitle
            self.talkPagePreferencesFooter = talkPagePreferencesFooter
        }
    }

    @Published public private(set) var sections: [SettingsSection] = []
    @Published public var autoSignDiscussions: Bool = false
    @Published public var isLoading: Bool = true
    @Published public var username: String = ""

    public let localizedStrings: LocalizedStrings

    private let userDefaultsStore: WMFKeyValueStore?
    public var onVanishAccount: (@MainActor @Sendable () -> Void)?
    public var onTwoFactorAuthentication: (@MainActor @Sendable () -> Void)?
    public var onToggleAutoSign: (@MainActor @Sendable (Bool) -> Void)?

    public init(
        localizedStrings: LocalizedStrings,
        username: String,
        autoSignDiscussions: Bool,
        userDefaultsStore: WMFKeyValueStore? = WMFDataEnvironment.current.userDefaultsStore,
        onVanishAccount: (@MainActor @Sendable () -> Void)? = nil,
        onTwoFactorAuthentication: (@MainActor @Sendable () -> Void)? = nil,
        onToggleAutoSign: (@MainActor @Sendable (Bool) -> Void)? = nil
    ) {
        self.localizedStrings = localizedStrings
        self.username = username
        self.autoSignDiscussions = autoSignDiscussions
        self.userDefaultsStore = userDefaultsStore
        self.onVanishAccount = onVanishAccount
        self.onTwoFactorAuthentication = onTwoFactorAuthentication
        self.onToggleAutoSign = onToggleAutoSign

        Task { await loadAndBuild() }
    }

    public func loadAndBuild() async {
        isLoading = true
        defer { isLoading = false }

        buildSections()
    }

    private func buildSections() {
        // Account security stays behind a developer setting while it is tested.
        let accountItems = WMFDeveloperSettingsDataController.shared.showAccountSecurity
            ? [usernameItem(), twoFactorAuthenticationItem(), vanishAccountItem()]
            : [usernameItem(), vanishAccountItem()]
        sections = [
            SettingsSection(
                header: localizedStrings.accountGroupTitle,
                footer: nil,
                items: accountItems
            ),
            SettingsSection(
                header: localizedStrings.talkPagePreferencesTitle,
                footer: localizedStrings.talkPagePreferencesFooter,
                items: [autoSignDiscussionsToggleItem()]
            )
        ]
    }

    private func usernameItem() -> SettingsItem {
        SettingsItem(
            image: WMFSFSymbolIcon.for(symbol: .personFilled),
            color: WMFColor.orange600,
            title: username,
            subtitle: nil,
            accessory: .none,
            action: nil
        )
    }

    private func twoFactorAuthenticationItem() -> SettingsItem {
        SettingsItem(
            image: WMFSFSymbolIcon.for(symbol: .lock),
            color: WMFColor.blue600,
            title: localizedStrings.twoFactorAuthenticationTitle,
            subtitle: nil,
            accessory: .chevron(label: nil),
            action: { [weak self] in
                self?.onTwoFactorAuthentication?()
            }
        )
    }

    private func vanishAccountItem() -> SettingsItem {
        SettingsItem(
            image: WMFSFSymbolIcon.for(symbol: .personFilledbadgeMinus),
            color: WMFColor.red600,
            title: localizedStrings.vanishAccountTitle,
            subtitle: nil,
            accessory: .chevron(label: nil),
            action: { [weak self] in
                self?.onVanishAccount?()
            }
        )
    }

    private func autoSignDiscussionsToggleItem() -> SettingsItem {
        SettingsItem(
            image: nil,
            color: nil,
            title: localizedStrings.autoSignDiscussionsTitle,
            subtitle: nil,
            accessory: .toggle(autoSignDiscussionsBinding),
            action: nil
        )
    }

    private var autoSignDiscussionsBinding: Binding<Bool> {
        Binding(
            get: { [weak self] in self?.autoSignDiscussions ?? false },
            set: { [weak self] newValue in
                self?.autoSignDiscussions = newValue
                self?.onToggleAutoSign?(newValue)
            }
        )
    }
}
