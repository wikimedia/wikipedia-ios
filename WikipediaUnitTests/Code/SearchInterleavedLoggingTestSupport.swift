import Foundation
import WMFData
import WMFTestKitchen
@testable import Wikipedia

/// Keeps the events that a `SearchInstrumentation` sends in a test: the events of the `apps-search`
/// instrument, the exposure of an experiment, and the research events of the `ios.search` stream.
@MainActor
final class SearchEventRecorder {

    private let sender = RecordedEventSender()
    /// The instrument keeps a weak reference to the client, so the recorder keeps it alive.
    let client: TestKitchenClient
    private(set) var researchEvents: [SearchResearchEvent] = []

    init() {
        client = TestKitchenClient(clientDataCallback: NoClientData(), eventSender: sender)
    }

    var events: [Event] {
        sender.events
    }

    func makeInstrumentation(isEnabled: Bool = true) -> SearchInstrumentation {
        SearchInstrumentation(client: client, isEnabled: isEnabled, researchEventSender: { [weak self] event in
            self?.researchEvents.append(event)
        })
    }

    func removeAllEvents() {
        sender.events.removeAll()
        researchEvents.removeAll()
    }

    /// The `action_context` of an event. `InstrumentImpl` writes each value as a string.
    static func context(of event: Event) throws -> [String: String] {
        guard let data = event.actionContext?.data(using: .utf8),
              let context = try JSONSerialization.jsonObject(with: data) as? [String: String] else {
            throw RecorderError.noActionContext
        }
        return context
    }

    /// The `action_data` of a research event.
    static func actionData(of event: SearchResearchEvent) throws -> [String: Any] {
        guard let data = event.actionData.data(using: .utf8),
              let actionData = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw RecorderError.noActionData
        }
        return actionData
    }

    enum RecorderError: Error {
        case noActionContext
        case noActionData
    }
}

private final class RecordedEventSender: EventSender {
    var events: [Event] = []

    func sendEvents(_ events: [Event]) {
        self.events.append(contentsOf: events)
    }
}

private struct NoClientData: ClientDataCallback {
    func getAgentData() -> AgentData? { nil }
    func getMediawikiData() -> MediawikiData? { nil }
    func getPerformerData() -> PerformerData? { nil }
}

/// Puts the install in the semantic search interleaved experiment for one test. The settings of the
/// experiment are in the user defaults of the test host and stay after a test, so `leave` puts the
/// values back. The fixture puts the WMFData environment back.
struct InterleavedExperimentTestState {

    typealias Assignment = WMFSemanticSearchInterleavedDataController.ExperimentAssignment

    private let wasEnabled: Bool
    private let wasDiveEnabled: Bool
    private let previousAssignment: Assignment?
    private let wasTurnedOff: Bool
    private let previousExposureSentCount: Int?
    private let fixture: WMFDataTestFixture

    private static let exposureSentCountKey = WMFUserDefaultsKey.semanticSearchInterleavedExposureSentCount.rawValue

    /// - Parameters:
    ///   - assignment: Nil for an install with no arm.
    ///   - appLanguageCodes: French is a wiki of the experiment. English is not.
    static func enter(assignment: Assignment?, appLanguageCodes: [String] = ["fr"]) async throws -> InterleavedExperimentTestState {
        let fixture = WMFDataTestFixture()
        await fixture.setUp()

        let developerSettings = WMFDeveloperSettingsDataController.shared
        let dataController = WMFSemanticSearchInterleavedDataController.shared
        let userDefaultsStore = WMFDataEnvironment.current.userDefaultsStore
        let state = InterleavedExperimentTestState(
            wasEnabled: developerSettings.enableSemanticSearchInterleaved,
            wasDiveEnabled: developerSettings.enableSemanticSearch,
            previousAssignment: developerSettings.forceSemanticSearchInterleavedExperimentAssignment,
            wasTurnedOff: dataController.isTurnedOffInSettings,
            // The store throws when the key has no value. A new install has no value.
            previousExposureSentCount: try? userDefaultsStore?.load(key: exposureSentCountKey),
            fixture: fixture
        )

        developerSettings.enableSemanticSearchInterleaved = true
        developerSettings.enableSemanticSearch = false
        developerSettings.forceSemanticSearchInterleavedExperimentAssignment = assignment
        try dataController.setTurnedOffInSettings(false)
        try userDefaultsStore?.save(key: exposureSentCountKey, value: 0)
        state.setAppLanguages(appLanguageCodes)
        await fixture.resetWMFDataTestState()
        return state
    }

    func setAppLanguages(_ languageCodes: [String]) {
        WMFDataEnvironment.current.appData = WMFAppData(appLanguages: languageCodes.map {
            WMFLanguage(languageCode: $0, languageVariantCode: nil)
        })
    }

    func leave() async throws {
        let developerSettings = WMFDeveloperSettingsDataController.shared
        let userDefaultsStore = WMFDataEnvironment.current.userDefaultsStore

        developerSettings.enableSemanticSearchInterleaved = wasEnabled
        developerSettings.enableSemanticSearch = wasDiveEnabled
        developerSettings.forceSemanticSearchInterleavedExperimentAssignment = previousAssignment
        try WMFSemanticSearchInterleavedDataController.shared.setTurnedOffInSettings(wasTurnedOff)
        if let previousExposureSentCount {
            try userDefaultsStore?.save(key: Self.exposureSentCountKey, value: previousExposureSentCount)
        } else {
            try userDefaultsStore?.remove(key: Self.exposureSentCountKey)
        }
        await fixture.tearDown()
    }
}
