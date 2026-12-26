#import <WMF/MWKLanguageFilter.h>
#import <WMF/WMFPreferredLanguageInfoProvider.h>
#import <UIKit/UIKit.h>
@class NSManagedObjectContext;
@class MWKLanguageLink;

NS_ASSUME_NONNULL_BEGIN

extern NSString *const WMFPreferredLanguagesDidChangeNotification;

extern NSString *const WMFAppLanguageDidChangeNotification;

// User info keys for WMFPreferredLanguagesDidChangeNotification
extern NSString *const WMFPreferredLanguagesLastChangedLanguageKey; // An MWKLanguageLink instance
extern NSString *const WMFPreferredLanguagesChangeTypeKey;          // An NSNumber containing a WMFPreferredLanguagesChangeType value

typedef NS_ENUM(NSInteger, WMFPreferredLanguagesChangeType) {
    WMFPreferredLanguagesChangeTypeAdd = 1,
    WMFPreferredLanguagesChangeTypeRemove,
    WMFPreferredLanguagesChangeTypeReorder
};

@interface MWKLanguageLinkController : NSObject <MWKLanguageFilterDataSource, WMFPreferredLanguageInfoProvider>

/// Initializes `MWKLanguageLinkController` with the `NSManagedObjectContext` used for storage
- (instancetype)initWithManagedObjectContext:(NSManagedObjectContext *)moc;

/**
 * Returns all languages of the receiver, sorted by name, minus unsupported languages.
 */
@property (readonly, copy, nonatomic) NSArray<MWKLanguageLink *> *allLanguages;

/// The languages of the closed Wikipedias. They are not in @c allLanguages, and the user cannot add them.
/// A language of this list can be in @c preferredLanguages when the user saved it before.
@property (readonly, copy, nonatomic) NSArray<MWKLanguageLink *> *closedLanguages;

/**
 * Returns the user's 1st preferred language - used as the "App Language".
 */
@property (readonly, copy, nonatomic, nullable) MWKLanguageLink *appLanguage;

/**
 * Returns the user's preferred languages.
 */
@property (readonly, copy, nonatomic) NSArray<MWKLanguageLink *> *preferredLanguages;

/**
 * Returns the user's preferred site URLs.
 */
@property (readonly, copy, nonatomic) NSArray<NSURL *> *preferredSiteURLs;

/**
 * All the languages in the receiver minus @c preferredLanguages.
 */
@property (readonly, copy, nonatomic) NSArray<MWKLanguageLink *> *otherLanguages;

/**
 *  Uniquely appends a new preferred language. The new language will be the last preferred language.
 *
 *  @param language the language to append
 */
- (void)appendPreferredLanguage:(MWKLanguageLink *)language;

/**
 *  Reorders a preferred language to the index given. The language must already exist in a user's preferred languages
 *
 *  @param language the language to reorder
 *  @param newIndex the new index of the langage
 */
- (void)reorderPreferredLanguage:(MWKLanguageLink *)language toIndex:(NSInteger)newIndex;

/**
 *  Removes a preferred language.
 *
 *  @param language the language to remove
 */
- (void)removePreferredLanguage:(MWKLanguageLink *)language;

/**
 *  Given a language code, return the preferred language variant code if the language supports variants.
 *  Returns nil for languages without variants.
 *  This first looks for the preferred variant in the receiver's preferredLanguages.
 *  If none is found, for the preferred variant based on the OS language settings.
 *  If none is found, uses a default language variant for that language.
 *  Returns nil for a nil language code.
 *  @param languageCode the language code to find the language variant code for
 *  @return The preferred language variant code for if the language supports variants
 */
- (nullable NSString *)preferredLanguageVariantCodeForLanguageCode:(nullable NSString *)languageCode;

/**
 *  Given an ISO language code, returns the correct Wikipedia language code for use in the app.
 *
 *  Used when creating article language links to use the correct Wikipedia language code for
 *  use within the app when the returned ISO language code is different.
 *
 *  For example, the language links service returns 'nb' as the language code for Norwegian.
 *  Within the app and in querying Norwegian Wikipedia, the code 'no' should be used.
 *
 *  For languages with an altISOCode value, returns the languageCode for the corresopnding altISOCode.
 *  For all other values returns the same value passed in without validating if it is a valid ISO language code.
 *  Returns nil for a nil ISO language code.
 *  @param isoLanguageCode an ISO language code
 *  @return The Wikipedia languageCode for the ISO language code. Usually the same value except for languages with an altISOCode.
 */
+ (nullable NSString *)languageCodeForISOLanguageCode:(nullable NSString *)isoLanguageCode;

+ (void)migratePreferredLanguagesToManagedObjectContext:(NSManagedObjectContext *)moc;

/// The expected dictionary uses language codes as the key with the value being the desired language variant code for that language.
- (void)migratePreferredLanguagesToLanguageVariants:(NSDictionary<NSString *, NSString *> *)languageMapping inManagedObjectContext:(NSManagedObjectContext *)moc;

/// Removes duplicate language codes from the saved preferred language codes. If there are duplicate codes, all duplicate codes after the first found are removed.
/// If the number of codes changes after uniquing, saves the new array of codes.
/// Although generally useful, this is added specifically to address the case of duplicate codes for Norwegian being introduced. https://phabricator.wikimedia.org/T281378
- (void)migrateToUniquedPreferredLanguagesInManagedObjectContext:(NSManagedObjectContext *)moc;

@end

/// This category is specific to processing MWKLanguageLink instances that represent articles
@interface MWKLanguageLinkController (ArticleLanguageLinkVariants)

/// Given an article URL and an array of language links for that article in different languages, this method does the following:
///
/// - If any of the provided article language links is of a language that supports variants, the single language element is replaced by an article language link for each language variant
///   e.g. If Chinese 'zh' is in the array, it will be replaced by article language links for Chinese, Simplified; Chinese, Traditional; Malaysian Simplified; etc.
///   This allows users to view the corresponding article in a particular variant.
///
/// - If the provided articleURL has a language variant, an article language link for the remaining language variants is appended to the returned array
///   e.g. If the displayed article is shown in Serbian, Cyrillic an article language link for the remaining variant for that language; Serbian, Latin; will be added to the array.
///   This allows users to choose to view the currently displayed article in a different variant of the same language.
- (NSArray<MWKLanguageLink *> *)articleLanguageLinksWithVariantsFromArticleURL:(NSURL *)articleURL articleLanguageLinks:(NSArray<MWKLanguageLink *> *)articleLanguageLinks;

@end

/// Methods to provide layout direction information for language codes.
@interface MWKLanguageLinkController (LayoutDirectionAdditions)

/// Returns whether the language represented by the @c contentLanguageCode displays right-to-left.
/// Returns NO if @c contentLanguageCode is nil.
+ (BOOL)isLanguageRTLForContentLanguageCode:(nullable NSString *)contentLanguageCode;

/// Returns either "rtl" or "ltr" depending whether the language represented by the @c contentLanguageCode displays right-to-left.
/// Returns "ltr" if @c contentLanguageCode is nil.
+ (NSString *)layoutDirectionForContentLanguageCode:(nullable NSString *)contentLanguageCode;

/// Returns the semantic content attribute to force appropriate text direction for the language represented by @c contentLanguageCode.
/// Returns UISemanticContentAttributeUnspecified if @c contentLanguageCode is nil.
+ (UISemanticContentAttribute)semanticContentAttributeForContentLanguageCode:(nullable NSString *)contentLanguageCode;

@end

NS_ASSUME_NONNULL_END
