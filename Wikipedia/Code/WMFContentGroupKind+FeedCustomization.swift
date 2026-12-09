import WMFData

extension WMFContentGroupKind {

    /// The card kinds that the Community feed settings screen can turn on and off, in the screen order.
    ///
    /// The Home tab's Community segment reads the same list to find if all the cards are hidden. The
    /// list does not include continue reading, related pages and suggested edits. That screen does not
    /// show those kinds, and they stay on. When the developer setting for the new For You modules is
    /// on, the list leaves out the kinds that For You modules replace: random (Random article module)
    /// and Places (Places of interest module, T430744).
    static var communityFeedCardKinds: [WMFContentGroupKind] {
        communityFeedCardKinds(newForYouModulesAreAvailable: WMFHomeDataController.shared.areNewForYouModulesAvailable())
    }

    /// Internal for tests.
    static func communityFeedCardKinds(newForYouModulesAreAvailable: Bool) -> [WMFContentGroupKind] {
        let kinds: [WMFContentGroupKind] = [.news, .onThisDay, .featuredArticle, .dailyGame, .topRead, .location, .random, .pictureOfTheDay]
        let replaced = kindsReplacedByForYouModules(newForYouModulesAreAvailable: newForYouModulesAreAvailable)
        return kinds.filter { !replaced.contains($0) }
    }

    /// The kinds that the Community segment of the Home tab never shows: For You has its own
    /// Because you read module and, when its developer setting is on, the modules that replace
    /// other cards.
    static var kindsExcludedFromCommunityFeed: [WMFContentGroupKind] {
        kindsExcludedFromCommunityFeed(newForYouModulesAreAvailable: WMFHomeDataController.shared.areNewForYouModulesAvailable())
    }

    /// Internal for tests.
    static func kindsExcludedFromCommunityFeed(newForYouModulesAreAvailable: Bool) -> [WMFContentGroupKind] {
        [.relatedPages] + kindsReplacedByForYouModules(newForYouModulesAreAvailable: newForYouModulesAreAvailable)
    }

    /// Random is replaced by the Random article module, and the location kinds by Places of interest.
    private static func kindsReplacedByForYouModules(newForYouModulesAreAvailable: Bool) -> [WMFContentGroupKind] {
        newForYouModulesAreAvailable ? [.random, .location, .locationPlaceholder] : []
    }

    var isInFeed: Bool {
        guard isGlobal else {
            return !feedContentController.contentLanguageCodes(for: self).isEmpty
        }
        return feedContentController.isGlobalContentGroupKind(inFeed: self)
    }

    var isCustomizable: Bool {
        return WMFExploreFeedContentController.customizableContentGroupKindNumbers().contains(NSNumber(value: rawValue))
    }

    var isGlobal: Bool {
        return WMFExploreFeedContentController.globalContentGroupKindNumbers().contains(NSNumber(value: rawValue))
    }
    
    var isNonDateBased: Bool {
        return WMFExploreFeedContentController.nonDateBasedContentGroupKindNumbers().contains(NSNumber(value: rawValue))
    }

    var contentLanguageCodes: [String] {
        return feedContentController.contentLanguageCodes(for: self)
    }

    private var feedContentController: WMFExploreFeedContentController {
        return MWKDataStore.shared().feedContentController
    }
}
