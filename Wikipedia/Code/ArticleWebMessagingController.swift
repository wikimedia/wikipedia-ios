import Foundation
import CocoaLumberjackSwift
import WMFData

protocol ArticleWebMessageHandling: AnyObject {
    func didReceive(action: ArticleWebMessagingController.Action)
}

class ArticleWebMessagingController: NSObject {

    fileprivate weak var webView: WKWebView?
    weak var delegate: ArticleWebMessageHandling?

    private let bodyActionKey = "action"
    private let bodyDataKey = "data"

    var parameters: PageContentService.Setup.Parameters?
    var contentController: WKUserContentController?

    func setup(with webView: WKWebView, languageCode: String, theme: Theme, layoutMargins: UIEdgeInsets, leadImageHeight: CGFloat = 0, areTablesInitiallyExpanded: Bool = false, textSizeAdjustment: Int? = nil, userGroups: [String] = []) {
        let margins = getPageContentServiceMargins(from: layoutMargins)
        let textSizeAdjustment =  textSizeAdjustment ?? UserDefaults.standard.wmf_articleFontSizeMultiplier() as? Int ?? 100
        let parameters = PageContentService.Setup.Parameters(theme: theme.webName.lowercased(), dimImages: theme.isDimmed, margins: margins, leadImageHeight: "\(leadImageHeight)px", areTablesInitiallyExpanded: areTablesInitiallyExpanded, textSizeAdjustmentPercentage: "\(textSizeAdjustment)%", userGroups: userGroups)
        self.parameters = parameters
        self.webView = webView
        let contentController = webView.configuration.userContentController
        contentController.add(self, name: PageContentService.messageHandlerName)
        self.contentController = contentController
        do {
            try updateUserScripts(on: contentController, with: parameters)
        } catch let error {
            Task { @MainActor in
                WMFToastManager.sharedInstance.showErrorAlert(error as NSError, sticky: true, dismissPreviousToasts: false)
            }
        }
    }

    func removeScriptMessageHandler() {
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: PageContentService.messageHandlerName)
    }

    /// Update the scripts that run on page load. Utilize this when any parameters change.
    func updateUserScripts(on contentController: WKUserContentController, with parameters: PageContentService.Setup.Parameters) throws {
        let pcsSetup = try PageContentService.SetupScript(parameters)
        // Unfortunately we can only remove all and re-add all
        // it doesn't appear there's any way to just replace the script we need to update
        contentController.removeAllUserScripts()
        contentController.addUserScript(pcsSetup)
        let propertiesScript = PageContentService.PropertiesScript()
        contentController.addUserScript(propertiesScript)
        let utilitiesScript = PageContentService.UtilitiesScript()
        contentController.addUserScript(utilitiesScript)

        let styleScript = PageContentService.StyleScript()
        contentController.addUserScript(styleScript)

#if TEST || UITEST
        if UserDefaults.standard.string(forKey: "WMFTestHTTPClientProfile") != nil {
            let uiTestAccessibilityScript = PageContentService.UITestAccessibilityScript()
            contentController.addUserScript(uiTestAccessibilityScript)
        }
#endif
    }

    func addFooter(articleURL: URL, restAPIBaseURL: URL, menuItems: [PageContentService.Footer.Menu.Item], lastModified: Date?) {
        guard let title = articleURL.percentEncodedPageTitleForPathComponents else {
            return
        }
        var editedDaysAgo: Int?
        if let lastModified = lastModified {
            editedDaysAgo = NSCalendar.wmf_gregorian().wmf_days(from: lastModified, to: Date())
        }
        let menu = PageContentService.Footer.Menu(items: menuItems, editedDaysAgo: editedDaysAgo)
        let readMore = PageContentService.Footer.ReadMore(itemCount: 3, apiBaseURL: restAPIBaseURL.absoluteString, langCode: articleURL.wmf_legacyLanguageVariantCode)
        let parameters = PageContentService.Footer.Parameters(title: title, menu: menu, readMore: readMore)
        guard let parametersJS = try? PageContentService.getJavascriptFor(parameters) else {
            return
        }
        webView?.evaluateJavaScript("pcs.c1.Footer.add(\(parametersJS))", completionHandler: { (result, error) in
            if let error = error {
                DDLogWarn("Error adding footer: \(error)")
            }
        })
    }

    // MARK: - Adjustable state

    // MARK: PCS

    /// Update the pageSetupSettings so that they are correct on reload
    /// Without updating these after changing settings like theme, text size, etc, the page will revert to the original settings on reload
    func updateSetupParameters() {
        guard let parameters = parameters, let contentController = contentController else {
            return
        }
        try? updateUserScripts(on: contentController, with: parameters)
    }

    func updateTheme(_ theme: Theme) {
        let webTheme = theme.webName.lowercased()
        let js = """
            pcs.c1.Page.setTheme(pcs.c1.Themes.\(theme.webName.uppercased()));
            pcs.c1.Page.setDimImages(\(theme.isDimmed));
            """
        webView?.evaluateJavaScript(js)
        parameters?.theme = webTheme
        parameters?.dimImages = theme.isDimmed
        updateSetupParameters()
    }

    func updateDarkModeMainPageIfNeeded(articleURL: URL, theme: Theme) {
        guard let title = articleURL.wmf_title, let language = articleURL.wmf_languageCode else {
            return
        }

        if WikipediaURLTranslations.isMainpageTitle(title, in: language) {
            let js: String
            if theme.isDark {
                js = "document.documentElement.classList.add('skin-theme-clientpref-night');"
            } else {
                js = "document.documentElement.classList.remove('skin-theme-clientpref-night');"
            }

            webView?.evaluateJavaScript(js) { result, error in
                if let error = error {
                    DDLogError("Error toggling class for night mode on main page: \(error)")
                }
            }
        }
    }

    func getPageContentServiceMargins(from insets: UIEdgeInsets, leadImageHeight: CGFloat = 0) -> PageContentService.Setup.Parameters.Margins {
        return PageContentService.Setup.Parameters.Margins(top: "\(insets.top + leadImageHeight)px", bottom: "\(insets.bottom)px")
    }

    func updateMargins(with layoutMargins: UIEdgeInsets, leadImageHeight: CGFloat) {
        let margins = getPageContentServiceMargins(from: layoutMargins, leadImageHeight: leadImageHeight)
        guard let marginsJSON = try? PageContentService.getJavascriptFor(margins) else {
            return
        }
        webView?.evaluateJavaScript("pcs.c1.Page.setMargins(\(marginsJSON))")
        parameters?.margins = margins
        updateSetupParameters()
    }

    func updateTextSizeAdjustmentPercentage(_ percentage: Int) {
        let percentage = "\(percentage)%"
        let js = "pcs.c1.Page.setTextSizeAdjustmentPercentage('\(percentage)')"
        webView?.evaluateJavaScript(js)
        parameters?.textSizeAdjustmentPercentage = percentage
        updateSetupParameters()
    }

    enum ScrollToAnchorPreparationError: Error, Equatable {
        /// The page has no element with the anchor as id. A retry can not find it.
        case anchorNotFound
        /// The page is still parsing. A retry can find the anchor.
        case pageIsLoading
    }

    /// The function body of `prepareForScroll(to:highlight:completion:)`, with `anchor` and
    /// `highlight` as arguments. The Page Content Service does nothing when the page has no
    /// element with the anchor as id, so the script checks for the element first. It looks the id
    /// up as it is and encoded like `HTMLUtilities.encodeUnsafeId` of the Page Content Service.
    static let prepareForScrollToAnchorScript = """
        const encodeUnsafeId = (id) => id.replace(/['\\\\%\\n\\r\\u2028\\u2029]/g, (character) => character === "'" ? '%27' : encodeURIComponent(character))
        const element = document.getElementById(anchor) || document.getElementById(encodeUnsafeId(anchor))
        if (!element) { return document.readyState === 'loading' ? 'loading' : 'notFound' }
        pcs.c1.Page.prepareForScrollToAnchor(anchor, { highlight: highlight })
        return 'found'
        """

    /// Asks the Page Content Service to send the `scroll_to_anchor` message for the anchor. Fails
    /// with `ScrollToAnchorPreparationError.anchorNotFound` when the page has no such element.
    func prepareForScroll(to anchor: String, highlight: Bool, completion: @escaping (Result<Void, Error>) -> Void) {
        guard let webView = webView else {
            completion(.failure(RequestError.invalidParameters))
            return
        }
        let arguments: [String: Any] = ["anchor": anchor, "highlight": highlight]
        webView.callAsyncJavaScript(Self.prepareForScrollToAnchorScript, arguments: arguments, in: nil, in: .page) { result in
            let preparationResult = Self.scrollToAnchorPreparationResult(of: result)
            if case .failure(let error) = preparationResult {
                DDLogWarn("Error attempting to scroll to anchor: \(anchor) \(error)")
            }
            completion(preparationResult)
        }
    }

    /// Maps the value that `prepareForScrollToAnchorScript` returns to the result of the preparation.
    static func scrollToAnchorPreparationResult(of result: Result<Any, Error>) -> Result<Void, Error> {
        switch result {
        case .failure(let error):
            return .failure(error)
        case .success(let value):
            switch value as? String {
            case "found":
                return .success(())
            case "notFound":
                return .failure(ScrollToAnchorPreparationError.anchorNotFound)
            default:
                return .failure(ScrollToAnchorPreparationError.pageIsLoading)
            }
        }
    }

    enum PassageHighlightResult {
        /// A passage is highlighted. The rect is relative to the web view, like the rect of `scroll_to_anchor`.
        case highlighted(CGRect)
        /// None of the passages is in the article.
        case notFound
        /// The page script has no `pcs.c1.Highlight`, e.g. an article saved before it was deployed.
        case unavailable
    }

    /// Highlights the first of `passages` found inside the section of `anchor`, or in the whole
    /// article when the section does not have any of them, with `pcs.c1.Highlight`. Expands the
    /// collapsed section or table that contains it. Only one passage is highlighted at a time.
    func highlightPassage(_ passages: [String], anchor: String?, completion: @escaping (PassageHighlightResult) -> Void) {
        guard let webView else {
            completion(.unavailable)
            return
        }

        let script = """
            const highlight = window.pcs && window.pcs.c1 && window.pcs.c1.Highlight
            if (!highlight) { return null }
            for (const section of (anchor ? [anchor, null] : [null])) {
                for (const passage of passages) {
                    const result = highlight.jumpToHighlightOrSection(passage, section)
                    if (result && result.type === 'highlight') { return { found: true, rect: result.rect } }
                }
            }
            highlight.clearHighlight()
            return { found: false }
            """
        let arguments: [String: Any] = ["passages": passages, "anchor": anchor ?? NSNull()]
        webView.callAsyncJavaScript(script, arguments: arguments, in: nil, in: .page) { result in
            switch result {
            case .failure(let error):
                DDLogWarn("Error highlighting passages: \(error)")
                completion(.unavailable)
            case .success(let value):
                guard let dictionary = value as? [String: Any] else {
                    completion(.unavailable)
                    return
                }
                guard dictionary["found"] as? Bool == true,
                      let rect = dictionary["rect"] as? [String: Any],
                      let x = rect["x"] as? CGFloat,
                      let y = rect["y"] as? CGFloat,
                      let width = rect["width"] as? CGFloat,
                      let height = rect["height"] as? CGFloat else {
                    completion(.notFound)
                    return
                }
                completion(.highlighted(CGRect(x: x, y: y, width: width, height: height)))
            }
        }
    }

    /// Calls back once the Page Content Service shows the sections of the page. That happens after
    /// the final setup: before it, the page has the height of the lead only. On an error, calls
    /// back right away.
    func sectionsAreShown(completion: @escaping () -> Void) {
        guard let webView else {
            completion()
            return
        }

        webView.callAsyncJavaScript("await window.wmf.utilities.whenSectionsAreShown()", in: nil, in: .page) { result in
            if case .failure(let error) = result {
                DDLogWarn("Error waiting for the sections of the page: \(error)")
            }
            completion()
        }
    }

    /// The height of the page, as the page measures it. The web view reports the same height once
    /// it is in sync with the page.
    func pageHeight(completion: @escaping (CGFloat) -> Void) {
        guard let webView else {
            completion(0)
            return
        }

        webView.evaluateJavaScript("document.documentElement.scrollHeight") { result, _ in
            completion((result as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0)
        }
    }

    func removeElementHighlights() {
        webView?.evaluateJavaScript("pcs.c1.Page.removeHighlightsFromHighlightedElements()")
    }

    // MARK: iOS App Specific overrides (code in www/, built products in assets/)

    func injectDonationReminderCard(cardHTML: String, completion: @escaping (Bool) -> Void) {
        let sanitizedCardHTML = cardHTML.sanitizedForJavaScriptTemplateLiterals
        let js = """
            (function() {
                if (document.getElementById('wmf-donation-reminder-card')) {
                    return true;
                }
                var pcs = document.getElementById('pcs');
                if (!pcs) {
                    return false;
                }
                var headers = pcs.getElementsByTagName('header');
                if (headers.length === 0) {
                    return false;
                }
                headers[0].insertAdjacentHTML('beforebegin', `\(sanitizedCardHTML)`);
                return true;
            })();
        """
        webView?.evaluateJavaScript(js) { result, error in
            DispatchQueue.main.async {
                guard error == nil else {
                    completion(false)
                    return
                }
                completion((result as? Bool) ?? false)
            }
        }
    }

    func fetchDonationReminderDonateButtonRect(completion: @escaping (CGRect?) -> Void) {
        let js = """
            (function() {
                var button = document.querySelector('#wmf-donation-reminder-card .wmf-donation-reminder-card-donate');
                if (!button) {
                    return null;
                }
                var rect = button.getBoundingClientRect();
                return [rect.left + window.scrollX, rect.top + window.scrollY, rect.width, rect.height];
            })();
        """
        webView?.evaluateJavaScript(js) { result, _ in
            DispatchQueue.main.async {
                guard let values = result as? [Double], values.count == 4 else {
                    completion(nil)
                    return
                }
                completion(CGRect(x: values[0], y: values[1], width: values[2], height: values[3]))
            }
        }
    }

    func removeDonationReminderCard() {
        let js = """
            (function() {
                var card = document.getElementById('wmf-donation-reminder-card-container') || document.getElementById('wmf-donation-reminder-card');
                if (card) {
                    card.remove();
                }
            })();
        """
        webView?.evaluateJavaScript(js)
    }
}

struct ReferenceBackLink {
    let id: String
    init?(scriptMessageDict: [String: Any]) {
        guard
            let id = scriptMessageDict["id"] as? String
        else {
            return nil
        }
        self.id = id
    }
}

extension WMFPageTopic {
    init?(scriptMessageDict: [String: Any]) {
        guard
            let topic = scriptMessageDict["topic"] as? String,
            let score = scriptMessageDict["score"] as? Double
        else {
            return nil
        }
        self.init(topic: topic, score: score)
    }
}

extension ArticleWebMessagingController: WKScriptMessageHandler {
    /// Actions represent events from the web page
    enum Action {
        case setup
        case finalSetup(topics: [WMFPageTopic])
        case image(src: String, href: String, width: Int?, height: Int?)
        case link(href: String, text: String?, title: String?)
        case reference(selectedIndex: Int, group: [WMFLegacyReference])
        case backLink(referenceId: String, referenceText: String, backLinks: [ReferenceBackLink])
        case edit(sectionID: Int, descriptionSource: ArticleDescriptionSource?)
        case addTitleDescription
        case footerItem(type: PageContentService.Footer.Menu.Item, payload: Any?)
        case viewInBrowser
        case leadImage(source: String?, width: Int?, height: Int?)
        case tableOfContents(items: [TableOfContentsItem])
        case scrollToAnchor(anchor: String, rect: CGRect)
        case unknown(href: String)
    }

    // PCSActions are receieved from the JS bridge and converted into actions
    // Handle both _clicked and non-clicked variants in case the names change
    private enum PCSAction: String {
        case setup
        case finalSetup = "final_setup"
        case image
        case link
        case reference
        case backLink = "back_link"
        case pronunciation
        case edit = "edit_section"
        case addTitleDescription = "add_title_description"
        case footerItem = "footer_item"
        case viewInBrowser = "view_in_browser"
        case leadImage
        case tableOfContents
        case scrollToAnchor = "scroll_to_anchor"
        init?(pcsActionString: String) {
            let cleaned = pcsActionString.replacingOccurrences(of: "_clicked", with: "")
            self.init(rawValue: cleaned)
        }
        func getAction(with data: [String: Any]?) -> Action? {
            switch self {
            case .setup:
                return .setup
            case .finalSetup:
                return getFinalSetupAction(with: data)
            case .image:
                return getImageAction(with: data)
            case .reference:
                return getReferenceAction(with: data)
            case .backLink:
                return getBackLinkAction(with: data)
            case .pronunciation:
                return getPronunciationAction(with: data)
            case .edit:
                return getEditAction(with: data)
            case .addTitleDescription:
                return .addTitleDescription
            case .footerItem:
                return getFooterItemAction(with: data)
            case .viewInBrowser:
                return .viewInBrowser
            case .link:
                return getLinkAction(with: data)
            case .leadImage:
                return getLeadImageAction(with: data)
            case .tableOfContents:
                return getTableOfContentsAction(with: data)
            case .scrollToAnchor:
                return getScrollToAnchorAction(with: data)
            }
        }
        func getFinalSetupAction(with data: [String: Any]?) -> Action? {
            // Topics are absent from earlier versions of the Page Content Service, which we treat the
            // same as an article with no topic data.
            let topicDictionaries = data?["topics"] as? [[String: Any]] ?? []
            let topics = topicDictionaries.compactMap { WMFPageTopic(scriptMessageDict: $0) }
            return Action.finalSetup(topics: topics)
        }

        func getLeadImageAction(with data: [String: Any]?) -> Action? {
            // Send back a lead image event even if it's empty - we need to handle this case
            let leadImage = data?["leadImage"] as? [String: Any]
            let source = leadImage?["source"] as? String
            let width = leadImage?["width"] as? Int
            let height = leadImage?["height"] as? Int
            return Action.leadImage(source: source, width: width, height: height)
        }

        func getTableOfContentsAction(with data: [String: Any]?) -> Action? {
            guard let tableOfContents = data?["tableOfContents"] as? [[String: Any]] else {
                return nil
            }
            var currentRootSectionId = -1
            let items = tableOfContents.compactMap { (tocJSON) -> TableOfContentsItem? in
                guard
                    let id = tocJSON["id"] as? Int,
                    let level = tocJSON["level"] as? Int,
                    let anchor = tocJSON["anchor"] as? String,
                    let title = tocJSON["title"] as? String
                else {
                        return nil
                }
                let indentationLevel = level - 1
                if indentationLevel == 0 {
                    currentRootSectionId = id
                }
                return TableOfContentsItem(id: id, titleHTML: title, anchor: anchor, rootItemId: currentRootSectionId, indentationLevel: indentationLevel)
            }
            return Action.tableOfContents(items: items)
        }

        func getLinkAction(with data: [String: Any]?) -> Action? {
            guard let href = data?["href"] as? String else {
                return nil
            }
            let title = data?["title"] as? String
            let text = data?["text"] as? String
            return .link(href: href, text: text, title: title)
        }

        func getEditAction(with data: [String: Any]?) -> Action? {
            guard let sectionIDString = data?["sectionId"] as? String, let sectionID = Int(sectionIDString) else {
                return nil
            }

            let sourceString = data?["descriptionSource"] as? String
            let source = ArticleDescriptionSource.from(string: sourceString)
            return .edit(sectionID: sectionID, descriptionSource: source)
        }

        func getImageAction(with data: [String: Any]?) -> Action? {
            guard let src = data?["src"] as? String, let href = data?["href"] as? String else {
                return nil
            }
            let width = data?["data-file-width"] as? Int
            let height = data?["data-file-height"] as? Int
            return .image(src: src, href: href, width: width, height: height)
        }

        func getReferenceAction(with data: [String: Any]?) -> Action? {
            guard let selectedIndex = data?["selectedIndex"] as? Int, let groupArray = data?["referencesGroup"] as? [[String: Any]]  else {
                return nil
            }
            let group = groupArray.compactMap { WMFLegacyReference(scriptMessageDict: $0) }
            return .reference(selectedIndex: selectedIndex, group: group)
        }

        func getBackLinkAction(with data: [String: Any]?) -> Action? {
            guard
                let referenceId = data?["referenceId"] as? String,
                let referenceText = data?["referenceText"] as? String,
                let backLinkDictionaries = data?["backLinks"] as? [[String: Any]]
            else {
                return nil
            }
            let backLinks = backLinkDictionaries.compactMap { ReferenceBackLink(scriptMessageDict: $0) }
            return .backLink(referenceId: referenceId, referenceText: referenceText, backLinks: backLinks)
        }

        func getPronunciationAction(with data: [String: Any]?) -> Action? {
            guard let urlString = data?["url"] as? String else {
                return nil
            }
            return .link(href: urlString, text: nil, title: nil)
        }

        func getFooterItemAction(with data: [String: Any]?) -> Action? {
            guard let itemTypeString = data?["itemType"] as? String, let menuItemType = PageContentService.Footer.Menu.Item(rawValue: itemTypeString) else {
                return nil
            }
            return .footerItem(type: menuItemType, payload: data?["payload"])
        }

        func getScrollToAnchorAction(with data: [String: Any]?) -> Action? {
            guard
                let dictionary = data?["rect"] as? [String: Any],
                let anchor = data?["anchor"] as? String,
                let x = dictionary["x"] as? CGFloat,
                let y = dictionary["y"] as? CGFloat,
                let width = dictionary["width"] as? CGFloat,
                let height = dictionary["height"] as? CGFloat,
                width > 0,
                height > 0
            else {
                return nil
            }
            let rect = CGRect(x: x, y: y, width: width, height: height)
            return .scrollToAnchor(anchor: anchor, rect: rect)
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else {
            return
        }
        guard let actionString = body[bodyActionKey] as? String else {
            return
        }
        let data = body[bodyDataKey] as? [String: Any]
        guard let action = PCSAction(pcsActionString: actionString)?.getAction(with: data) else {
            // Fallback on href for future unknown event types
            if let href = data?["href"] as? String {
                let action = ArticleWebMessagingController.Action.unknown(href: href)
                delegate?.didReceive(action: action)
            }
            return
        }
        delegate?.didReceive(action: action)
    }
}
