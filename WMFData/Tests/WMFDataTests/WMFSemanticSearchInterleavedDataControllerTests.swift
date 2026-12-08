import Foundation
import Testing
import WMFDataTestSupport
@_spi(Testing) @testable import WMFData
@testable import WMFDataMocks

@Suite(.serialized)
final class WMFSemanticSearchInterleavedDataControllerTests {

    private let fixture = WMFDataTestFixture()
    private let controller = WMFSemanticSearchInterleavedDataController.shared

    @Test
    func onlyArabicShowsTheLastUpdateInPlaceOfReferences() {
        #expect(controller.showsLastUpdatedInPlaceOfReferences(languageCode: "ar"))
        #expect(controller.showsLastUpdatedInPlaceOfReferences(languageCode: "fr") == false)
        #expect(controller.showsLastUpdatedInPlaceOfReferences(languageCode: "ja") == false)
        #expect(controller.showsLastUpdatedInPlaceOfReferences(languageCode: "en") == false)
        #expect(controller.showsLastUpdatedInPlaceOfReferences(languageCode: nil) == false)
    }

    @Test
    func isOffAndUnassignedWhileTheLocalFlagIsOff() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            #expect(controller.isEnabled == false)
            #expect(controller.isEligible(languageCode: "fr") == false)
            let enrolled = try controller.enrollIfNeeded(languageCode: "fr")
            #expect(enrolled == nil)
            #expect(controller.experimentAssignment == nil)
            #expect(controller.shouldInterleave(languageCode: "fr") == false)
        }
    }

    @Test
    func onlyTargetLanguagesEnroll() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true

            let english = try controller.enrollIfNeeded(languageCode: "en")
            #expect(english == nil)
            #expect(controller.experimentAssignment == nil, "A reader who has not reached search on a target wiki has no arm")

            let french = try controller.enrollIfNeeded(languageCode: "fr")
            #expect(french != nil)
            #expect(controller.experimentAssignment != nil)
        }
    }

    @Test
    func assignmentStaysAcrossLaterSearchesAndLanguages() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true

            let first = try #require(try controller.enrollIfNeeded(languageCode: "fr"))
            for languageCode in ["fr", "ar", "ja", "fr"] {
                let again = try controller.enrollIfNeeded(languageCode: languageCode)
                #expect(again == first)
            }
            #expect(controller.experimentAssignment == first)
        }
    }

    @Test
    func killSwitchReturnsEveryoneToLexicalWithoutLosingTheArm() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .treatment
            #expect(controller.shouldInterleave(languageCode: "fr"))
            #expect(controller.shouldInterleave(languageCode: "en") == false, "Not a target language")

            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = false
            #expect(controller.shouldInterleave(languageCode: "fr") == false)
            #expect(controller.experimentAssignment == .treatment)
        }
    }

    @Test
    func controlArmNeverInterleaves() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .control

            #expect(controller.shouldInterleave(languageCode: "fr") == false)
        }
    }

    @Test
    func rollSplitsAtTheControlShare() async throws {
        let store = WMFMockKeyValueStore()
        let experiments = WMFExperimentsDataController(store: store)
        let control = try experiments.determineBucketForExperiment(.semanticSearchInterleaved, withPercentage: 50, randomIntProvider: { 50 })
        try experiments.resetExperiment(.semanticSearchInterleaved)
        let treatment = try experiments.determineBucketForExperiment(.semanticSearchInterleaved, withPercentage: 50, randomIntProvider: { 51 })

        #expect(control == .semanticSearchInterleavedControl)
        #expect(treatment == .semanticSearchInterleavedGroupB)
    }

    @Test
    func forcedAssignmentIsReportedAsForcedAndDoesNotReplaceThePersistedArm() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            let persisted = try #require(try controller.enrollIfNeeded(languageCode: "fr"))
            #expect(controller.experimentData?.coordinator == "custom")

            let forced: WMFSemanticSearchInterleavedDataController.ExperimentAssignment = persisted == .control ? .treatment : .control
            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = forced
            #expect(controller.experimentAssignment == forced)
            #expect(controller.experimentData?.coordinator == "forced")

            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = nil
            #expect(controller.experimentAssignment == persisted)
        }
    }

    @Test
    func experimentDataCarriesTheInstallIDAndArm() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDataEnvironment.current.appInstallIDUtility = { "install-id" }
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .treatment

            let data = try #require(controller.experimentData)
            #expect(data.enrolled == WMFSemanticSearchInterleavedDataController.experimentName)
            #expect(data.assigned == "treatment")
            #expect(data.subjectId == "install-id")
        }
    }

    @Test
    func theSearchEventsCarryTheExperimentOnlyWhenAnAppLanguageIsATargetWiki() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .control

            WMFDataEnvironment.current.appData = WMFAppData(appLanguages: [WMFLanguage(languageCode: "en", languageVariantCode: nil)])
            #expect(controller.hasEligibleAppLanguage == false)
            #expect(controller.experimentData != nil, "The install has an arm")
            #expect(controller.searchEventsExperimentData == nil)

            WMFDataEnvironment.current.appData = WMFAppData(appLanguages: [
                WMFLanguage(languageCode: "en", languageVariantCode: nil),
                WMFLanguage(languageCode: "fr", languageVariantCode: nil)
            ])
            #expect(controller.hasEligibleAppLanguage)
            #expect(controller.searchEventsExperimentData?.enrolled == WMFSemanticSearchInterleavedDataController.experimentName)
            #expect(controller.searchEventsExperimentData?.assigned == "control")

            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = false
            #expect(controller.searchEventsExperimentData == nil, "The experiment is off")
        }
    }

    @Test
    func anInstallWithNoArmHasNoExperimentForTheSearchEvents() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            WMFDataEnvironment.current.appData = WMFAppData(appLanguages: [WMFLanguage(languageCode: "fr", languageVariantCode: nil)])

            #expect(controller.hasEligibleAppLanguage)
            #expect(controller.searchEventsExperimentData == nil)
        }
    }

    @Test
    func clearingTheAssignmentRerollsOnTheNextEligibleSearch() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            try controller.enrollIfNeeded(languageCode: "fr")
            #expect(controller.experimentAssignment != nil)

            try controller.clearExperimentAssignment()
            #expect(controller.experimentAssignment == nil)

            try controller.enrollIfNeeded(languageCode: "fr")
            #expect(controller.experimentAssignment != nil)
        }
    }

    @Test
    func searchOpenEnrollsOnlyReadersWithATargetAppLanguage() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true

            WMFDataEnvironment.current.appData = WMFAppData(appLanguages: [WMFLanguage(languageCode: "en", languageVariantCode: nil)])
            let englishOnly = try controller.enrollIfNeeded()
            #expect(englishOnly == nil)
            #expect(controller.experimentAssignment == nil)

            // The reader adds French before they ever reach search on a target wiki.
            WMFDataEnvironment.current.appData = WMFAppData(appLanguages: [
                WMFLanguage(languageCode: "en", languageVariantCode: nil),
                WMFLanguage(languageCode: "fr", languageVariantCode: nil)
            ])
            let withFrench = try controller.enrollIfNeeded()
            #expect(withFrench != nil)
            #expect(controller.experimentAssignment == withFrench)

            // Switching language again keeps the arm.
            WMFDataEnvironment.current.appData = WMFAppData(appLanguages: [WMFLanguage(languageCode: "en", languageVariantCode: nil)])
            let afterSwitch = try controller.enrollIfNeeded()
            #expect(afterSwitch == nil, "Not eligible now, but the persisted arm is untouched")
            #expect(controller.experimentAssignment == withFrench)
        }
    }

    @Test
    func addedTargetLanguageIsEligible() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            #expect(controller.isEligible(languageCode: "en") == false)

            WMFDeveloperSettingsDataController.shared.addSemanticSearchInterleavedTargetLanguageCode = "en"
            #expect(controller.isEligible(languageCode: "en"))
            #expect(controller.isEligible(languageCode: "fr"), "The target languages stay")
            let assignment = try controller.enrollIfNeeded(languageCode: "en")
            #expect(assignment != nil)

            WMFDeveloperSettingsDataController.shared.addSemanticSearchInterleavedTargetLanguageCode = nil
            #expect(controller.isEligible(languageCode: "en") == false)
        }
    }

    @Test
    func addedTargetLanguageAlsoEnrollsOnSearchOpen() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            WMFDataEnvironment.current.appData = WMFAppData(appLanguages: [WMFLanguage(languageCode: "en", languageVariantCode: nil)])
            let before = try controller.enrollIfNeeded()
            #expect(before == nil)

            WMFDeveloperSettingsDataController.shared.addSemanticSearchInterleavedTargetLanguageCode = "en"
            let after = try controller.enrollIfNeeded()
            #expect(after != nil)
        }
    }

    @Test
    func forcedRetrievalScenarioAppliesOnlyToInterleavedSearches() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .treatment
            #expect(controller.forcedRetrievalScenario(languageCode: "fr") == nil, "Nothing is forced yet")

            for scenario in WMFSemanticSearchInterleavedDataController.ForcedRetrievalScenario.allCases {
                WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedRetrievalScenario = scenario
                #expect(controller.forcedRetrievalScenario(languageCode: "fr") == scenario)
            }

            #expect(controller.forcedRetrievalScenario(languageCode: "en") == nil, "Not a target language")

            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .control
            #expect(controller.forcedRetrievalScenario(languageCode: "fr") == nil, "Control readers see today's search")

            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .treatment
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = false
            #expect(controller.forcedRetrievalScenario(languageCode: "fr") == nil, "The kill switch wins")
        }
    }

    @Test
    func reinstallRollsAFreshArm() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            try controller.enrollIfNeeded(languageCode: "fr")
            #expect(controller.experimentAssignment != nil)

            // A reinstall starts with empty stores.
            WMFDataEnvironment.current.sharedCacheStore = WMFMockKeyValueStore()
            WMFDataEnvironment.current.userDefaultsStore = WMFMockKeyValueStore()
            #expect(controller.experimentAssignment == nil)

            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            try controller.enrollIfNeeded(languageCode: "fr")
            #expect(controller.experimentAssignment != nil)
        }
    }

    @Test
    func turningOffInSettingsReturnsToLexicalAndKeepsTheArm() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .treatment
            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedRetrievalScenario = .semanticFails
            #expect(controller.isTurnedOffInSettings == false, "On by default")
            #expect(controller.shouldInterleave(languageCode: "fr"))

            try controller.setTurnedOffInSettings(true)
            #expect(controller.isTurnedOffInSettings)
            #expect(controller.shouldInterleave(languageCode: "fr") == false)
            #expect(controller.forcedRetrievalScenario(languageCode: "fr") == nil, "Lexical search has no retrieval scenario")
            #expect(controller.experimentAssignment == .treatment)
            #expect(controller.experimentData?.assigned == "treatment")
            #expect(controller.isSettingsEntryAvailable, "The reader can turn it back on")

            try controller.setTurnedOffInSettings(false)
            #expect(controller.shouldInterleave(languageCode: "fr"))
        }
    }

    @Test
    func turnedOffStaysAcrossLaunches() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .treatment
            let userDefaultsStore = try #require(WMFDataEnvironment.current.userDefaultsStore)

            try controller.setTurnedOffInSettings(true)

            let saved: Bool? = try userDefaultsStore.load(key: WMFUserDefaultsKey.semanticSearchInterleavedTurnedOff.rawValue)
            #expect(saved == true, "The value is in the store, not in memory")
            #expect(controller.shouldInterleave(languageCode: "fr") == false)
        }
    }

    @Test
    func settingsEntryIsOnlyForTheTreatmentArmOfAnEnabledExperiment() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            #expect(controller.isSettingsEntryAvailable == false, "The experiment is off")

            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            #expect(controller.isSettingsEntryAvailable == false, "No arm yet")

            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .control
            #expect(controller.isSettingsEntryAvailable == false)

            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .treatment
            #expect(controller.isSettingsEntryAvailable)

            WMFDataEnvironment.current.appData = WMFAppData(appLanguages: [WMFLanguage(languageCode: "en", languageVariantCode: nil)])
            #expect(controller.isSettingsEntryAvailable, "The app languages have no effect")

            WMFDeveloperSettingsDataController.shared.enableSemanticSearch = true
            #expect(controller.isSettingsEntryAvailable == false, "Dive is on, so this experiment is off")
        }
    }

    @Test
    func staysOffWhileDiveIsOn() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            #expect(controller.isEnabled)
            #expect(controller.isEligible(languageCode: "fr"))

            WMFDeveloperSettingsDataController.shared.enableSemanticSearch = true
            #expect(controller.isEnabled == false)
            #expect(controller.isEligible(languageCode: "fr") == false)
            let enrolled = try controller.enrollIfNeeded(languageCode: "fr")
            #expect(enrolled == nil)
            #expect(controller.experimentAssignment == nil)
        }
    }

    @Test
    func diveKeepsRunningWhenBothFlagsAreOn() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            let dive = WMFSemanticSearchDataController.shared
            WMFDeveloperSettingsDataController.shared.enableSemanticSearch = true
            WMFDeveloperSettingsDataController.shared.forceSemanticSearchExperimentAssignment = .groupB
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true

            #expect(dive.isEligible(languageCode: "fr"))
            #expect(dive.isEntryPointAvailable(languageCode: "fr"))
            #expect(dive.isSettingsEntryAvailable)
        }
    }

    // MARK: - Remote config

    private typealias RemoteSettings = WMFFeatureConfigResponse.IOS.SemanticSearchInterleaved

    @Test
    func featureConfigDecodesTheInterleavedSettings() throws {
        let json = Data("""
        {"commonv1": {"yir": []}, "iosv1": {"semanticSearchv3": {"enabled": true, "languages": ["ar", "fr", "ja"], "listLength": 12, "debounceMillis": 400, "timeoutMillis": 3000, "enrollmentPercentage": 0.2, "generation": 1}}}
        """.utf8)

        let settings = try #require(try JSONDecoder().decode(WMFFeatureConfigResponse.self, from: json).ios.semanticSearchInterleaved)

        #expect(settings == RemoteSettings(enabled: true, languages: ["ar", "fr", "ja"], listLength: 12, debounceMillis: 400, timeoutMillis: 3000, enrollmentPercentage: 0.2, generation: 1))
    }

    @Test
    func featureConfigWithoutTheInterleavedSettingsKeepsTheExperimentOff() async throws {
        let json = Data("""
        {"commonv1": {"yir": []}, "iosv1": {}}
        """.utf8)
        let config = try JSONDecoder().decode(WMFFeatureConfigResponse.self, from: json)
        #expect(config.ios.semanticSearchInterleaved == nil)

        let emptySettings = Data("""
        {"commonv1": {"yir": []}, "iosv1": {"semanticSearchv3": {}}}
        """.utf8)
        let settings = try JSONDecoder().decode(WMFFeatureConfigResponse.self, from: emptySettings).ios.semanticSearchInterleaved
        #expect(settings == RemoteSettings(enabled: false, languages: [], listLength: 10, debounceMillis: 500, timeoutMillis: 5000, enrollmentPercentage: 0, generation: 0))
    }

    @Test(arguments: [
        #"{"enabled": "true"}"#,
        #"{"enabled": true, "enrollmentPercentage": "0.5"}"#,
        #"{"enabled": true, "generation": 1.5}"#,
        #"{"enabled": true, "languages": "fr"}"#,
        "true"
    ])
    func interleavedSettingsWithAWrongTypeKeepTheExperimentOffAndTheOtherSettings(settingsJSON: String) throws {
        let json = Data("""
        {"commonv1": {"yir": []}, "iosv1": {"yirMinAppVersion": 6200, "visualEditorEnabled": true, "semanticSearchv3": \(settingsJSON)}}
        """.utf8)

        let config = try JSONDecoder().decode(WMFFeatureConfigResponse.self, from: json)

        #expect(config.ios.semanticSearchInterleaved == nil)
        #expect(config.ios.yirMinAppVersion == 6200)
        #expect(config.ios.visualEditorEnabled == true)
    }

    @Test
    func remoteSwitchTurnsTheExperimentOnForTheRemoteLanguages() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            try saveRemoteSettings(RemoteSettings(enabled: true, languages: ["fr", "pt"], enrollmentPercentage: 1))

            #expect(WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved == false)
            #expect(controller.isEnabled)
            #expect(controller.targetLanguageCodes == ["fr", "pt"])
            #expect(controller.isEligible(languageCode: "pt"))
            #expect(controller.isEligible(languageCode: "ar") == false, "The developer settings languages do not apply")
        }
    }

    @Test
    func remoteSwitchOffIsTheKillSwitchAndKeepsTheArm() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            try saveRemoteSettings(RemoteSettings(enabled: true, languages: ["fr"], enrollmentPercentage: 1))
            let arm = try #require(try controller.enrollIfNeeded(languageCode: "fr"))

            try saveRemoteSettings(RemoteSettings(enabled: false, languages: ["fr"], enrollmentPercentage: 1))
            #expect(controller.isEnabled == false)
            #expect(controller.shouldInterleave(languageCode: "fr") == false)
            #expect(controller.isSettingsEntryAvailable == false)
            #expect(controller.experimentAssignment == arm)

            try saveRemoteSettings(RemoteSettings(enabled: true, languages: ["fr"], enrollmentPercentage: 1))
            #expect(try controller.enrollIfNeeded(languageCode: "fr") == arm)
        }
    }

    @Test
    func remoteLanguagesWinOverTheDeveloperSettingsLanguages() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            #expect(controller.targetLanguageCodes == ["fr", "ar", "ja"])

            try saveRemoteSettings(RemoteSettings(enabled: false, languages: ["pt"]))
            #expect(controller.targetLanguageCodes == ["pt"])

            WMFDeveloperSettingsDataController.shared.addSemanticSearchInterleavedTargetLanguageCode = "en"
            #expect(controller.targetLanguageCodes == ["pt", "en"])
        }
    }

    @Test
    func onlyInstallsBelowTheEnrollmentPercentageGetAnArm() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            try saveRemoteSettings(RemoteSettings(enabled: true, languages: ["fr"], enrollmentPercentage: 0.2))

            try saveEnrollmentValue(0.2)
            #expect(try controller.enrollIfNeeded(languageCode: "fr") == nil)
            #expect(controller.experimentAssignment == nil)
            #expect(controller.shouldInterleave(languageCode: "fr") == false)
            #expect(controller.isSettingsEntryAvailable == false)

            try saveEnrollmentValue(0.19)
            #expect(try controller.enrollIfNeeded(languageCode: "fr") != nil)
            #expect(controller.experimentAssignment != nil)
        }
    }

    @Test
    func aHigherEnrollmentPercentageLetsMoreInstallsIn() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            try saveEnrollmentValue(0.5)
            try saveRemoteSettings(RemoteSettings(enabled: true, languages: ["fr"], enrollmentPercentage: 0.2))
            #expect(try controller.enrollIfNeeded(languageCode: "fr") == nil)

            try saveRemoteSettings(RemoteSettings(enabled: true, languages: ["fr"], enrollmentPercentage: 0.6))
            #expect(try controller.enrollIfNeeded(languageCode: "fr") != nil)
        }
    }

    @Test
    func anInstallWithAnArmKeepsItWhenTheEnrollmentPercentageGoesDown() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            try saveEnrollmentValue(0.5)
            try saveRemoteSettings(RemoteSettings(enabled: true, languages: ["fr"], enrollmentPercentage: 0.6))
            let arm = try #require(try controller.enrollIfNeeded(languageCode: "fr"))

            try saveRemoteSettings(RemoteSettings(enabled: true, languages: ["fr"], enrollmentPercentage: 0))
            #expect(try controller.enrollIfNeeded(languageCode: "fr") == arm)
            #expect(controller.experimentAssignment == arm)
        }
    }

    @Test(arguments: [-0.1, 1.5, 20])
    func anEnrollmentPercentageOutOfRangeLetsNoInstallIn(enrollmentPercentage: Double) async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            try saveEnrollmentValue(0)
            try saveRemoteSettings(RemoteSettings(enabled: true, languages: ["fr"], enrollmentPercentage: enrollmentPercentage))

            #expect(try controller.enrollIfNeeded(languageCode: "fr") == nil)
            #expect(controller.experimentAssignment == nil)
        }
    }

    @Test
    func theEnrollmentValueIsMadeOnceAndStays() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            try saveRemoteSettings(RemoteSettings(enabled: true, languages: ["fr"], enrollmentPercentage: 0))
            #expect(loadEnrollmentValue() == nil, "An install that does not search on a target wiki has no value")

            try controller.enrollIfNeeded(languageCode: "en")
            #expect(loadEnrollmentValue() == nil)

            try controller.enrollIfNeeded(languageCode: "fr")
            let value = try #require(loadEnrollmentValue())
            #expect((0..<1).contains(value))

            try controller.enrollIfNeeded(languageCode: "fr")
            #expect(loadEnrollmentValue() == value)
        }
    }

    @Test
    func theDeveloperFlagLetsEveryInstallIn() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            try saveEnrollmentValue(0.99)
            try saveRemoteSettings(RemoteSettings(enabled: true, languages: ["fr"], enrollmentPercentage: 0))
            #expect(try controller.enrollIfNeeded(languageCode: "fr") == nil)

            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            #expect(try controller.enrollIfNeeded(languageCode: "fr") != nil)
        }
    }

    @Test
    func configurationComesFromTheRemoteSettings() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            #expect(controller.configuration == .default)
            #expect(controller.configuration.generation == 0, "The events report 0 for the app defaults")

            try saveRemoteSettings(RemoteSettings(enabled: true, languages: ["fr"], listLength: 12, debounceMillis: 400, timeoutMillis: 3000, enrollmentPercentage: 1, generation: 3))
            let configuration = controller.configuration
            #expect(configuration.listLength == 12)
            #expect(configuration.semanticResultsLimit == 12)
            #expect(configuration.lexicalResultsLimit == 12)
            #expect(configuration.fullTextThreshold == 12)
            #expect(configuration.debounceMilliseconds == 400)
            #expect(configuration.semanticTimeoutMilliseconds == 3000)
            #expect(configuration.generation == 3)
        }
    }

    @Test
    func remoteNumbersThatCannotWorkGetTheDefaults() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            try saveRemoteSettings(RemoteSettings(enabled: true, languages: ["fr"], listLength: 0, debounceMillis: -1, timeoutMillis: 0, enrollmentPercentage: 1, generation: 2))

            let configuration = controller.configuration
            #expect(configuration.listLength == 10)
            #expect(configuration.debounceMilliseconds == 500)
            #expect(configuration.semanticTimeoutMilliseconds == 5000)
            #expect(configuration.generation == 2)
        }
    }

    @Test
    func onlyASearchThatInterleavesUsesTheRemoteDebounce() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            try saveRemoteSettings(RemoteSettings(enabled: true, languages: ["fr"], debounceMillis: 400, enrollmentPercentage: 1))
            #expect(controller.searchDebounceMilliseconds(languageCode: "fr") == nil, "No arm yet")

            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .control
            #expect(controller.searchDebounceMilliseconds(languageCode: "fr") == nil)

            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .treatment
            #expect(controller.searchDebounceMilliseconds(languageCode: "fr") == 400)
            #expect(controller.searchDebounceMilliseconds(languageCode: "en") == nil, "Not a target language")

            try controller.setTurnedOffInSettings(true)
            #expect(controller.searchDebounceMilliseconds(languageCode: "fr") == nil)
        }
    }

    // MARK: - Exposure

    @Test
    func bothArmsSendTheExposureOnATargetWiki() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true

            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .treatment
            #expect(controller.shouldSendExposure(languageCode: "fr"))
            #expect(controller.shouldSendExposure(languageCode: "en") == false, "Not a target wiki")

            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .control
            #expect(controller.shouldSendExposure(languageCode: "fr"))
        }
    }

    @Test
    func anInstallWithNoArmSendsNoExposure() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            #expect(controller.shouldSendExposure(languageCode: "fr") == false, "The experiment is off")

            try saveRemoteSettings(RemoteSettings(enabled: true, languages: ["fr"], enrollmentPercentage: 0.5))
            try saveEnrollmentValue(0.9)
            try controller.enrollIfNeeded(languageCode: "fr")
            #expect(controller.experimentAssignment == nil)
            #expect(controller.shouldSendExposure(languageCode: "fr") == false, "The install is not in the enrollment share")

            try saveEnrollmentValue(0.1)
            try controller.enrollIfNeeded(languageCode: "fr")
            #expect(controller.shouldSendExposure(languageCode: "fr"))
        }
    }

    @Test
    func anInstallSendsTheExposureThreeTimesAtMost() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .control
            #expect(WMFSemanticSearchInterleavedDataController.maximumExposureCount == 3)

            for _ in 1...3 {
                #expect(controller.shouldSendExposure(languageCode: "fr"))
                #expect(controller.shouldSendExposure(languageCode: "fr"), "A check does not use up an exposure")
                try controller.markExposureSent()
            }

            #expect(controller.shouldSendExposure(languageCode: "fr") == false)
            #expect(controller.shouldSendExposure(languageCode: "ja") == false, "The maximum is for the install, not for each wiki")
        }
    }

    @Test
    func theExposureCountStaysAcrossLaunches() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .treatment
            let userDefaultsStore = try #require(WMFDataEnvironment.current.userDefaultsStore)

            try controller.markExposureSent()
            try controller.markExposureSent()

            let saved: Int? = try userDefaultsStore.load(key: WMFUserDefaultsKey.semanticSearchInterleavedExposureSentCount.rawValue)
            #expect(saved == 2, "The count is in the store, not in memory")
        }
    }

    @Test
    func aReaderWhoTurnedTheListOffSendsNoExposure() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            WMFDeveloperSettingsDataController.shared.forceSemanticSearchInterleavedExperimentAssignment = .treatment

            try controller.setTurnedOffInSettings(true)
            #expect(controller.shouldSendExposure(languageCode: "fr") == false)

            try controller.setTurnedOffInSettings(false)
            #expect(controller.shouldSendExposure(languageCode: "fr"))
        }
    }

    @Test
    func clearingTheAssignmentAlsoClearsTheExposureCount() async throws {
        try await fixture.withConfiguredEnvironment(configure: configureEnvironment) {
            WMFDeveloperSettingsDataController.shared.enableSemanticSearchInterleaved = true
            try controller.enrollIfNeeded(languageCode: "fr")
            for _ in 1...3 {
                try controller.markExposureSent()
            }
            #expect(controller.shouldSendExposure(languageCode: "fr") == false)

            try controller.clearExperimentAssignment()
            #expect(controller.shouldSendExposure(languageCode: "fr") == false, "No arm yet")

            try controller.enrollIfNeeded(languageCode: "fr")
            #expect(controller.shouldSendExposure(languageCode: "fr"))
        }
    }

    // MARK: - Helpers

    /// Replaces the remote feature config that the app has in its cache.
    private func saveRemoteSettings(_ settings: RemoteSettings) throws {
        let sharedCacheStore = try #require(WMFDataEnvironment.current.sharedCacheStore)
        let ios = WMFFeatureConfigResponse.IOS(hCaptcha: nil, semanticSearchInterleaved: settings)
        let config = WMFFeatureConfigResponse(common: WMFFeatureConfigResponse.Common(yir: []), ios: ios, cachedDate: Date())
        try sharedCacheStore.save(key: "Developer Settings", "AppsFeatureConfig", value: config)
        WMFDeveloperSettingsDataController.shared.reset()
    }

    private func saveEnrollmentValue(_ value: Double) throws {
        let userDefaultsStore = try #require(WMFDataEnvironment.current.userDefaultsStore)
        try userDefaultsStore.save(key: WMFUserDefaultsKey.semanticSearchInterleavedEnrollmentValue.rawValue, value: value)
    }

    private func loadEnrollmentValue() -> Double? {
        try? WMFDataEnvironment.current.userDefaultsStore?.load(key: WMFUserDefaultsKey.semanticSearchInterleavedEnrollmentValue.rawValue)
    }

    private func configureEnvironment() async {
        WMFDataEnvironment.current.userDefaultsStore = WMFMockKeyValueStore()
        WMFDataEnvironment.current.sharedCacheStore = WMFMockKeyValueStore()
    }
}
