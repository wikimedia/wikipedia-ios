import Foundation
import Testing
@testable import WMFData
@testable import WMFDataMocks

@Suite
struct WMFHomeDataControllerSettingsTests {

    private func makeController(newForYouModulesAreEnabled: Bool = true) -> WMFHomeDataController {
        return WMFHomeDataController(userDefaultsStore: WMFMockKeyValueStore(), newForYouModulesAreEnabled: { newForYouModulesAreEnabled })
    }

    // MARK: - Defaults

    @Test
    func communityModulesDefaultToOn() {
        let controller = makeController()
        #expect(controller.communityFeaturedArticleIsOn() == true)
        #expect(controller.communityTopReadIsOn() == true)
        #expect(controller.communityInTheNewsIsOn() == true)
        #expect(controller.communityOnThisDayIsOn() == true)
        #expect(controller.communityPictureOfTheDayIsOn() == true)
    }

    @Test
    func forYouModulesDefaultToOn() {
        let controller = makeController()
        #expect(controller.forYouBasedOnInterestsIsOn() == true)
        #expect(controller.forYouBecauseYouReadIsOn() == true)
        #expect(controller.forYouContinueReadingIsOn() == true)
    }

    @Test
    func seeFirstContentDefaultsToCommunity() {
        let controller = makeController()
        #expect(controller.seeFirstContent() == .community)
    }

    @Test
    func seeFirstContentPersistsChanges() {
        let controller = makeController()
        controller.setSeeFirstContent(.personalized)
        #expect(controller.seeFirstContent() == .personalized)
        controller.setSeeFirstContent(.community)
        #expect(controller.seeFirstContent() == .community)
    }

    // MARK: - Persistence

    @Test
    func communityModulesPersistChanges() {
        let controller = makeController()

        controller.setCommunityFeaturedArticleIsOn(false)
        controller.setCommunityTopReadIsOn(false)
        controller.setCommunityInTheNewsIsOn(false)
        controller.setCommunityOnThisDayIsOn(false)
        controller.setCommunityPictureOfTheDayIsOn(false)

        #expect(controller.communityFeaturedArticleIsOn() == false)
        #expect(controller.communityTopReadIsOn() == false)
        #expect(controller.communityInTheNewsIsOn() == false)
        #expect(controller.communityOnThisDayIsOn() == false)
        #expect(controller.communityPictureOfTheDayIsOn() == false)

        // Flip one back on to confirm round-trip both directions.
        controller.setCommunityTopReadIsOn(true)
        #expect(controller.communityTopReadIsOn() == true)
    }

    @Test
    func forYouModulesPersistChanges() {
        let controller = makeController()

        controller.setForYouBasedOnInterestsIsOn(false)
        controller.setForYouBecauseYouReadIsOn(false)
        controller.setForYouContinueReadingIsOn(false)

        #expect(controller.forYouBasedOnInterestsIsOn() == false)
        #expect(controller.forYouBecauseYouReadIsOn() == false)
        #expect(controller.forYouContinueReadingIsOn() == false)

        controller.setForYouContinueReadingIsOn(true)
        #expect(controller.forYouContinueReadingIsOn() == true)
    }

    // MARK: - Random article module

    @Test
    func forYouRandomDefaultsToOnAndPersistsChanges() {
        let controller = makeController()
        #expect(controller.forYouRandomIsOn() == true)

        controller.setForYouRandomIsOn(false)
        #expect(controller.forYouRandomIsOn() == false)

        controller.setForYouRandomIsOn(true)
        #expect(controller.forYouRandomIsOn() == true)
    }

    /// "Hide module" on the random card hides it for the day only, without turning the setting off.
    @Test
    func hidingTheRandomModuleLastsForTheRestOfTheDay() throws {
        let controller = makeController()
        let calendar = Calendar.current
        let morning = try #require(calendar.date(bySettingHour: 9, minute: 0, second: 0, of: Date()))
        let evening = try #require(calendar.date(bySettingHour: 21, minute: 0, second: 0, of: morning))
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: morning))

        #expect(controller.isForYouRandomVisible(now: morning) == true)

        controller.hideForYouRandomForToday(now: morning)

        #expect(controller.isForYouRandomVisible(now: evening) == false)
        #expect(controller.isForYouRandomVisible(now: tomorrow) == true)
        #expect(controller.forYouRandomIsOn() == true)
    }

    @Test
    func turningTheRandomModuleOnInSettingsUndoesTodaysHide() {
        let controller = makeController()
        controller.hideForYouRandomForToday()

        controller.setForYouRandomIsOn(true)

        #expect(controller.isForYouRandomVisible() == true)
    }

    @Test
    func theRandomModuleIsNotVisibleWhileItIsOffInSettings() {
        let controller = makeController()
        controller.setForYouRandomIsOn(false)
        #expect(controller.isForYouRandomVisible() == false)
    }

    @Test
    func theRandomModuleIsNotAvailableToTheControlGroup() {
        let controller = makeController(newForYouModulesAreEnabled: false)

        #expect(controller.areNewForYouModulesAvailable() == false)
        #expect(controller.forYouRandomIsOn() == true)
        #expect(controller.isForYouRandomVisible() == false)
    }

    @Test
    func thePlacesOfInterestModuleIsVisibleOnlyWithTheDeveloperSettingAndItsSwitchOn() {
        let controller = makeController()
        #expect(controller.isForYouPlacesOfInterestVisible() == true)

        controller.setForYouPlacesOfInterestIsOn(false)
        #expect(controller.isForYouPlacesOfInterestVisible() == false)

        let controlGroup = makeController(newForYouModulesAreEnabled: false)
        #expect(controlGroup.areNewForYouModulesAvailable() == false)
        #expect(controlGroup.forYouPlacesOfInterestIsOn() == true)
        #expect(controlGroup.isForYouPlacesOfInterestVisible() == false)
    }

    // MARK: - Games module

    @Test
    func forYouGamesDefaultsToOnAndPersistsChanges() {
        let controller = makeController()
        #expect(controller.forYouGamesIsOn() == true)
        #expect(controller.isForYouGamesVisible() == true)

        controller.setForYouGamesIsOn(false)
        #expect(controller.forYouGamesIsOn() == false)
        #expect(controller.isForYouGamesVisible() == false)

        controller.setForYouGamesIsOn(true)
        #expect(controller.isForYouGamesVisible() == true)
    }

    @Test
    func theGamesModuleIsNotAvailableToTheControlGroup() {
        let controller = makeController(newForYouModulesAreEnabled: false)

        #expect(controller.areNewForYouModulesAvailable() == false)
        #expect(controller.forYouGamesIsOn() == true)
        #expect(controller.isForYouGamesVisible() == false)
    }

    @Test
    func theGamesTeaserIsNilWhenTheModuleIsOff() async {
        let controller = makeController()
        controller.setForYouGamesIsOn(false)
        let teaser = await controller.fetchForYouGamesTeaser(project: .wikipedia(WMFLanguage(languageCode: "en", languageVariantCode: nil)))
        #expect(teaser == nil)
    }

    @Test
    func theGamesTeaserIsNilForAWikiWithoutGames() async {
        let controller = makeController()
        let teaser = await controller.fetchForYouGamesTeaser(project: .wikipedia(WMFLanguage(languageCode: "it", languageVariantCode: nil)))
        #expect(teaser == nil)
    }

    // MARK: - Selected Language

    @Test
    func selectedLanguageDefaultsToNil() {
        let controller = makeController()
        #expect(controller.selectedLanguage() == nil)
    }

    @Test
    func selectedLanguagePersistsChanges() {
        let controller = makeController()

        controller.setSelectedLanguage(WMFLanguage(languageCode: "es", languageVariantCode: nil))
        #expect(controller.selectedLanguage() == WMFLanguage(languageCode: "es", languageVariantCode: nil))

        controller.setSelectedLanguage(WMFLanguage(languageCode: "zh", languageVariantCode: "zh-hant"))
        #expect(controller.selectedLanguage() == WMFLanguage(languageCode: "zh", languageVariantCode: "zh-hant"))
    }

    // MARK: - Interest Topics

    @Test
    func interestTopicsDefaultToEmpty() {
        let controller = makeController()
        #expect(controller.interestTopics() == [])
    }

    @Test
    func interestTopicsPersistChanges() {
        let controller = makeController()

        controller.setInterestTopics([.architecture, .music, .stem])
        #expect(controller.interestTopics() == [.architecture, .music, .stem])
    }

    @Test
    func interestTopicsCanBeCleared() {
        let controller = makeController()

        controller.setInterestTopics([.architecture, .music])
        controller.setInterestTopics([])
        #expect(controller.interestTopics() == [])
    }

    @Test
    func separateControllersShareInterestTopics() {
        let store = WMFMockKeyValueStore()
        let writer = WMFHomeDataController(userDefaultsStore: store)
        writer.setInterestTopics([.biology, .films])

        let reader = WMFHomeDataController(userDefaultsStore: store)
        #expect(reader.interestTopics() == [.biology, .films])
    }

    // MARK: - Independence

    @Test
    func togglingOneModuleDoesNotAffectOthers() {
        let controller = makeController()

        controller.setCommunityFeaturedArticleIsOn(false)

        // Only the featured article toggle should have changed.
        #expect(controller.communityFeaturedArticleIsOn() == false)
        #expect(controller.communityTopReadIsOn() == true)
        #expect(controller.communityInTheNewsIsOn() == true)
        #expect(controller.communityOnThisDayIsOn() == true)
        #expect(controller.communityPictureOfTheDayIsOn() == true)

        // For You toggles are stored under separate keys and remain on.
        #expect(controller.forYouBasedOnInterestsIsOn() == true)
        #expect(controller.forYouBecauseYouReadIsOn() == true)
        #expect(controller.forYouContinueReadingIsOn() == true)
    }

    @Test
    func separateControllersShareTheSameStore() {
        let store = WMFMockKeyValueStore()
        let writer = WMFHomeDataController(userDefaultsStore: store)
        writer.setForYouBecauseYouReadIsOn(false)

        let reader = WMFHomeDataController(userDefaultsStore: store)
        #expect(reader.forYouBecauseYouReadIsOn() == false)
    }

    // MARK: - Hidden Cards

    @Test
    func hiddenCardKeysDefaultToEmpty() {
        let controller = makeController()
        #expect(controller.hiddenCardKeys() == [])
    }

    @Test
    func hideCardAppendsKey() {
        let controller = makeController()
        controller.hideCard(key: "featured_article_Octopus")
        #expect(controller.hiddenCardKeys() == ["featured_article_Octopus"])
    }

    @Test
    func hideCardIgnoresDuplicates() {
        let controller = makeController()
        controller.hideCard(key: "featured_article_Octopus")
        controller.hideCard(key: "featured_article_Octopus")
        #expect(controller.hiddenCardKeys().count == 1)
    }

    @Test
    func isCardHiddenReturnsTrueAfterHide() {
        let controller = makeController()
        controller.hideCard(key: "top_read_2025-06-26_enwiki")
        #expect(controller.isCardHidden(key: "top_read_2025-06-26_enwiki") == true)
    }

    @Test
    func isCardHiddenReturnsFalseForUnhiddenKey() {
        let controller = makeController()
        #expect(controller.isCardHidden(key: "top_read_2025-06-26_enwiki") == false)
    }

    @Test
    func hideCardEnforcesFIFOCapOf100() {
        let controller = makeController()
        for i in 0..<105 {
            controller.hideCard(key: "card_\(i)")
        }
        let keys = controller.hiddenCardKeys()
        #expect(keys.count == 100)
        // Oldest keys (0–4) should have been evicted; newest should remain.
        #expect(keys.contains("card_4") == false)
        #expect(keys.contains("card_5") == true)
        #expect(keys.contains("card_104") == true)
    }

    @Test
    func hiddenCardKeysSharedAcrossControllers() {
        let store = WMFMockKeyValueStore()
        let writer = WMFHomeDataController(userDefaultsStore: store)
        writer.hideCard(key: "for_you_enwiki_Octopus")

        let reader = WMFHomeDataController(userDefaultsStore: store)
        #expect(reader.isCardHidden(key: "for_you_enwiki_Octopus") == true)
    }

    @Test
    func hiddenCardKeysPreservesInsertionOrder() {
        let controller = makeController()
        controller.hideCard(key: "card_a")
        controller.hideCard(key: "card_b")
        controller.hideCard(key: "card_c")
        #expect(controller.hiddenCardKeys() == ["card_a", "card_b", "card_c"])
    }

    // MARK: - New For You modules tooltip

    @Test
    func newReaderIsNotEligibleForNewForYouModulesTooltip() {
        let controller = makeController()
        controller.recordUsedHomeBeforeNewForYouModulesIfNeeded()

        #expect(controller.usedHomeBeforeNewForYouModules() == false)
        #expect(controller.isEligibleForNewForYouModulesTooltip() == false)
    }

    @Test
    func readerWithoutStoredAnswerIsNotEligibleForNewForYouModulesTooltip() {
        let controller = makeController()
        controller.setHasSeenOneTimeOnboarding(true)

        #expect(controller.isEligibleForNewForYouModulesTooltip() == false)
    }

    @Test
    func readerWhoSawUpdatedHomeOnboardingIsEligibleForNewForYouModulesTooltip() {
        let controller = makeController()
        controller.setHasSeenUpdatedHomeOnboarding(true)
        controller.recordUsedHomeBeforeNewForYouModulesIfNeeded()

        #expect(controller.isEligibleForNewForYouModulesTooltip() == true)
    }

    @Test
    func readerWhoSawOneTimeHomeOnboardingIsEligibleForNewForYouModulesTooltip() {
        let controller = makeController()
        controller.setHasSeenOneTimeOnboarding(true)
        controller.recordUsedHomeBeforeNewForYouModulesIfNeeded()

        #expect(controller.isEligibleForNewForYouModulesTooltip() == true)
    }

    @Test
    func readerWhoSawForYouSwipeOnboardingIsEligibleForNewForYouModulesTooltip() {
        let controller = makeController()
        controller.setHasSeenForYouSwipeOnboarding(true)
        controller.recordUsedHomeBeforeNewForYouModulesIfNeeded()

        #expect(controller.isEligibleForNewForYouModulesTooltip() == true)
    }

    /// A new reader sets all three values in the first session. The stored answer must not change.
    @Test
    func newReaderStaysIneligibleAfterUsingHome() {
        let controller = makeController()
        controller.recordUsedHomeBeforeNewForYouModulesIfNeeded()

        controller.setHasSeenUpdatedHomeOnboarding(true)
        controller.setHasSeenOneTimeOnboarding(true)
        controller.setHasSeenForYouSwipeOnboarding(true)
        controller.recordUsedHomeBeforeNewForYouModulesIfNeeded()

        #expect(controller.usedHomeBeforeNewForYouModules() == false)
        #expect(controller.isEligibleForNewForYouModulesTooltip() == false)
    }

    @Test
    func storedAnswerIsSharedAcrossControllers() {
        let store = WMFMockKeyValueStore()
        let writer = WMFHomeDataController(userDefaultsStore: store, newForYouModulesAreEnabled: { true })
        writer.setHasSeenOneTimeOnboarding(true)
        writer.recordUsedHomeBeforeNewForYouModulesIfNeeded()

        let reader = WMFHomeDataController(userDefaultsStore: store, newForYouModulesAreEnabled: { true })
        #expect(reader.isEligibleForNewForYouModulesTooltip() == true)
    }

    /// A reader without the new modules, such as one in the control group, has nothing to announce.
    /// The answer is not stored, because the reader can still use Home before the modules arrive.
    @Test
    func readerWithoutNewForYouModulesIsNotEligibleForTooltip() {
        let controller = makeController(newForYouModulesAreEnabled: false)
        controller.setHasSeenOneTimeOnboarding(true)
        controller.recordUsedHomeBeforeNewForYouModulesIfNeeded()

        #expect(controller.usedHomeBeforeNewForYouModules() == false)
        #expect(controller.isEligibleForNewForYouModulesTooltip() == false)
    }

    /// A new reader who starts without the modules uses Home, and gets the modules in a later launch.
    @Test
    func newReaderWhoUsedHomeBeforeTheModulesArrivedIsEligibleForTooltip() {
        let store = WMFMockKeyValueStore()
        let launchWithoutModules = WMFHomeDataController(userDefaultsStore: store, newForYouModulesAreEnabled: { false })
        launchWithoutModules.recordUsedHomeBeforeNewForYouModulesIfNeeded()
        launchWithoutModules.setHasSeenUpdatedHomeOnboarding(true)

        let launchWithModules = WMFHomeDataController(userDefaultsStore: store, newForYouModulesAreEnabled: { true })
        launchWithModules.recordUsedHomeBeforeNewForYouModulesIfNeeded()

        #expect(launchWithModules.isEligibleForNewForYouModulesTooltip() == true)
    }

    /// A new reader who has the modules from the first launch, and loses and gets them again, stays ineligible.
    @Test
    func storedAnswerDoesNotChangeWhenTheModulesGoAndComeBack() {
        let store = WMFMockKeyValueStore()
        let firstLaunch = WMFHomeDataController(userDefaultsStore: store, newForYouModulesAreEnabled: { true })
        firstLaunch.recordUsedHomeBeforeNewForYouModulesIfNeeded()
        firstLaunch.setHasSeenUpdatedHomeOnboarding(true)

        let launchWithoutModules = WMFHomeDataController(userDefaultsStore: store, newForYouModulesAreEnabled: { false })
        launchWithoutModules.recordUsedHomeBeforeNewForYouModulesIfNeeded()

        let laterLaunch = WMFHomeDataController(userDefaultsStore: store, newForYouModulesAreEnabled: { true })
        laterLaunch.recordUsedHomeBeforeNewForYouModulesIfNeeded()

        #expect(laterLaunch.isEligibleForNewForYouModulesTooltip() == false)
    }
}
