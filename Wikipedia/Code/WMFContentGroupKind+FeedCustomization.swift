import WMFData

extension WMFContentGroupKind {

    /// The card kinds that the Community feed settings screen can turn on and off, in the screen order.
    ///
    /// The Home tab's Community segment reads the same list to find if all the cards are hidden. The
    /// list does not include continue reading, related pages and suggested edits. That screen does not
    /// show those kinds, and they stay on. When the For You feed has its Random article module (a
    /// developer setting for now), the list does not include random either: that module replaces
    /// the card.
    static var communityFeedCardKinds: [WMFContentGroupKind] {
        communityFeedCardKinds(forYouRandomIsAvailable: WMFHomeDataController.shared.isForYouRandomAvailable())
    }

    static func communityFeedCardKinds(forYouRandomIsAvailable: Bool) -> [WMFContentGroupKind] {
        let kinds: [WMFContentGroupKind] = [.news, .onThisDay, .featuredArticle, .dailyGame, .topRead, .location, .random, .pictureOfTheDay]
        return forYouRandomIsAvailable ? kinds.filter { $0 != .random } : kinds
    }

    /// The kinds that the Community segment of the Home tab never shows: For You has its own
    /// Because you read module and, when its developer setting is on, its own Random article
    /// module.
    static var kindsExcludedFromCommunityFeed: [WMFContentGroupKind] {
        kindsExcludedFromCommunityFeed(forYouRandomIsAvailable: WMFHomeDataController.shared.isForYouRandomAvailable())
    }

    static func kindsExcludedFromCommunityFeed(forYouRandomIsAvailable: Bool) -> [WMFContentGroupKind] {
        forYouRandomIsAvailable ? [.relatedPages, .random] : [.relatedPages]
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
