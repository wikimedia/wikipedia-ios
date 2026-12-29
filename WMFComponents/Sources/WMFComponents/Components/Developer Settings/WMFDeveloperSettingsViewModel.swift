import Foundation
import UIKit
import Combine
import WMFData

@objc public class WMFDeveloperSettingsLocalizedStrings: NSObject {
    let developerSettings: String
    let doNotPostImageRecommendations: String
    let sendAnalyticsToWMFLabs: String
    let bypassDonation: String
    let forceEmailAuth: String

    @objc public init(developerSettings: String, doNotPostImageRecommendations: String, sendAnalyticsToWMFLabs: String, bypassDonation: String, forceEmailAuth: String, done: String) {
        self.developerSettings = developerSettings
        self.doNotPostImageRecommendations = doNotPostImageRecommendations
        self.sendAnalyticsToWMFLabs = sendAnalyticsToWMFLabs
        self.bypassDonation = bypassDonation
        self.forceEmailAuth = forceEmailAuth
    }
}

/// Read-only lines and actions the app provides for the Widgets section. WMFComponents cannot
/// see the widget cache (it lives in the WMF framework), so the app fills this in.
public struct WMFDeveloperSettingsWidgetDiagnostics {
    public let cacheSummaryLines: [String]
    public let lastFetchLines: [String]
    public let clearWidgetCacheAndReloadWidgets: () -> Void

    public init(cacheSummaryLines: [String], lastFetchLines: [String], clearWidgetCacheAndReloadWidgets: @escaping () -> Void) {
        self.cacheSummaryLines = cacheSummaryLines
        self.lastFetchLines = lastFetchLines
        self.clearWidgetCacheAndReloadWidgets = clearWidgetCacheAndReloadWidgets
    }
}

/// App-provided hooks for the Local Notifications section. The app builds the notification content (localized strings, app language), so it runs the refresh.
public struct WMFDeveloperSettingsLocalNotificationActions {
    public let runDailyTopReadRefreshNow: @MainActor () async -> Void

    public init(runDailyTopReadRefreshNow: @escaping @MainActor () async -> Void) {
        self.runDailyTopReadRefreshNow = runDailyTopReadRefreshNow
    }
}

/// A file ready to hand to the share sheet.
struct WMFDeveloperSettingsExportFile: Identifiable {
    let url: URL
    var id: URL { url }
}

@MainActor
@objc public class WMFDeveloperSettingsViewModel: NSObject, ObservableObject {

    let localizedStrings: WMFDeveloperSettingsLocalizedStrings
    let formViewModel: WMFFormViewModel

    /// Set by the app after init. Nil hides the Widgets section.
    @Published public var widgetDiagnostics: WMFDeveloperSettingsWidgetDiagnostics?

    /// Set by the app. Builds the 2026 Year in Review report again from the current data, and
    /// returns false when the report could not be built.
    public var regenerateYiR2026Report: (@MainActor () async throws -> Bool)?
    @Published public private(set) var isRegeneratingYiR2026Report = false
    @Published public var yiR2026ReportAlertMessage: String?

    /// Set by the app after init. Nil hides the "Run notification refresh now" button.
    @Published public var localNotificationActions: WMFDeveloperSettingsLocalNotificationActions?
    @Published var localNotificationLogSummaryLines: [String] = []

    @Published public var enableDailyTopReadNotifications: Bool = WMFDeveloperSettingsDataController.shared.enableDailyTopReadNotifications {
        didSet {
            WMFDeveloperSettingsDataController.shared.enableDailyTopReadNotifications = enableDailyTopReadNotifications
            guard !enableDailyTopReadNotifications else { return }
            Task {
                await WMFDailyTopReadNotificationDataController.shared.userDidDisable()
                await loadLocalNotificationLogSummary()
            }
        }
    }
    @Published var localNotificationLogExportFile: WMFDeveloperSettingsExportFile?

    private var subscribers: Set<AnyCancellable> = []

    @Published public var enableDeveloperMode: Bool = WMFDeveloperSettingsDataController.shared.developerSettingsEnableDeveloperMode {
        didSet {
            WMFDeveloperSettingsDataController.shared.developerSettingsEnableDeveloperMode = enableDeveloperMode
        }
    }

    /// Set by the app. False hides the Analytics Inspector toggle in builds that do not have the inspector.
    @Published public var showsAnalyticsInspectorToggle = false

    @Published public var showAnalyticsInspector: Bool = WMFDeveloperSettingsDataController.shared.showAnalyticsInspector {
        didSet {
            WMFDeveloperSettingsDataController.shared.showAnalyticsInspector = showAnalyticsInspector
        }
    }

    @Published public var forceYiREntryPoint2026: Bool = WMFDeveloperSettingsDataController.shared.forceYiREntryPoint2026 {
        didSet {
            WMFDeveloperSettingsDataController.shared.forceYiREntryPoint2026 = forceYiREntryPoint2026
        }
    }

    @Published public var forceYiR2026Announcement: Bool = WMFDeveloperSettingsDataController.shared.forceYiR2026Announcement {
        didSet {
            WMFDeveloperSettingsDataController.shared.forceYiR2026Announcement = forceYiR2026Announcement
        }
    }

    @Published public var forceYiRDataState: WMFYearInReviewDataController.YiRDataState? = WMFDeveloperSettingsDataController.shared.forceYiRDataState {
        didSet {
            WMFDeveloperSettingsDataController.shared.forceYiRDataState = forceYiRDataState
        }
    }

    @Published public var forceYiRSlidesExperience: WMFYearInReviewDataController.YiRForcedSlidesExperience? = WMFDeveloperSettingsDataController.shared.forceYiRSlidesExperience {
        didSet {
            WMFDeveloperSettingsDataController.shared.forceYiRSlidesExperience = forceYiRSlidesExperience
        }
    }

    @Published public var forceFundraisingCampaignBanner: Bool = WMFDeveloperSettingsDataController.shared.forceFundraisingCampaignBanner {
        didSet {
            WMFDeveloperSettingsDataController.shared.forceFundraisingCampaignBanner = forceFundraisingCampaignBanner
        }
    }

    @Published public var useTestWikiDonateConfigs: Bool = WMFDeveloperSettingsDataController.shared.useTestWikiDonateConfigs {
        didSet {
            WMFDeveloperSettingsDataController.shared.useTestWikiDonateConfigs = useTestWikiDonateConfigs
        }
    }

    @Published public var useHardcodedPaymentMethods: Bool = WMFDeveloperSettingsDataController.shared.useHardcodedPaymentMethods {
        didSet {
            WMFDeveloperSettingsDataController.shared.useHardcodedPaymentMethods = useHardcodedPaymentMethods
        }
    }

    @Published public var forceDonationReminderExperimentAssignment: WMFDonationReminderDataController.ExperimentAssignment? = WMFDeveloperSettingsDataController.shared.forceDonationReminderExperimentAssignment {
        didSet {
            WMFDeveloperSettingsDataController.shared.forceDonationReminderExperimentAssignment = forceDonationReminderExperimentAssignment
        }
    }

    @Published public var bypassDonation: Bool = WMFDeveloperSettingsDataController.shared.bypassDonation {
        didSet {
            WMFDeveloperSettingsDataController.shared.bypassDonation = bypassDonation
        }
    }

    @Published public var bypassDonationReminderDailyLimit: Bool = WMFDeveloperSettingsDataController.shared.bypassDonationReminderDailyLimit {
        didSet {
            WMFDeveloperSettingsDataController.shared.bypassDonationReminderDailyLimit = bypassDonationReminderDailyLimit
        }
    }

    @Published public var overrideFundraisingCurrentDate: Bool = WMFDeveloperSettingsDataController.shared.fundraisingOverriddenCurrentDate != nil {
        didSet {
            WMFDeveloperSettingsDataController.shared.fundraisingOverriddenCurrentDate = overrideFundraisingCurrentDate ? fundraisingCurrentDate : nil
        }
    }

    @Published public var fundraisingCurrentDate: Date = WMFDeveloperSettingsDataController.shared.fundraisingOverriddenCurrentDate ?? WMFDonationReminderDataController.reminderEndDate {
        didSet {
            guard overrideFundraisingCurrentDate else { return }
            WMFDeveloperSettingsDataController.shared.fundraisingOverriddenCurrentDate = fundraisingCurrentDate
        }
    }

    @Published public var enableSemanticSearch: Bool = WMFDeveloperSettingsDataController.shared.enableSemanticSearch {
        didSet {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearch = enableSemanticSearch
        }
    }

    @Published public var forceSemanticSearchExperimentAssignment: WMFSemanticSearchDataController.ExperimentAssignment? = WMFDeveloperSettingsDataController.shared.forceSemanticSearchExperimentAssignment {
        didSet {
            WMFDeveloperSettingsDataController.shared.forceSemanticSearchExperimentAssignment = forceSemanticSearchExperimentAssignment
        }
    }

    @Published public var enableSemanticSearchInterleaved: Bool = WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved {
        didSet {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = enableSemanticSearchInterleaved
        }
    }

    @Published public var showSemanticSearchInterleavedSourceBadge: Bool = WMFDeveloperSettingsDataController.shared.showSemanticSearchInterleavedSourceBadge {
        didSet {
            WMFDeveloperSettingsDataController.shared.showSemanticSearchInterleavedSourceBadge = showSemanticSearchInterleavedSourceBadge
        }
    }

    @Published public var forceSemanticSearchInterleavedExperimentAssignment: WMFSemanticSearchInterleavedDataController.ExperimentAssignment? = WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment {
        didSet {
            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = forceSemanticSearchInterleavedExperimentAssignment
        }
    }

    @Published public var addSemanticSearchInterleavedTargetLanguageCode: String? = WMFDeveloperSettingsDataController.shared.addSemanticSearchInterleavedTargetLanguageCode {
        didSet {
            WMFDeveloperSettingsDataController.shared.addSemanticSearchInterleavedTargetLanguageCode = addSemanticSearchInterleavedTargetLanguageCode
        }
    }

    @Published public var forceSemanticSearchInterleavedRetrievalScenario: WMFSemanticSearchInterleavedDataController.ForcedRetrievalScenario? = WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedRetrievalScenario {
        didSet {
            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedRetrievalScenario = forceSemanticSearchInterleavedRetrievalScenario
        }
    }

    @Published public var enableDiscover: Bool = WMFDeveloperSettingsDataController.shared.enableDiscover {
        didSet {
            WMFDeveloperSettingsDataController.shared.enableDiscover = enableDiscover
        }
    }

    @Published public var forceYiREndCardsExperimentAssignment: WMFYearInReviewEndCardsDataController.Assignment? = WMFDeveloperSettingsDataController.shared.forceYiREndCardsExperimentAssignment {
        didSet {
            // Each change waits for the one before it, so the last choice is the one that stays.
            let assignment = forceYiREndCardsExperimentAssignment
            let previousTask = forceYiREndCardsExperimentAssignmentTask
            forceYiREndCardsExperimentAssignmentTask = Task {
                await previousTask?.value
                do {
                    try await WMFYearInReviewEndCardsDataController.shared.setDeveloperSettingsForcedAssignment(assignment)
                } catch {
                    debugPrint("Resetting the Year in Review end cards experiment failed: \(error)")
                }
            }
        }
    }
    private var forceYiREndCardsExperimentAssignmentTask: Task<Void, Never>?

    @Published public var forceDiscoverExperimentAssignment: WMFDiscoverDataController.ExperimentAssignment? = WMFDeveloperSettingsDataController.shared.forceDiscoverExperimentAssignment {
        didSet {
            WMFDeveloperSettingsDataController.shared.forceDiscoverExperimentAssignment = forceDiscoverExperimentAssignment
        }
    }

    @Published public var enableCommunityFeed: Bool = WMFDeveloperSettingsDataController.shared.enableHomePhase2 {
        didSet {
            WMFDeveloperSettingsDataController.shared.enableHomePhase2 = enableCommunityFeed
        }
    }

    @Published public var enableNewForYouModules: Bool = WMFDeveloperSettingsDataController.shared.enableNewForYouModules {
        didSet {
            WMFDeveloperSettingsDataController.shared.enableNewForYouModules = enableNewForYouModules
        }
    }

    @Published public var enableComic: Bool = WMFDeveloperSettingsDataController.shared.enableComic {
        didSet {
            WMFDeveloperSettingsDataController.shared.enableComic = enableComic
        }
    }

    @Published public var forceComicEntryPointIndicator: Bool = WMFDeveloperSettingsDataController.shared.forceComicEntryPointIndicator {
        didSet {
            WMFDeveloperSettingsDataController.shared.forceComicEntryPointIndicator = forceComicEntryPointIndicator
        }
    }

    var fundraisingOverrideDateRange: ClosedRange<Date> {
        let lowerBound = WMFDonationReminderDataController.reminderEndDate.addingTimeInterval(-86_400)
        let upperBound = WMFDonationReminderDataController.wrapUpEndDate.addingTimeInterval(86_400)
        return lowerBound...upperBound
    }
    
    @objc public var presentImageViewerDemo: (@MainActor () -> Void)?


    @objc public init(localizedStrings: WMFDeveloperSettingsLocalizedStrings) {
        self.localizedStrings = localizedStrings

        let doNotPostImageRecommendationsEditItem = WMFFormItemSelectViewModel(title: localizedStrings.doNotPostImageRecommendations, isSelected: WMFDeveloperSettingsDataController.shared.doNotPostImageRecommendationsEdit)
        let sendAnalyticsToWMFLabsItem = WMFFormItemSelectViewModel(title: localizedStrings.sendAnalyticsToWMFLabs, isSelected: WMFDeveloperSettingsDataController.shared.sendAnalyticsToWMFLabs)
        let forceEmailAuth = WMFFormItemSelectViewModel(title: localizedStrings.forceEmailAuth, isSelected: WMFDeveloperSettingsDataController.shared.forceEmailAuth)
        let forceMaxArticleTabsTo5 = WMFFormItemSelectViewModel(title: "Force Max Article Tabs to 5", isSelected: WMFDeveloperSettingsDataController.shared.forceMaxArticleTabsTo5)
        let forceHcaptchaChallenge = WMFFormItemSelectViewModel(title: "Force hCaptcha Challenge", isSelected: WMFDeveloperSettingsDataController.shared.forceHCaptchaChallenge)
        let allowGestureZoomArticleWebview = WMFFormItemSelectViewModel(title: "Allow pinch to zoom when reading articles", isSelected: WMFDeveloperSettingsDataController.shared.allowGestureZoomArticleWebview)
        let alsoZoomLeadImageWithArticleWebview = WMFFormItemSelectViewModel(title: "Zoom lead image along with article when pinching", isSelected: WMFDeveloperSettingsDataController.shared.alsoZoomLeadImageWithArticleWebview)


        formViewModel = WMFFormViewModel(sections: [
            WMFFormSectionSelectViewModel(items: [
                doNotPostImageRecommendationsEditItem,
                sendAnalyticsToWMFLabsItem,
                forceEmailAuth,
                forceMaxArticleTabsTo5,
                forceHcaptchaChallenge,
                allowGestureZoomArticleWebview,
                alsoZoomLeadImageWithArticleWebview
            ], selectType: .multi)
        ])

        doNotPostImageRecommendationsEditItem.$isSelected
            .sink { isSelected in WMFDeveloperSettingsDataController.shared.doNotPostImageRecommendationsEdit = isSelected }
            .store(in: &subscribers)

        sendAnalyticsToWMFLabsItem.$isSelected
            .sink { isSelected in WMFDeveloperSettingsDataController.shared.sendAnalyticsToWMFLabs = isSelected }
            .store(in: &subscribers)

        forceEmailAuth.$isSelected
            .sink { isSelected in WMFDeveloperSettingsDataController.shared.forceEmailAuth = isSelected }
            .store(in: &subscribers)

        forceMaxArticleTabsTo5.$isSelected
            .sink { isSelected in WMFDeveloperSettingsDataController.shared.forceMaxArticleTabsTo5 = isSelected }
            .store(in: &subscribers)

        forceHcaptchaChallenge.$isSelected
            .sink { isSelected in WMFDeveloperSettingsDataController.shared.forceHCaptchaChallenge = isSelected }
            .store(in: &subscribers)

        allowGestureZoomArticleWebview.$isSelected
            .sink { isSelected in WMFDeveloperSettingsDataController.shared.allowGestureZoomArticleWebview = isSelected }
            .store(in: &subscribers)

        alsoZoomLeadImageWithArticleWebview.$isSelected
            .sink { isSelected in WMFDeveloperSettingsDataController.shared.alsoZoomLeadImageWithArticleWebview = isSelected }
            .store(in: &subscribers)
    }

    @Published public var eventLoggingDiagnosticsText: String = ""

    public func refreshEventLoggingDiagnostics() {
        let diagnostics = WMFEventLoggingDiagnosticsDataController.shared.snapshot()

        var lines: [String] = [
            "Flushes: \(diagnostics.flushCount)",
            "POST requests: \(diagnostics.postCount)",
            "Events sent: \(diagnostics.eventsSentCount)",
            "Events in last flush: \(diagnostics.eventsInLastFlush)"
        ]
        if let lastFlushDate = diagnostics.lastFlushDate {
            lines.append("Last flush: \(lastFlushDate.formatted(date: .omitted, time: .standard))")
        }
        if !diagnostics.dropCounts.isEmpty {
            let drops = diagnostics.dropCounts.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
            lines.append("Drops — " + drops.joined(separator: ", "))
        }
        eventLoggingDiagnosticsText = lines.joined(separator: "\n")
    }

    public func resetEventLoggingDiagnostics() {
        WMFEventLoggingDiagnosticsDataController.shared.reset()
        refreshEventLoggingDiagnostics()
    }

    public var appInstallID: String? {
        try? WMFDataEnvironment.current.crossProcessUserDefaultsStore?.load(key: WMFUserDefaultsKey.appInstallID.rawValue)
    }

    @MainActor
    public func copyAppInstallID() {
        guard let appInstallID else { return }
        UIPasteboard.general.string = appInstallID
        WMFToastPresenter.shared.show(WMFToastConfig(title: .init("App install ID copied")))
    }

    public func clearFundraisingCampaignPersistence() {
        WMFDeveloperSettingsDataController.shared.clearFundraisingCampaignPersistence()
        Task { @MainActor in
            WMFToastPresenter.shared.show(WMFToastConfig(title: .init("Fundraising state cleared. The campaign banner can show again.")))
        }
    }

    public func clearSemanticSearchInterleavedExperimentAssignment() {
        let title: String
        do {
            try WMFSemanticSearchInterleavedDataController.shared.clearExperimentAssignment()
            title = "Semantic search interleaved arm cleared. The next search on a target language wiki re-rolls the assignment."
        } catch {
            title = "Could not clear the semantic search interleaved arm: \(error)"
        }
        Task { @MainActor in
            WMFToastPresenter.shared.show(WMFToastConfig(title: .init(title)))
        }
    }

    public func clearSemanticSearchExperimentAssignment() {
        let title: String
        do {
            try WMFSemanticSearchDataController.shared.clearExperimentAssignment()
            title = "Semantic search bucket cleared. Opening search re-rolls the assignment for readers with a target app language."
        } catch {
            title = "Could not clear the semantic search bucket: \(error)"
        }
        Task { @MainActor in
            WMFToastPresenter.shared.show(WMFToastConfig(title: .init(title)))
        }
    }

    @discardableResult
    public func tappedRegenerateYiR2026Report() -> Task<Void, Never>? {
        guard let regenerateYiR2026Report, !isRegeneratingYiR2026Report else { return nil }
        isRegeneratingYiR2026Report = true
        return Task { [weak self] in
            let message: String
            do {
                message = try await regenerateYiR2026Report()
                    ? "The Year in Review 2026 report was built again. Open Year in Review to see it."
                    : "The report was not built. Check the Year in Review setting in Settings, the 2026 config and the country of the device."
            } catch {
                message = "The report was not built: \(error.localizedDescription)"
            }
            self?.isRegeneratingYiR2026Report = false
            self?.yiR2026ReportAlertMessage = message
        }
    }

    public func clearWidgetCacheAndReloadWidgets() {
        widgetDiagnostics?.clearWidgetCacheAndReloadWidgets()
        WMFToastPresenter.shared.show(WMFToastConfig(title: .init("Widget cache cleared and timelines reloaded. Reopen this screen to see the new fetch.")))
    }

    public func resetSemanticSearchEntryPoint() {
        let title: String
        do {
            try WMFSemanticSearchDataController.shared.resetEntryPointState()
            title = "Semantic search entry point reset. It shows again with Try it now on the next search."
        } catch {
            title = "Could not reset the semantic search entry point: \(error)"
        }
        Task { @MainActor in
            WMFToastPresenter.shared.show(WMFToastConfig(title: .init(title)))
        }
    }

    // MARK: - Discover

    public func clearDiscoverExperimentAssignment() {
        let title: String
        do {
            try WMFDiscoverDataController.shared.clearExperimentAssignment()
            title = "Discover bucket cleared. The next visit to Saved re-rolls the assignment."
        } catch {
            title = "Could not clear the Discover bucket: \(error)"
        }
        Task { @MainActor in
            WMFToastPresenter.shared.show(WMFToastConfig(title: .init(title)))
        }
    }

    public func resetDiscoverAnnouncement() {
        let title: String
        do {
            try WMFDiscoverDataController.shared.resetAnnouncement()
            title = "Discover announcement reset. The card and the Saved badge show again."
        } catch {
            title = "Could not reset the Discover announcement: \(error)"
        }
        Task { @MainActor in
            WMFToastPresenter.shared.show(WMFToastConfig(title: .init(title)))
        }
    }

    /// Shows the swipe-up hint on the first Year in Review slide again the next time the slides open.
    public func resetYiRSwipeOnboarding() {
        let title: String
        do {
            try WMFYearInReviewDataController().resetSwipeOnboarding()
            title = "Year in Review swipe hint reset. It shows again the next time the slides open."
        } catch {
            title = "Could not reset the Year in Review swipe hint: \(error)"
        }
        Task { @MainActor in
            WMFToastPresenter.shared.show(WMFToastConfig(title: .init(title)))
        }
    }

    /// Forgets that the 2026 announcement, intro slide, swipe hint, survey and badges were seen, so
    /// the device shows what a reader sees the first time.
    public func resetYiRSeenState() {
        let title = resetYiRSeenState(dataController: { try WMFYearInReviewDataController() })
        Task { @MainActor in
            WMFToastPresenter.shared.show(WMFToastConfig(title: .init(title)))
        }
    }

    /// Returns the toast title.
    func resetYiRSeenState(dataController: () throws -> WMFYearInReviewDataController) -> String {
        do {
            try dataController().resetSeenState2026()
            NotificationCenter.default.post(name: WMFNSNotification.yearInReviewActivityTabBadgeNeedsUpdate, object: nil)
            NotificationCenter.default.post(name: WMFNSNotification.yearInReviewEntryPointNeedsUpdate, object: nil)
            return "Year in Review 2026 reset. The announcement and the badges show again."
        } catch {
            return "Could not reset Year in Review 2026: \(error)"
        }
    }

    // MARK: - Local Notifications

    func loadLocalNotificationLogSummary() async {
        let entries = await WMFLocalNotificationDataController.shared.loadLog()
        guard let last = entries.last else {
            localNotificationLogSummaryLines = ["No local notification log entries yet."]
            return
        }

        let scheduledCount = entries.filter { $0.event == .scheduled }.count
        let backgroundRuns = entries.filter { $0.event == .runStarted && $0.appState == "background" }.count
        localNotificationLogSummaryLines = [
            "\(entries.count) entries, \(backgroundRuns) background runs, \(scheduledCount) scheduled",
            "Latest: \(last.event.rawValue) at \(last.timestamp.formatted(date: .abbreviated, time: .standard))"
        ]
    }

    func exportLocalNotificationLog() {
        Task {
            do {
                let data = try await WMFLocalNotificationDataController.shared.exportLogData()
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("local-notifications-log.json")
                try data.write(to: url, options: .atomic)
                localNotificationLogExportFile = WMFDeveloperSettingsExportFile(url: url)
            } catch {
                WMFToastPresenter.shared.show(WMFToastConfig(title: .init("Could not export the log: \(error)")))
            }
        }
    }

    func resetLocalNotificationHandledDays() {
        Task {
            await WMFLocalNotificationDataController.shared.resetHandledDays()
            WMFToastPresenter.shared.show(WMFToastConfig(title: .init("Handled days reset. The next refresh can schedule again today.")))
        }
    }

    func runDailyTopReadRefreshNow() {
        guard let localNotificationActions else { return }
        guard enableDailyTopReadNotifications else {
            WMFToastPresenter.shared.show(WMFToastConfig(title: .init("Turn on Daily Top Read Notifications first.")))
            return
        }
        Task {
            await localNotificationActions.runDailyTopReadRefreshNow()
            await loadLocalNotificationLogSummary()
            let latest = await WMFLocalNotificationDataController.shared.loadLog().last?.event.rawValue ?? "none"
            WMFToastPresenter.shared.show(WMFToastConfig(title: .init("Refresh finished. Latest log event: \(latest)")))
        }
    }

    func clearLocalNotificationLog() {
        Task {
            await WMFLocalNotificationDataController.shared.clearLog()
            await loadLocalNotificationLogSummary()
            WMFToastPresenter.shared.show(WMFToastConfig(title: .init("Local notification log cleared.")))
        }
    }
}
