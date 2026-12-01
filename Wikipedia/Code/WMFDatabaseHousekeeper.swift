import Foundation
import WMF

@objc class WMFDatabaseHousekeeper : NSObject {

    /// The maximum number of articles that one pass deletes.
    private static let articleDeletionLimit = 2000

    /// The number of managed objects that Core Data reads from the store at one time.
    private static let fetchBatchSize = 100

    /// Gets the keys of the articles that are in use. Call this on the main thread.
    @objc func articleKeysToPreserve(in dataStore: MWKDataStore, navigationStateController: NavigationStateController) -> Set<String> {
        assert(Thread.isMainThread, "Read the view context on the main thread.")

        let viewContext = dataStore.viewContext

        var keys = Set<String>()

        for object in viewContext.registeredObjects {
            guard let article = object as? WMFArticle, !article.isFault, let key = article.key else {
                continue
            }
            keys.insert(key)
        }

        if let preservedArticleKeys = navigationStateController.allPreservedArticleKeys(in: viewContext) {
            keys.formUnion(preservedArticleKeys)
        }

        return keys
    }

    /// An article that the first phase found, and that the second phase deletes.
    @objc(WMFArticleDeletionCandidate) final class ArticleDeletionCandidate: NSObject {
        let key: String
        let objectID: NSManagedObjectID

        init(key: String, objectID: NSManagedObjectID) {
            self.key = key
            self.objectID = objectID
        }
    }

    // Note: A cleanupLevel of high will attempt to do additional scrubbing in the case of vandalism.
    // The caller must own the queue of the context. Do not use the main queue view context.
    //
    // The first phase deletes the stale content groups and announcements, then returns the
    // articles that no group refers to. It deletes no article. The caller then reads the keys
    // of the articles in use again, because the user can open an article during this phase,
    // and gives them to `deleteArticles`.
    @discardableResult @objc func planHousekeeping(on moc: NSManagedObjectContext, excludedArticleKeys: Set<String>, cleanupLevel: WMFCleanupLevel) throws -> [ArticleDeletionCandidate] {

        if cleanupLevel == .high {
            moc.navigationState = nil
        }

        let candidates = try findStaleUnreferencedArticles(moc, excludedArticleKeys: excludedArticleKeys, cleanupLevel: cleanupLevel)

        try deleteAnnouncements(moc)

        return candidates
    }

    /// Deletes the candidates of the first phase, but not the articles in `excludedArticleKeys`.
    /// Returns the URLs of the deleted articles. The caller must own the queue of the context.
    @discardableResult @objc func deleteArticles(_ candidates: [ArticleDeletionCandidate], excludedArticleKeys: Set<String>, on moc: NSManagedObjectContext) throws -> [URL] {

        var urls: [URL] = []

        for candidate in candidates {
            guard !excludedArticleKeys.contains(candidate.key),
                  let article = try? moc.existingObject(with: candidate.objectID) as? WMFArticle else {
                continue
            }
            moc.delete(article)
            guard let url = article.url else {
                continue
            }
            urls.append(url)
        }

        if moc.hasChanges {
            try moc.save()
        }

        return urls
    }

    /// Does both phases on one context. The caller reads no new keys between them, thus use
    /// this only when no article can come on screen during the pass.
    @discardableResult @objc func performHousekeeping(on moc: NSManagedObjectContext, excludedArticleKeys: Set<String>, cleanupLevel: WMFCleanupLevel) throws -> [URL] {
        let candidates = try planHousekeeping(on: moc, excludedArticleKeys: excludedArticleKeys, cleanupLevel: cleanupLevel)
        let urls = try deleteArticles(candidates, excludedArticleKeys: excludedArticleKeys, on: moc)
        postDidCompleteNotification()
        return urls
    }
    
    /// Delete the announcement groups that earlier app versions saved. The app does not show announcements.
    private func deleteAnnouncements(_ moc: NSManagedObjectContext) throws {
        guard let announcementContentGroups = moc.orderedGroups(of: .announcement, with: nil) else {
            return
        }
        for announcementGroup in announcementContentGroups {
            moc.delete(announcementGroup)
        }

        if moc.hasChanges {
            try moc.save()
        }
    }

    private func findStaleUnreferencedArticles(_ moc: NSManagedObjectContext, excludedArticleKeys: Set<String>, cleanupLevel: WMFCleanupLevel = .low) throws -> [ArticleDeletionCandidate] {
        
        /**
 
        Find `WMFContentGroup`s more than WMFExploreFeedMaximumNumberOfDays days old.
 
        */
        
        let finalMaxDays = cleanupLevel == .high ? 0 : WMFExploreFeedMaximumNumberOfDays
        let today = Date() as NSDate
        guard let oldestFeedDateMidnightUTC = today.wmf_midnightUTCDateFromLocalDate(byAddingDays: 0 - finalMaxDays) else {
            assertionFailure("Calculating midnight UTC on the oldest feed date failed")
            return []
        }
        
        let allContentGroupFetchRequest = WMFContentGroup.fetchRequest()
        // Read all of the groups in batches. Each group can hold the only reference to an article.
        allContentGroupFetchRequest.fetchBatchSize = Self.fetchBatchSize
        
        let allContentGroups = try moc.fetch(allContentGroupFetchRequest)
        var referencedArticleKeys = Set<String>(minimumCapacity: allContentGroups.count * 5 + 1)
        referencedArticleKeys.formUnion(excludedArticleKeys)
        
        for group in allContentGroups {
            if cleanupLevel == .high && (group.midnightUTCDate?.compare(oldestFeedDateMidnightUTC) == .orderedAscending ||
                                  group.midnightUTCDate?.compare(oldestFeedDateMidnightUTC) == .orderedSame) {
                moc.delete(group)
                continue
            } else if group.midnightUTCDate?.compare(oldestFeedDateMidnightUTC) == .orderedAscending {
                moc.delete(group)
                continue
            }
            
            if let articleURLDatabaseKey = group.articleURL?.wmf_databaseKey {
                referencedArticleKeys.insert(articleURLDatabaseKey)
            }

            if let previewURL = group.contentPreview as? NSURL, let key = previewURL.wmf_databaseKey {
                referencedArticleKeys.insert(key)
            }
            
            guard let fullContent = group.fullContent else {
                continue
            }

            guard let content = fullContent.object as? [Any] else {
                if group.contentType != .dailyGame {
                    assertionFailure("Unknown Content Type")
                }
                continue
            }
            
            for obj in content {
                
                switch (group.contentType, obj) {
                    
                case (.URL, let url as NSURL):
                    guard let key = url.wmf_databaseKey else {
                        continue
                    }
                    referencedArticleKeys.insert(key)
                    
                case (.topReadPreview, let preview as WMFFeedTopReadArticlePreview):
                    guard let key = (preview.articleURL as NSURL).wmf_databaseKey else {
                        continue
                    }
                    referencedArticleKeys.insert(key)
                    
                case (.story, let story as WMFFeedNewsStory):
                    guard let articlePreviews = story.articlePreviews else {
                        continue
                    }
                    for preview in articlePreviews {
                        guard let key = (preview.articleURL as NSURL).wmf_databaseKey else {
                            continue
                        }
                        referencedArticleKeys.insert(key)
                    }
                    
                case (.URL, _),
                     (.topReadPreview, _),
                     (.story, _),
                     (.image, _),
                     (.notification, _),
                     (.announcement, _),
                     (.onThisDayEvent, _),
                     (.theme, _):
                    break
                    
                default:
                    assertionFailure("Unknown Content Type")
                }
            }
        }
      
        /** 
  
        Find WMFArticles that are cached previews only, and have no user-defined state.
 
            - A `viewedDate` of null indicates that the article was never viewed
            - A `savedDate` of null indicates that the article is not saved
            - A `placesSortOrder` of null indicates it is not currently visible on the Places map
            - Items with `isExcludedFromFeed == YES` need to stay in the database so that they will continue to be excluded from the feed
        */
        
        var candidates: [ArticleDeletionCandidate] = []

        // The high level deletes no articles. The earlier `isFault` test gave the same result.
        guard cleanupLevel != .high else {
            if moc.hasChanges {
                try moc.save()
            }
            return candidates
        }

        // Read only the key and the object ID of each candidate, and apply the limit after the referenced keys are removed.
        // A fetch limit on the managed objects can return only referenced articles, and then no pass deletes an article.
        let objectIDDescription = NSExpressionDescription()
        objectIDDescription.name = "objectID"
        objectIDDescription.expression = NSExpression.expressionForEvaluatedObject()
        objectIDDescription.expressionResultType = .objectIDAttributeType

        let candidatesFetchRequest = NSFetchRequest<NSDictionary>(entityName: "WMFArticle")
        // savedDate == NULL && isDownloaded == YES will be picked up by SavedArticlesFetcher for deletion
        candidatesFetchRequest.predicate = NSPredicate(format: "viewedDate == NULL && savedDate == NULL && isDownloaded == NO && placesSortOrder == 0 && isExcludedFromFeed == NO")
        candidatesFetchRequest.resultType = .dictionaryResultType
        candidatesFetchRequest.propertiesToFetch = ["key", objectIDDescription]

        for row in try moc.fetch(candidatesFetchRequest) {
            guard let key = row["key"] as? String, !referencedArticleKeys.contains(key),
                  let objectID = row["objectID"] as? NSManagedObjectID else {
                continue
            }
            candidates.append(ArticleDeletionCandidate(key: key, objectID: objectID))
            if candidates.count >= Self.articleDeletionLimit {
                break
            }
        }

        // Save the content group deletions now. The second phase deletes the articles.
        if moc.hasChanges {
            try moc.save()
        }

        return candidates
    }

    /// Tells the observers that a pass ended. A pass that deletes only content groups also
    /// changes the feed, thus every pass must send this.
    @objc func postDidCompleteNotification() {
        // The observers change the UI, therefore send the notification on the main actor.
        Task { @MainActor in
            NotificationCenter.default.post(name: .databaseHousekeeperDidComplete, object: nil)
        }
    }
}
