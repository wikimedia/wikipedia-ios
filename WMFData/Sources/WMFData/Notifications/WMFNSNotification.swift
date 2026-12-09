import Foundation

/// Namespace for all NSNotification events used by WMFData
public enum WMFNSNotification {
    
    public static let articleTabDeleted = Notification.Name(WMFNotificationName.articleTabDeleted.rawValue)
    public static let articleTabItemDeleted = Notification.Name(WMFNotificationName.articleTabItemDeleted.rawValue)
    public static let coreDataStoreSetup = Notification.Name(WMFNotificationName.coreDataStoreSetup.rawValue)
    public static let sharedCacheStoreSetup = Notification.Name(WMFNotificationName.sharedCacheStoreSetup.rawValue)
    public static let whichCameFirstSessionDidUpdate = Notification.Name(WMFNotificationName.whichCameFirstSessionDidUpdate.rawValue)
    public static let enableHomePhase2DidChange = Notification.Name(WMFNotificationName.enableHomePhase2DidChange.rawValue)
    public static let communityModuleVisibilityDidChange = Notification.Name(WMFNotificationName.communityModuleVisibilityDidChange.rawValue)
    public static let forYouModuleVisibilityDidChange = Notification.Name(WMFNotificationName.forYouModuleVisibilityDidChange.rawValue)
    public static let forYouInterestsDidChange = Notification.Name(WMFNotificationName.forYouInterestsDidChange.rawValue)
    /// Posted when Places saves a new map location. The object is the new `WMFLocationCoordinate`.
    public static let placesLastLocationDidChange = Notification.Name(WMFNotificationName.placesLastLocationDidChange.rawValue)
    /// The article of the Random article module is cached, after a load of the cached For You feed went on without it. Posted on the main actor.
    public static let forYouRandomArticleDidLoad = Notification.Name(WMFNotificationName.forYouRandomArticleDidLoad.rawValue)
    public static let pageViewHistoryDidChange = Notification.Name(WMFNotificationName.pageViwHistoryDidChange.rawValue)
    public static let yearInReviewActivityTabBadgeNeedsUpdate = Notification.Name(WMFNotificationName.yirActivity2026.rawValue)
    /// Posted when a developer setting changes which Year in Review entry point shows.
    public static let yearInReviewEntryPointNeedsUpdate = Notification.Name(WMFNotificationName.yirEntryPointNeedsUpdate.rawValue)
    /// Posted after the local donation history is saved or deleted.
    public static let localDonationHistoryDidChange = Notification.Name(WMFNotificationName.localDonationHistoryDidChange.rawValue)
    /// The Discover onboarding card was answered or reset, or its gates changed, so the Saved tab badge needs an update.
    public static let discoverAnnouncementStateDidChange = Notification.Name(WMFNotificationName.discoverAnnouncementStateDidChange.rawValue)
    /// The Discover reading list was generated, opened or deleted, so the Saved tab entry card and badge need an update.
    public static let discoverListStateDidChange = Notification.Name(WMFNotificationName.discoverListStateDidChange.rawValue)
    public static let analyticsInspectorVisibilityDidChange = Notification.Name(WMFNotificationName.analyticsInspectorVisibilityDidChange.rawValue)

    /// User info keys for notifications
    public enum UserInfoKey {
        public static let articleTabIdentifier = "articleTabIdentifier"
        public static let articleTabItemIdentifier = "articleTabIdentifier"
    }
}

/// Private enum to ensure unique notification names
private enum WMFNotificationName: String {
    case articleTabDeleted = "WMFDataArticleTabDeleted"
    case articleTabItemDeleted = "WMFDataArticleTabItemDeleted"
    case coreDataStoreSetup = "WMFDataCoreDataStoreSetup"
    case sharedCacheStoreSetup = "WMFDataSharedCacheStoreSetup"
    case whichCameFirstSessionDidUpdate = "WMFDataWhichCameFirstSessionDidUpdate"
    case enableHomePhase2DidChange = "WMFDataEnableHomePhase2DidChange"
    case communityModuleVisibilityDidChange = "WMFDataCommunityModuleVisibilityDidChange"
    case forYouModuleVisibilityDidChange = "WMFDataForYouModuleVisibilityDidChange"
    case forYouInterestsDidChange = "WMFDataForYouInterestsDidChange"
    case placesLastLocationDidChange = "WMFDataPlacesLastLocationDidChange"
    case forYouRandomArticleDidLoad = "WMFDataForYouRandomArticleDidLoad"
    case pageViwHistoryDidChange = "WMFPageViewHistoryDidChange"
    case yirActivity2026 = "WMFYearInReviewActivityTabBadgeNeedsUpdate"
    case yirEntryPointNeedsUpdate = "WMFYearInReviewEntryPointNeedsUpdate"
    case localDonationHistoryDidChange = "WMFDataLocalDonationHistoryDidChange"
    case discoverAnnouncementStateDidChange = "WMFDataDiscoverAnnouncementStateDidChange"
    case discoverListStateDidChange = "WMFDataDiscoverListStateDidChange"
    case analyticsInspectorVisibilityDidChange = "WMFDataAnalyticsInspectorVisibilityDidChange"
}
