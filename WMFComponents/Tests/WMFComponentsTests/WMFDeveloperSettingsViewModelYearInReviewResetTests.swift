import Foundation
import Testing
@testable import WMFComponents
@testable import WMFData
@testable import WMFDataMocks

@MainActor
@Suite
struct WMFDeveloperSettingsViewModelYearInReviewResetTests {

    private enum StubError: Error {
        case noDataController
    }

    private let seenKeys: [WMFUserDefaultsKey] = [
        .seenYearInReview2026FeatureAnnouncement,
        .seenYearInReview2026IntroSlide,
        .seenYearInReview2026SwipeOnboarding,
        .yearInReview2026SurveyPresented,
        .tappedYIR2026,
        .tappedActivityTabYIR
    ]

    private func makeViewModel() -> WMFDeveloperSettingsViewModel {
        let strings = WMFDeveloperSettingsLocalizedStrings(developerSettings: "", doNotPostImageRecommendations: "", sendAnalyticsToWMFLabs: "", bypassDonation: "", forceEmailAuth: "", done: "")
        return WMFDeveloperSettingsViewModel(localizedStrings: strings)
    }

    @Test
    func resetForgetsTheSeenStateAndUpdatesTheEntryPoints() async throws {
        let userDefaultsStore = WMFMockKeyValueStore()
        for key in seenKeys {
            try userDefaultsStore.save(key: key.rawValue, value: true)
        }
        try userDefaultsStore.save(key: WMFUserDefaultsKey.yearInReviewSettingsIsEnabled.rawValue, value: false)
        let temporaryDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let coreDataStore = try await WMFCoreDataStore(appContainerURL: temporaryDirectory)
        let dataController = try WMFYearInReviewDataController(coreDataStore: coreDataStore, userDefaultsStore: userDefaultsStore)

        let received = NotificationRecorder(names: [WMFNSNotification.yearInReviewActivityTabBadgeNeedsUpdate, WMFNSNotification.yearInReviewEntryPointNeedsUpdate])
        let title = makeViewModel().resetYiRSeenState(dataController: { dataController })
        let receivedNames = received.stop()

        #expect(title.contains("reset"))
        for key in seenKeys {
            let value: Bool? = try? userDefaultsStore.load(key: key.rawValue)
            #expect(value == nil, "\(key.rawValue)")
        }
        let optOut: Bool? = try? userDefaultsStore.load(key: WMFUserDefaultsKey.yearInReviewSettingsIsEnabled.rawValue)
        #expect(optOut == false)
        #expect(receivedNames.contains(WMFNSNotification.yearInReviewActivityTabBadgeNeedsUpdate))
        #expect(receivedNames.contains(WMFNSNotification.yearInReviewEntryPointNeedsUpdate))
    }

    @Test
    func resetReportsAnError() {
        let title = makeViewModel().resetYiRSeenState(dataController: { throw StubError.noDataController })

        #expect(title.contains("Could not reset"))
    }
}

/// Records the names of the notifications that are posted while it is active.
private final class NotificationRecorder: @unchecked Sendable {
    // Unchecked: the lock protects `names`.
    private let lock = NSLock()
    private var names: [Notification.Name] = []
    private var observers: [NSObjectProtocol] = []

    init(names observedNames: [Notification.Name]) {
        observers = observedNames.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] notification in
                guard let self else { return }
                self.lock.lock()
                self.names.append(notification.name)
                self.lock.unlock()
            }
        }
    }

    func stop() -> [Notification.Name] {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        lock.lock()
        defer { lock.unlock() }
        return names
    }
}
