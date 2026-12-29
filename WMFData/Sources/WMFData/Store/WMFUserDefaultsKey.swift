public enum WMFUserDefaultsKey: String {
    case watchlistFilterSettings = "watchlist-filter-settings"
    case imageRecommendationsOnboarding = "image-recommendations-onboarding"
    case developerSettingsEnableDeveloperMode = "dev-enable-developer-mode"
    case developerSettingsDoNotPostImageRecommendationsEdit = "dev-settings-do-not-post-image-rec-edit"
    case developerSettingsSendAnalyticsToWMFLabs = "dev-settings-send-analytics-to-wmflabs"
    case developerSettingsArticleTab = "dev-settings-article-tab"
    case developerSettingsForceMaxArticleTabsTo5 = "dev-settings-article-tab-max-5"
    case developerSettingsEnableHomePhase2 = "dev-settings-enable-home-phase-2"
    case developerSettingsShowAnalyticsInspector = "dev-settings-show-analytics-inspector"
    case hasLocallySavedDonations = "donate-history-has-locally-saved-donations"

    // Year in Review: shared across years.
    // The opt-out toggle is deliberately NOT year scoped — a user who turned Year in Review off in
    // 2025 stays opted out in 2026 rather than being silently opted back in.
    case yearInReviewSettingsIsEnabled = "year-in-review-settings-is-enabled-v3"

    // Year in Review 2025 (kept so 2025 state is never lost; no longer read by the 2026 feature)
    case seenYearInReviewFeatureAnnouncement = "year-in-review-feature-announcement-v3"
    case yearInReviewSurveyPresented = "year-in-review-survey-presented-v3"
    case seenYearInReviewIntroSlide = "seen-year-in-review-intro-slide-v3"
    case tappedYIR = "tapped-yir"
    case yearInReviewNewIcon2025 = "year-in-review-new-icon-2025"
    case qualifiesForIcon2025 = "qualifies-for-icon-2025"

    // Year in Review 2026
    // Separate keys from 2025 so that anyone who saw the 2025 announcement, intro slide, survey or
    // profile badge is still eligible for the 2026 ones.
    case seenYearInReview2026FeatureAnnouncement = "year-in-review-feature-announcement-2026"
    case seenYearInReview2026IntroSlide = "seen-year-in-review-intro-slide-2026"
    case seenYearInReview2026SwipeOnboarding = "seen-year-in-review-swipe-onboarding-2026"
    case yearInReview2026SurveyPresented = "year-in-review-survey-presented-2026"
    case tappedYIR2026 = "tapped-yir-2026"

    // Year in Review 2026 dev settings
    case developerSettingsForceYiREntryPoint2026 = "dev-settings-force-yir-entry-point-2026"
    case developerSettingsForceYiR2026Announcement = "dev-settings-yir-announcement-2026"
    case yearInReview2026DeveloperTestingStateReset = "year-in-review-2026-developer-testing-state-reset"

    case bypassDonation = "bypass-donation"
    case forceEmailAuth = "force-email-auth"
    case articleTabRestoration = "article-tab-restoration"
    case articleTabsOverviewOpenedCount = "article-tabs-overview-opened-count"
    case articleTabsOverviewOpenedCountBandC = "article-tabs-overview-opened-count-b-and-c"
    case articleTabsDidTapOpenInNewTab = "article-tabs-did-tap-open-in-new-tab"
    case articleTabsDidShowSurvey = "article-tabs-did-show-survey"
    case articleTabsDidShowSurveyBandC = "article-tabs-did-show-survey-b-and-c"
    case userHasHiddenArticleSuggestionsTabs = "user-has-hidden-article-suggestions"
    case hasSeenActivityTab = "has-seen-activity-tab"
    case hasSeenActivityTabOnboarding = "has-seen-activity-tab-new-onboarding"
    case hasSeenActiviyTabSurvey = "has-seen-activity-tab-survey"
    case activityTabVisitCount = "activity-tab-visit-count"
    case activityTabIsTimeSpentReadingOn = "activity-tab-time-spent-reading"
    case activityTabIsReadingInsightsOn = "activity-tab-reading-insights"
    case activityTabIsEditingInsightsOn = "activity-tab-editing-insights"
    case activityTabIsTimelineOfBehaviorOn = "activity-tab-timeline-of-behavior"
    case didClampInflatedPageViewSeconds = "did-clamp-inflated-page-view-seconds"
    case autoSignTalkPageDiscussions = "auto-sign-talk-page-discussions"
    case didMigrateAutoSignTalkPageDiscussions = "did-migrate-auto-sign-talk-page-discussions"
    case showSearchLanguageBar = "show-search-language-bar"
    case openAppOnSearchTab = "open-app-on-search-tab"
    case isSubscribedToEchoNotifications = "is-subscribed-to-echo-notifications"
    case forceHCaptchaChallenge = "force-hcaptcha-challenge"
    case developerSettingsFundraisingOverriddenCurrentDate = "dev-settings-fundraising-overridden-current-date"
    case developerSettingsForceFundraisingCampaignBanner = "dev-settings-force-fundraising-campaign-banner"
    case developerSettingsUseTestWikiDonateConfigs = "dev-settings-use-test-wiki-donate-configs"
    case developerSettingsUseHardcodedPaymentMethods = "dev-settings-use-hardcoded-payment-methods"
    case developerSettingsForceDonationReminderExperimentAssignment = "dev-settings-force-donation-reminder-experiment-assignment"
    case developerSettingsBypassDonationReminderDailyLimit = "dev-settings-bypass-donation-reminder-daily-limit"
    case donationReminder = "donation-reminder"
    case donationReminderExperimentCurrency = "donation-reminder-experiment-currency"
    case donationReminderWrapUpCardSeen = "donation-reminder-wrap-up-card-seen"
    case donationReminderExperimentRound = "donation-reminder-experiment-round"
    case donationReminderGroupAssignedLogged = "donation-reminder-group-assigned-logged"

    case allowGestureZoomArticleWebview = "allow-gesture-zoom-article-webview"
    case alsoZoomLeadImageWithArticleWebview = "zoom-lead-image-with-article-webview"

    // Reading Challenge 2026 (feature removed, see WMFReadingChallengeCompletionDataController)
    case completedReadingChallenge2026 = "completed-reading-challenge-2026"
    case didRecoverReadingChallenge2026Completion = "did-recover-reading-challenge-2026-completion"

    // Games announcement
    case hasSeenGamesAnnouncement = "has-seen-games-announcement"
    case needsDailyGameFeedRefresh = "needs-daily-game-feed-refresh"

    // Logging
    case appInstallID = "wmf-app-install-id"
    case sessionID = "wmf-session-id"
    case eventLoggingDiagnostics = "event-logging-diagnostics"

    // App lifecycle. Written by the app in NSUserDefaults+WMFExtensions.swift as a plain Date.
    case appResignActiveDate = "WMFAppResignActiveDateKey"

    // Home feed: Community modules
    case homeFeedCommunityFeaturedArticleIsOn = "home-feed-community-featured-article-is-on"
    case homeFeedCommunityTopReadIsOn = "home-feed-community-top-read-is-on"
    case homeFeedCommunityInTheNewsIsOn = "home-feed-community-in-the-news-is-on"
    case homeFeedCommunityOnThisDayIsOn = "home-feed-community-on-this-day-is-on"
    case homeFeedCommunityPictureOfTheDayIsOn = "home-feed-community-picture-of-the-day-is-on"

    // Home feed: For You modules
    case homeFeedForYouBasedOnInterestsIsOn = "home-feed-for-you-based-on-interests-is-on"
    case homeFeedForYouBecauseYouReadIsOn = "home-feed-for-you-because-you-read-is-on"
    case homeFeedForYouContinueReadingIsOn = "home-feed-for-you-continue-reading-is-on"
    case homeFeedForYouPlacesOfInterestIsOn = "home-feed-for-you-places-of-interest-is-on"
    case homeFeedForYouRandomIsOn = "home-feed-for-you-random-is-on"
    /// The day the reader hid the Random article module from its menu. It comes back the next day.
    case homeFeedForYouRandomHiddenDate = "home-feed-for-you-random-hidden-date"
    case homeFeedForYouGamesIsOn = "home-feed-for-you-games-is-on"

    // Places: the center of the map after the last search, which the For You feed uses
    case placesLastLocation = "places-last-location"

    // Home feed: selected language
    case homeSelectedLanguage = "home-selected-language-code"

    // Home feed: initial content preference (community vs personalized)
    case homeFeedSeeFirst = "home-feed-see-first"

    // Home feed: interests
    case homeFeedInterestTopics = "home-feed-interest-topics"

    // Home feed: hidden cards (shared across Community and For You tabs)
    case homeFeedHiddenCardKeys = "home-feed-hidden-card-keys"
    case homeFeedSeenArticles = "home-feed-seen-articles"
    
    case randomWidgetDailyIndex = "random-widget-daily-index"
    case randomWidgetDailyDate = "random-widget-daily-date"

    // Onboarding: New app install event
    case didSendNewInstallOnboardingStartEvent = "did-send-new-install-onboarding-start-event"
    case hasSeenOneTimeOnboardingHome = "has-seen-one-time-home-onboarding"
    case hasSeenUpdatedHomeOnboarding = "has-seen-updated-home-onboarding"
    
    // Onboarding: For You swipe-up hint
    case hasSeenForYouSwipeOnboarding = "has-seen-for-you-swipe-onboarding"

    // Home feed: whether the reader used Home before they got the new For You modules (T444651)
    case homeFeedUsedHomeBeforeNewForYouModules = "home-feed-used-home-before-new-for-you-modules"

    // Visual editor journey
    case defaultEditMode = "default-edit-mode"
    case skipChooseEditorSheet = "skip-choose-editor-sheet"

    // Evergreen account creation prompt
    case evergreenAccountCreationState = "evergreen-account-creation-state"
    
    // yir 2026
    case tappedActivityTabYIR = "tapped-activity-tab-yir-2026"
    

    // Semantic search
    case developerSettingsEnableSemanticSearch = "dev-settings-enable-semantic-search"
    case developerSettingsForceSemanticSearchExperimentAssignment = "dev-settings-force-semantic-search-experiment-assignment"
    case developerSettingsForceYiRDataState = "dev-settings-force-yir-data-state"
    case developerSettingsForceYiRSlidesExperience = "dev-settings-force-yir-slides-experience"
    case semanticSearchEntryPointHidden = "semantic-search-entry-point-hidden"
    case semanticSearchEntryPointUsed = "semantic-search-entry-point-used"
    case semanticSearchExposureSent = "semantic-search-exposure-sent"

    // Semantic search interleaved (phase 2, experiment 2)
    case developerSettingsEnableSemanticSearchInterleaved = "dev-settings-enable-semantic-search-interleaved"
    case developerSettingsShowSemanticSearchInterleavedSourceBadge = "dev-settings-show-semantic-search-interleaved-source-badge"
    case developerSettingsForceSemanticSearchInterleavedExperimentAssignment = "dev-settings-force-semantic-search-interleaved-experiment-assignment"
    case developerSettingsAddSemanticSearchInterleavedTargetLanguageCode = "dev-settings-add-semantic-search-interleaved-target-language-code"
    case developerSettingsForceSemanticSearchInterleavedRetrievalScenario = "dev-settings-force-semantic-search-interleaved-retrieval-scenario"
    case semanticSearchInterleavedTurnedOff = "semantic-search-interleaved-turned-off"
    case semanticSearchInterleavedEnrollmentValue = "semantic-search-interleaved-enrollment-value"
    case semanticSearchInterleavedExposureSentCount = "semantic-search-interleaved-exposure-sent-count"

    // Local notifications
    case localNotificationsHandledDays = "local-notifications-handled-days"
    case developerSettingsEnableDailyTopReadNotifications = "dev-settings-enable-daily-top-read-notifications"

    // Reading list
    case readingListsSortOrder = "reading-lists-sort-order"

    // Discover
    case developerSettingsEnableDiscover = "dev-settings-enable-discover"
    case developerSettingsForceDiscoverExperimentAssignment = "dev-settings-force-discover-experiment-assignment"
    case discoverOnboardingAnnouncementDismissed = "discover-onboarding-announcement-dismissed"
    case discoverSettings = "discover-settings"
    case discoverLastGeneratedDate = "discover-last-generated-date"
    case discoverGeneratedListInputs = "discover-generated-list-inputs"
    case discoverSeedOffsets = "discover-seed-offsets"
    case discoverOnboardingToastShown = "discover-onboarding-toast-shown"
    case discoverHasUnseenList = "discover-has-unseen-list"
    case discoverExposureSent = "discover-exposure-sent"

    // New For You modules
    case developerSettingsEnableNewForYouModules = "dev-settings-enable-new-for-you-modules"

    // Year in Review end screen cards experiment
    case developerSettingsForceYiREndCardsExperimentAssignment = "dev-settings-force-yir-end-cards-experiment-assignment"
    case yirEndCardsExposureSent = "yir-end-cards-exposure-sent"

    // Comic
    case developerSettingsEnableComic = "dev-settings-enable-comic"
    case developerSettingsForceComicEntryPointIndicator = "dev-settings-force-comic-entry-point-indicator"
}
