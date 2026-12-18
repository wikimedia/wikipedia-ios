import Foundation

public struct WMFFeatureConfigResponse: Codable, Sendable {
    
    public struct Common: Codable, Sendable {
        public let yir: [YearInReview]
        
        public struct YearInReview: Codable, Sendable {
            
            public struct TopReadPercentage: Codable, Sendable {
                public let identifier: String
                public let min: Int
                public let max: Int?
            }
            
            public let year: Int
            public let activeStartDateString: String
            public let activeEndDateString: String
            public let dataStartDateString: String
            public let dataEndDateString: String
            /// The period for the edit slides. Not in the 2025 config, so it is optional. A `var` with a
            /// default, so the memberwise init does not need it.
            public var contribStartDateString: String? = nil
            public var contribEndDateString: String? = nil
            public let languages: Int
            public let articles: Int
            public let savedArticlesApps: Int
            /// Not in the 2025 config, so it is optional. The config key is `editors`, the same key Android reads.
            public let volunteerEditors: Int?
            public let viewsApps: Int
            public let editsApps: Int
            public let editsPerMinute: Int
            public let averageArticlesReadPerYear: Int
            public let edits: Int
            public let editsEN: Int
            public let hoursReadEN: Int
            public let yearsReadEN: Int
            public let topReadEN: [String]
            public let topReadPercentages: [TopReadPercentage]
            public let bytesAddedEN: Int
            public let hideCountryCodes: [String]
            public let hideDonateCountryCodes: [String]
            
            enum CodingKeys: String, CodingKey {
                case year
                case activeStartDateString = "activeStartDate"
                case activeEndDateString = "activeEndDate"
                case dataStartDateString = "dataStartDate"
                case dataEndDateString = "dataEndDate"
                case contribStartDateString = "contribStartDate"
                case contribEndDateString = "contribEndDate"
                case languages
                case articles
                case savedArticlesApps
                case volunteerEditors = "editors"
                case viewsApps
                case editsApps
                case editsPerMinute
                case averageArticlesReadPerYear
                case edits
                case editsEN
                case hoursReadEN
                case yearsReadEN
                case topReadEN
                case topReadPercentages
                case bytesAddedEN
                case hideCountryCodes
                case hideDonateCountryCodes
            }

            var activeStartDate: Date? {
                let dateFormatter = DateFormatter.mediaWikiAPIDateFormatter
                return dateFormatter.date(from: activeStartDateString)
            }
            
            var activeEndDate: Date? {
                let dateFormatter = DateFormatter.mediaWikiAPIDateFormatter
                return dateFormatter.date(from: activeEndDateString)
            }
            
            var dataStartDate: Date? {
                let dateFormatter = DateFormatter.mediaWikiAPIDateFormatter
                return dateFormatter.date(from: dataStartDateString)
            }
            
            var dataEndDate: Date? {
                let dateFormatter = DateFormatter.mediaWikiAPIDateFormatter
                return dateFormatter.date(from: dataEndDateString)
            }

            var contribStartDate: Date? {
                contribStartDateString.flatMap { DateFormatter.mediaWikiAPIDateFormatter.date(from: $0) }
            }

            var contribEndDate: Date? {
                contribEndDateString.flatMap { DateFormatter.mediaWikiAPIDateFormatter.date(from: $0) }
            }
            
            func isActive(for date: Date) -> Bool {

                guard let activeStartDate = activeStartDate, let activeEndDate = activeEndDate else {
                    return false
                }

                // While the developer settings flag for this config's year is on, skip only the start
                // date, so testers see the feature before launch. The end date still applies. Each
                // year has its own flag so that an old flag cannot force a new config active. The
                // 2025 force flag went with the 2025 UI, so only 2026 has one.
                if year == 2026, WMFDeveloperSettingsDataController.shared.forceYiREntryPoint2026 {
                    return date <= activeEndDate
                }

                return date >= activeStartDate && date <= activeEndDate
            }

            /// The "top X%" of readers globally that `readCount` puts the reader in, for example `50`
            /// or `0.01`. The value comes from the `topReadPercentages` buckets. It is `nil` when the
            /// count is not in a bucket, thus below the 50th percentile.
            public func topReadPercentage(forReadCount readCount: Int) -> Double? {
                let bucket = topReadPercentages.first { bucket in
                    readCount >= bucket.min && readCount <= (bucket.max ?? .max)
                }
                return bucket.flatMap { Double($0.identifier) }
            }
        }
        
        public func yir(year: Int) -> YearInReview? {
            return yir.first { $0.year == year }
        }
        
        public init(yir: [YearInReview]) {
            self.yir = yir
        }

        // Each key belongs to a group of app versions. Apps up to 2026.11.24 read `yir` or `yirv2`,
        // and cannot read `iosv1.yirMinAppVersion`. This app reads only `yirv3`, so the remote
        // config can turn off Year in Review for the older apps and keep it for this one.
        enum CodingKeys: String, CodingKey {
            case yir = "yirv3"
        }

        // A config without `yirv3`, such as the test wiki config, must still decode, because the
        // other features read the same response.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            yir = try container.decodeIfPresent([YearInReview].self, forKey: .yir) ?? []
        }
    }
    
    public struct IOS: Codable, Sendable {
        public let hCaptcha: HCaptcha?
        public let visualEditorEnabled: Bool?
        public let semanticSearchLanguages: [String]
        public let semanticSearchEnabled: Bool?
        /// Turns the Discover experiment on. Nil keeps the experiment off.
        public let discoverExperimentEnabled: Bool?
        /// The share of readers in the Discover experiment's control group, 0 to 100. Nil keeps
        /// the app default.
        public let discoverExperimentControlPercentage: Int?
        /// Lets new readers into the donation reminder experiment. Nil keeps new readers out.
        /// Readers who are already in the experiment continue.
        public let donationReminderExperimentEnabled: Bool?
        /// The lowest build number (CFBundleVersion) of the App Store app that shows Year in Review.
        /// Android reads the same key from `androidv1`.
        public let yirMinAppVersion: Int?
        /// The settings of the semantic search interleaved experiment. Nil keeps the experiment off.
        public let semanticSearchInterleaved: SemanticSearchInterleaved?
        public let wikiComics: WMFComicsConfig?

        /// A key that the config does not have gets the value that keeps the experiment off or the
        /// number that the app used before the remote config.
        public struct SemanticSearchInterleaved: Codable, Sendable, Equatable {
            /// The kill switch. Off returns every reader to lexical search and keeps their arm.
            public let enabled: Bool
            /// The language codes of the wikis that take part.
            public let languages: [String]
            /// How many results the list shows. Each request asks for the same number.
            public let listLength: Int
            /// How long the search waits after the last keystroke, for readers who see the interleaved list.
            public let debounceMillis: Int
            /// How long the semantic request can take before the reader gets the lexical list.
            public let timeoutMillis: Int
            /// The share of installs in the experiment, 0 to 1. It only goes up.
            public let enrollmentPercentage: Double
            /// The version of these settings. The events report it. 0 means the app defaults.
            public let generation: Int

            public init(
                enabled: Bool = false,
                languages: [String] = [],
                listLength: Int = 10,
                debounceMillis: Int = 500,
                timeoutMillis: Int = 5000,
                enrollmentPercentage: Double = 0,
                generation: Int = 0
            ) {
                self.enabled = enabled
                self.languages = languages
                self.listLength = listLength
                self.debounceMillis = debounceMillis
                self.timeoutMillis = timeoutMillis
                self.enrollmentPercentage = enrollmentPercentage
                self.generation = generation
            }

            public init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                let defaults = SemanticSearchInterleaved()
                enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? defaults.enabled
                languages = try container.decodeIfPresent([String].self, forKey: .languages) ?? defaults.languages
                listLength = try container.decodeIfPresent(Int.self, forKey: .listLength) ?? defaults.listLength
                debounceMillis = try container.decodeIfPresent(Int.self, forKey: .debounceMillis) ?? defaults.debounceMillis
                timeoutMillis = try container.decodeIfPresent(Int.self, forKey: .timeoutMillis) ?? defaults.timeoutMillis
                enrollmentPercentage = try container.decodeIfPresent(Double.self, forKey: .enrollmentPercentage) ?? defaults.enrollmentPercentage
                generation = try container.decodeIfPresent(Int.self, forKey: .generation) ?? defaults.generation
            }
        }
        
        public struct HCaptcha: Codable, Sendable {
            public let baseURL: String
            public let jsSrc: String
            public let endpoint: String
            public let assethost: String
            public let imghost: String
            public let reportapi: String
            public let sentry: Bool
            public let apiKey: String
            public let editApiKey: String?
        }

        public init(
            hCaptcha: HCaptcha?,
            visualEditorEnabled: Bool? = nil,
            semanticSearchLanguages: [String] = [],
            semanticSearchEnabled: Bool? = nil,
            discoverExperimentEnabled: Bool? = nil,
            discoverExperimentControlPercentage: Int? = nil,
            donationReminderExperimentEnabled: Bool? = nil,
            yirMinAppVersion: Int? = nil,
            semanticSearchInterleaved: SemanticSearchInterleaved? = nil,
            wikiComics: WMFComicsConfig? = nil
        ) {
            self.hCaptcha = hCaptcha
            self.visualEditorEnabled = visualEditorEnabled
            self.semanticSearchLanguages = semanticSearchLanguages
            self.semanticSearchEnabled = semanticSearchEnabled
            self.discoverExperimentEnabled = discoverExperimentEnabled
            self.discoverExperimentControlPercentage = discoverExperimentControlPercentage
            self.donationReminderExperimentEnabled = donationReminderExperimentEnabled
            self.yirMinAppVersion = yirMinAppVersion
            self.semanticSearchInterleaved = semanticSearchInterleaved
            self.wikiComics = wikiComics
        }

        private enum CodingKeys: String, CodingKey {
            case hCaptcha
            case visualEditorEnabled
            case semanticSearchLanguages = "semanticSearchLanguagesv2"
            case semanticSearchEnabled = "semanticSearchEnabledv2"
            case discoverExperimentEnabled
            case discoverExperimentControlPercentage
            case donationReminderExperimentEnabled
            case yirMinAppVersion
            case semanticSearchInterleaved = "semanticSearchv3"
            case wikiComics
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            hCaptcha = try container.decodeIfPresent(HCaptcha.self, forKey: .hCaptcha)
            visualEditorEnabled = try container.decodeIfPresent(Bool.self, forKey: .visualEditorEnabled)
            semanticSearchLanguages = try container.decodeIfPresent([String].self, forKey: .semanticSearchLanguages) ?? []
            semanticSearchEnabled = try container.decodeIfPresent(Bool.self, forKey: .semanticSearchEnabled)
            discoverExperimentEnabled = try container.decodeIfPresent(Bool.self, forKey: .discoverExperimentEnabled)
            discoverExperimentControlPercentage = try container.decodeIfPresent(Int.self, forKey: .discoverExperimentControlPercentage)
            donationReminderExperimentEnabled = try container.decodeIfPresent(Bool.self, forKey: .donationReminderExperimentEnabled)
            yirMinAppVersion = try container.decodeIfPresent(Int.self, forKey: .yirMinAppVersion)
            // A wrong type in this object must not break the other settings. It only keeps the experiment off.
            semanticSearchInterleaved = try? container.decodeIfPresent(SemanticSearchInterleaved.self, forKey: .semanticSearchInterleaved)
            // Same for the comic: content that does not parse only hides the comic.
            wikiComics = try? container.decodeIfPresent(WMFComicsConfig.self, forKey: .wikiComics)
        }
    }
    
    public let common: Common
    public let ios: IOS
    var cachedDate: Date?
    /// The time the server gave in the `Date` header of the response, so that features that open on a
    /// date do not depend on the device clock. Nil when the response had no usable header.
    public internal(set) var serverDate: Date?
    
    enum CodingKeys: String, CodingKey {
        case common = "commonv1"
        case ios = "iosv1"
        case cachedDate
        case serverDate
    }
    
    public init(common: WMFFeatureConfigResponse.Common, ios: WMFFeatureConfigResponse.IOS, cachedDate: Date? = nil, serverDate: Date? = nil) {
        self.common = common
        self.ios = ios
        self.cachedDate = cachedDate
        self.serverDate = serverDate
    }
    
    /// The server's time at `now`. The server date is from when the config was fetched, so the time
    /// since then, which the device measures, is added. Nil without a server date.
    func estimatedServerDate(now: Date) -> Date? {
        guard let serverDate else {
            return nil
        }
        guard let cachedDate else {
            return serverDate
        }
        return serverDate.addingTimeInterval(max(0, now.timeIntervalSince(cachedDate)))
    }
}
