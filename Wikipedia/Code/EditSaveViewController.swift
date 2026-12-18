import SwiftUI
import WMF
import WMFComponents
import WMFData
import WMFNativeLocalizations

struct EditorChanges {
    let newRevisionID: UInt64
}

protocol EditSaveViewControllerDelegate: NSObjectProtocol {
    func editSaveViewControllerDidSave(_ editSaveViewController: EditSaveViewController, result: Result<EditorChanges, Error>, needsNewTempAccountToast: Bool?)
    func editSaveViewControllerWillCancel(_ saveData: EditSaveViewController.SaveData)
    func editSaveViewControllerDidTapShowWebPreview()
}

protocol EditSaveViewControllerEditorLoggingDelegate: AnyObject {
    func logEditSaveViewControllerDidTapShowWebPreview()
    func logEditSaveViewControllerDidTapPublish(source: EditorViewController.Source, summaryAdded: Bool, isMinor: Bool, isWatched: Bool, project: WikimediaProject)
    func logEditSaveViewControllerPublishSuccess(source: EditorViewController.Source, revisionID: UInt64, project: WikimediaProject)
    func logEditSaveViewControllerPublishFailed(source: EditorViewController.Source, problemSource: EditInteractionFunnel.ProblemSource?, project: WikimediaProject)
    func logEditSaveViewControllerDidTapBlockedMessageLink(source: EditorViewController.Source, project: WikimediaProject)
}

protocol EditSaveViewControllerImageRecLoggingDelegate: AnyObject {
    func logEditSaveViewControllerDidAppear()
    func logEditSaveViewControllerDidTapBack()
    func logEditSaveViewControllerDidTapMinorEditsLearnMore()
    func logEditSaveViewControllerDidTapWatchlistLearnMore()
    func logEditSaveViewControllerDidToggleWatchlist(isOn: Bool)
    func logEditSaveViewControllerDidTapPublish(minorEditEnabled: Bool, watchlistEnabled: Bool)
    func logEditSaveViewControllerPublishSuccess(revisionID: Int, summaryAdded: Bool)
    func logEditSaveViewControllerLogPublishFailed(abortSource: String?)
}

private enum NavigationMode : Int {
    case wikitext
    case abuseFilterWarning
    case abuseFilterDisallow
    case preview
    case captcha
}

public enum AuthState: Int {
    case loggedIn
    case tempAccount
    case ipAccount
}

class EditSaveViewController: WMFScrollViewController, Themeable, UITextFieldDelegate, UIScrollViewDelegate, WMFCaptchaViewControllerDelegate, EditSummaryViewDelegate, WMFNavigationBarConfiguring {

    struct SaveData {
        let summmaryText: String
        let isMinorEdit: Bool
        let shouldAddToWatchList: Bool
    }

    var savedData: SaveData?

    var sectionID: Int?
    var pageURL: URL?
    var languageCode: String?
    var dataStore: MWKDataStore?
    var source: EditorViewController.Source?
    var authState: AuthState? = nil

    var wikitext = ""
    var theme: Theme = .standard
    var needsWebPreviewButton: Bool = false
    var needsSuppressPosting: Bool = false
    var editTags: [WMFEditTag]?
    var cannedSummaryTypes: [EditSummaryViewCannedButtonType] = [.typo, .grammar, .link]
    weak var delegate: EditSaveViewControllerDelegate?
    weak var editorLoggingDelegate: EditSaveViewControllerEditorLoggingDelegate?
    weak var imageRecLoggingDelegate: EditSaveViewControllerImageRecLoggingDelegate?

    private lazy var captchaViewController: WMFCaptchaViewController? = WMFCaptchaViewController.wmf_initialViewControllerFromClassStoryboard()
    private var editSummaryViewController: EditSummaryViewController?
    @IBOutlet private var captchaContainer: UIView!
    @IBOutlet private var editSummaryVCContainer: UIView!
    @IBOutlet private var licenseTitleTextView: UITextView!
    @IBOutlet private var licenseLoginTextView: UITextView!
    @IBOutlet private var textViews: [UITextView]!
    @IBOutlet private var dividerHeightConstraits: [NSLayoutConstraint]!
    @IBOutlet private var dividerViews: [UIView]!
    @IBOutlet private var spacerAboveBottomDividerHeightConstrait: NSLayoutConstraint!

    @IBOutlet public var minorEditLabel: UILabel!
    @IBOutlet public var minorEditButton: AutoLayoutSafeMultiLineButton!
    @IBOutlet public var minorEditToggle: UISwitch!
    @IBOutlet public var addToWatchlistLabel: UILabel!
    @IBOutlet public var addToWatchlistButton: AutoLayoutSafeMultiLineButton!
    @IBOutlet public var addToWatchlistToggle: UISwitch!

    @IBOutlet public var addToWatchlistStackView: UIStackView!

    @IBOutlet weak var stackView: UIStackView!

    @IBOutlet private var scrollContainer: UIView!
    private var buttonSave: UIBarButtonItem?
    private var buttonNext: UIBarButtonItem?
    private var buttonX: UIBarButtonItem?
    private var abuseFilterCode = ""
    private var summaryText = ""
    private var wikiHasTempAccounts: Bool?
    private var hCaptchaPrivacyNoticeHTML: String?

    @IBOutlet weak var showWebPreviewContainerView: UIView!
    private var showWebPreviewButtonHostingController: UIHostingController<WMFSmallButton>?

    private var mode: NavigationMode = .preview {
        didSet {
            updateNavigation(for: mode)
        }
    }
    private let wikiTextSectionUploader = WikiTextSectionUploader()
    private let wikitextFetcher = WikitextFetcher()

    private var styles: HtmlUtils.Styles {
        HtmlUtils.Styles(font: WMFFont.for(.caption1, compatibleWith: traitCollection), boldFont: WMFFont.for(.boldCaption1, compatibleWith: traitCollection), italicsFont: WMFFont.for(.italicCaption1, compatibleWith: traitCollection), boldItalicsFont: WMFFont.for(.caption1, compatibleWith: traitCollection), color: theme.colors.primaryText, linkColor: theme.colors.link, lineSpacing: 3)
    }

    private var licenseTitleTextViewAttributedString: NSAttributedString {
        let localizedString = WMFLocalizedString("wikitext-upload-save-terms-and-licenses-ccsa4", languageCode: languageCode, value: "By publishing changes, you agree to the %1$@Terms of Use%2$@, and you irrevocably agree to release your contribution under the %3$@CC BY-SA 4.0%4$@ License and the %5$@GFDL%6$@. You agree that a hyperlink or URL is sufficient attribution under the Creative Commons license.", comment: "Text for information about the Terms of Use and edit licenses. Parameters:\n* %1$@ - app-specific non-text formatting, %2$@ - app-specific non-text formatting, %3$@ - app-specific non-text formatting, %4$@ - app-specific non-text formatting, %5$@ - app-specific non-text formatting,  %6$@ - app-specific non-text formatting.")

        let substitutedString = String.localizedStringWithFormat(
            localizedString,
            "<a href=\"\(Licenses.saveTermsURL?.absoluteString ?? "")\">",
            "</a>",
            "<a href=\"\(Licenses.CCBYSA4URL?.absoluteString ?? "")\">",
            "</a>" ,
            "<a href=\"\(Licenses.GFDLURL?.absoluteString ?? "")\">",
            "</a>"
        )

        let attributedString = NSMutableAttributedString(attributedString: NSAttributedString.attributedStringFromHtml(substitutedString, styles: styles))

        if let hCaptchaPrivacyNoticeHTML {
            attributedString.append(NSAttributedString(string: "\n"))
            attributedString.append(NSAttributedString.attributedStringFromHtml(hCaptchaPrivacyNoticeHTML, styles: styles))
        }

        return attributedString
    }

    private var licenseLoginTextViewAttributedString: NSAttributedString {
        let localizedString = WMFLocalizedString("wikitext-upload-save-anonymously-or-login", languageCode: languageCode, value: "Edits will be attributed to the IP address of your device. If you %1$@Log in%2$@ you will have more privacy.", comment: "Text informing user of draw-backs of not signing in before saving wikitext. Parameters:\n* %1$@ - app-specific non-text formatting, %2$@ - app-specific non-text formatting.")

        let substitutedString = String.localizedStringWithFormat(
            localizedString,
            "<a href=\"#LOGIN_HREF\">", // "#LOGIN_HREF" ensures 'nsAttributedStringFromHtml' doesn't strip the anchor. The entire text view uses a tap recognizer so the string itself is unimportant.
            "</a>"
        )

        let attributedString = NSAttributedString.attributedStringFromHtml(substitutedString, styles: styles)
        return attributedString
    }


    private func updateNavigation(for mode: NavigationMode) {
        var forwardButton: UIBarButtonItem?

        switch mode {
        case .wikitext:
            forwardButton = buttonNext
        case .abuseFilterWarning:
            forwardButton = buttonSave
        case .abuseFilterDisallow:
            forwardButton = nil
        case .preview:
            forwardButton = buttonSave
        case .captcha:
            forwardButton = buttonSave
        }
        navigationItem.rightBarButtonItem = forwardButton
    }

    private func tappedBack() {
        imageRecLoggingDelegate?.logEditSaveViewControllerDidTapBack()

        delegate?.editSaveViewControllerWillCancel(SaveData(summmaryText: summaryText, isMinorEdit: minorEditToggle.isOn, shouldAddToWatchList: addToWatchlistToggle.isOn))
    }

    @objc private func goForward() {
        switch mode {
        case .abuseFilterWarning:
            save()
        case .captcha:
            save()
        default:
            save()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        setupButtonsAndTitle()
        mode = .preview

        for dividerHeightContraint in dividerHeightConstraits {
            dividerHeightContraint.constant = 1.0 / UIScreen.main.scale
        }

        let isPermanent = dataStore?.authenticationManager.authStateIsPermanent ?? false

        if !isPermanent {
            addToWatchlistStackView.isHidden = true
        }

        updateTextViews()
        apply(theme: theme)

        captchaViewController?.captchaDelegate = self
        captchaViewController?.apply(theme: theme)
        wmf_add(childController: captchaViewController, andConstrainToEdgesOfContainerView: captchaContainer)

        let vc = EditSummaryViewController(nibName: EditSummaryViewController.wmf_classStoryboardName(), bundle: nil)
        vc.delegate = self
        vc.apply(theme: theme)
        vc.setLanguage(for: pageURL)
        vc.cannedSummaryTypes = cannedSummaryTypes
        self.editSummaryViewController = vc
        wmf_add(childController: vc, andConstrainToEdgesOfContainerView: editSummaryVCContainer)

        if isPermanent {
            licenseLoginTextView.isHidden = true
        }

        if let savedData = savedData {
            vc.updateInputText(to: savedData.summmaryText)
            minorEditToggle.isOn = savedData.isMinorEdit
            addToWatchlistToggle.isOn = savedData.shouldAddToWatchList
        }

        addToWatchlistToggle.addTarget(self, action: #selector(toggledWatchlist), for: .valueChanged)
        fetchWatchlistStatusAndUpdateToggle()

        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitHorizontalSizeClass.self, UITraitVerticalSizeClass.self]) { [weak self] (viewController: Self, previousTraitCollection: UITraitCollection) in
            guard let self else { return }
            self.updateTextViews()
        }

        Task {
            wikiHasTempAccounts = await checkWikiStatus()
        }

        fetchHCaptchaPrivacyNotice()
    }

    private func fetchHCaptchaPrivacyNotice() {
        guard let pageURL else {
            return
        }
        Task { [weak self] in
            guard let html = await HCaptchaEditChallengePresenter.privacyNoticeHTML(for: pageURL) else {
                return
            }
            guard let self else { return }
            self.hCaptchaPrivacyNoticeHTML = html
            self.updateTextViews()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        configureNavigationBar()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        imageRecLoggingDelegate?.logEditSaveViewControllerDidAppear()

        guard let dataStore else { return }

        if !dataStore.authenticationManager.authStateIsPermanent {

            if let wikiHasTempAccounts, dataStore.authenticationManager.authStateIsTemporary && wikiHasTempAccounts {
                // Notice
                let format = CommonStrings.saveViewTempAccountNotice
                let username = dataStore.authenticationManager.authStateTemporaryUsername ?? "*****"
                let title = String.localizedStringWithFormat(format, username)
                let image = WMFSFSymbolIcon.for(symbol: .exclamationMarkCircleFill)
                WMFToastManager.sharedInstance.showRichToast(
                    title,
                    subtitle: nil,
                    buttonTitle: CommonStrings.tempAccountsReadMoreTitle,
                    image: image,
                    dismissPreviousToasts: true,
                    buttonCallBack: { [weak self] in
                        Task { @MainActor in
                            guard let self, let navigationController = self.navigationController else { return }
                            let tempAccountSheetCoordinator = TempAccountSheetCoordinator(
                                navigationController: navigationController,
                                theme: self.theme,
                                dataStore: dataStore,
                                didTapDone: { [weak self] in
                                    Task { @MainActor in
                                        self?.dismiss(animated: true)
                                    }
                                },
                                didTapContinue: { [weak self] in
                                    Task { @MainActor in
                                        self?.dismiss(animated: true)
                                    }
                                },
                                isTempAccount: true
                            )

                            _ = tempAccountSheetCoordinator.start()
                        }
                    }
                )
            } else {
                // Warning
                let title = CommonStrings.saveViewTempAccountWarning
                let image = WMFSFSymbolIcon.for(symbol: .exclamationMarkCircleFill)
                WMFToastManager.sharedInstance.showRichToast(
                    title,
                    subtitle: nil,
                    buttonTitle: CommonStrings.tempAccountsReadMoreTitle,
                    image: image,
                    dismissPreviousToasts: true,
                    buttonCallBack: { [weak self] in
                        Task { @MainActor in
                            guard let self, let navigationController = self.navigationController else { return }
                            let tempAccountSheetCoordinator = TempAccountSheetCoordinator(
                                navigationController: navigationController,
                                theme: self.theme,
                                dataStore: dataStore,
                                didTapDone: { [weak self] in
                                    Task { @MainActor in
                                        self?.dismiss(animated: true)
                                    }
                                },
                                didTapContinue: { [weak self] in
                                    Task { @MainActor in
                                        self?.dismiss(animated: true)
                                    }
                                },
                                isTempAccount: false
                            )

                            _ = tempAccountSheetCoordinator.start()
                        }
                    }
                )
            }
        }
    }

    private func configureNavigationBar() {
        let titleConfig = WMFNavigationBarTitleConfig(title: WMFLocalizedString("wikitext-preview-save-changes-title", value: "Save changes", comment: "Title for edit preview screens"), customView: nil, alignment: .centerCompact)
        configureNavigationBar(titleConfig: titleConfig, closeButtonConfig: nil, profileButtonConfig: nil, tabsButtonConfig: nil, searchBarConfig: nil, hideNavigationBarOnScroll: false)
    }

    func setupSemanticContentAttibute() {
        let semanticContentAttibute = MWKLanguageLinkController.semanticContentAttribute(forContentLanguageCode: languageCode)
        for subview in stackView.subviews {
            subview.semanticContentAttribute = semanticContentAttibute
        }
        licenseLoginTextView.semanticContentAttribute = semanticContentAttibute
        licenseLoginTextView.textAlignment = semanticContentAttibute == .forceRightToLeft ? .right : .left
        licenseTitleTextView.semanticContentAttribute = semanticContentAttibute
        licenseTitleTextView.textAlignment = semanticContentAttibute == .forceRightToLeft ? .right : .left
    }

    @objc private func toggledWatchlist() {
        imageRecLoggingDelegate?.logEditSaveViewControllerDidToggleWatchlist(isOn: addToWatchlistToggle.isOn)
    }

    private func setupButtonsAndTitle() {

        buttonSave = UIBarButtonItem(title: CommonStrings.publishTitle, style: .done, target: self, action: #selector(self.goForward))
        buttonSave?.tintColor = theme.colors.secondaryText

        minorEditLabel.text = WMFLocalizedString("edit-minor-text", languageCode: languageCode, value: "This is a minor edit", comment: "Text for minor edit label")
        minorEditButton.setTitle(WMFLocalizedString("edit-minor-learn-more-text", languageCode: languageCode, value: "Learn more about minor edits", comment: "Text for minor edits learn more button"), for: .normal)

        addToWatchlistLabel.text = WMFLocalizedString("edit-watch-this-page-text", languageCode: languageCode, value: "Watch this page", comment: "Text for watch this page label")
        addToWatchlistButton.setTitle(WMFLocalizedString("edit-watch-list-learn-more-text", languageCode: languageCode, value: "Learn more about your Watchlist", comment: "Text for watch lists learn more button"), for: .normal)

        setupWebPreviewButton()
    }

    private func setupWebPreviewButton() {

        guard needsWebPreviewButton else {
            showWebPreviewContainerView.isHidden = true
            return
        }

        let configuration = WMFSmallButton.Configuration(style: .quiet)
        let rootView = WMFSmallButton(configuration: configuration, title: WMFLocalizedString("edit-show-web-preview", languageCode: languageCode, value: "Show web preview", comment: "Title of button that will show a web preview of the edit.")) { [weak self] in
            self?.delegate?.editSaveViewControllerDidTapShowWebPreview()
            self?.editorLoggingDelegate?.logEditSaveViewControllerDidTapShowWebPreview()
        }
         let showWebPreviewButtonHostingController = UIHostingController(rootView: rootView)
         showWebPreviewButtonHostingController.view.translatesAutoresizingMaskIntoConstraints = false
        showWebPreviewButtonHostingController.view.backgroundColor = .clear
         self.showWebPreviewButtonHostingController = showWebPreviewButtonHostingController

         addChild(showWebPreviewButtonHostingController)
         showWebPreviewContainerView.addSubview(showWebPreviewButtonHostingController.view)

        showWebPreviewContainerView.addConstraints([
            showWebPreviewContainerView.topAnchor.constraint(equalTo: showWebPreviewButtonHostingController.view.topAnchor),
            showWebPreviewContainerView.bottomAnchor.constraint(equalTo: showWebPreviewButtonHostingController.view.topAnchor),
            showWebPreviewContainerView.trailingAnchor.constraint(equalTo: showWebPreviewButtonHostingController.view.trailingAnchor)
        ])
    }

    private func fetchWatchlistStatusAndUpdateToggle() {
        guard let siteURL = pageURL?.wmf_site,
           let project = WikimediaProject(siteURL: siteURL)?.wmfProject,
            let title = pageURL?.wmf_title,
            let dataStore = dataStore,
        let request = try? WMFArticleDataController.ArticleInfoRequest(needsWatchedStatus: dataStore.authenticationManager.authStateIsPermanent, needsRollbackRights: false, needsCategories: false) else {
            return
        }

        let dataController = WMFArticleDataController()

        dataController.fetchArticleInfo(title: title, project: project, request: request) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(let status):
                    self?.addToWatchlistToggle.isOn = status.watched
                case .failure:
                    break
                }
            }
        }
    }

    private func checkWikiStatus() async -> Bool? {
        guard let languageCode else { return false }
        let dataController = WMFTempAccountDataController.shared
        return await dataController.asyncCheckWikiTempAccountAvailability(language: languageCode, isCheckingPrimaryWiki: false)

    }

    private func updateTextViews() {
        licenseTitleTextView.textContainerInset = .zero
        licenseLoginTextView.textContainerInset = .zero
        licenseTitleTextView.textContainer.lineFragmentPadding = 0
        licenseLoginTextView.textContainer.lineFragmentPadding = 0

        licenseTitleTextView.attributedText = licenseTitleTextViewAttributedString
        licenseLoginTextView.attributedText = licenseLoginTextViewAttributedString
        applyThemeToTextViews()
        setupSemanticContentAttibute()
    }

    @IBAction public func licenseLoginLabelTapped(_ recognizer: UIGestureRecognizer?) {
        if recognizer?.state == .ended {
            guard let loginVC = WMFLoginViewController.wmf_initialViewControllerFromClassStoryboard() else {
                assertionFailure("Expected view controller")
                return
            }

            loginVC.apply(theme: theme)
            present(WMFComponentNavigationController(rootViewController: loginVC, modalPresentationStyle: .overFullScreen), animated: true)
        }
    }

    private func highlightCaptchaSubmitButton(_ highlight: Bool) {
        buttonSave?.isEnabled = highlight
    }

    override func viewWillDisappear(_ animated: Bool) {
        WMFToastManager.sharedInstance.dismissCurrentToast()
        super.viewWillDisappear(animated)

        if isMovingFromParent {
            tappedBack()
        }
    }

    private func save(hCaptchaToken: String? = nil, forceShowCaptcha: Bool = false) {
        guard let dataStore else { return }
        if !dataStore.authenticationManager.authStateIsPermanent {
            if dataStore.authenticationManager.authStateIsTemporary {
                authState = .tempAccount
            } else {
                authState = .ipAccount
            }
        }
        WMFToastManager.sharedInstance.showToast(WMFLocalizedString("wikitext-upload-save", value: "Publishing...", comment: "Alert text shown when changes to section wikitext are being published {{Identical|Publishing}}"), sticky: true, dismissPreviousToasts: true, tapCallBack: nil)

        guard let editURL = pageURL else {
            assertionFailure("Could not get url of section to be edited")
            return
        }

        let isMinor = minorEditToggle.isOn
        let isWatched = addToWatchlistToggle.isOn

        // The retry after the hCaptcha challenge is not a new tap on Publish.
        if hCaptchaToken == nil {
            if let source,
               let pageURL,
               let project = WikimediaProject(siteURL: pageURL) {
                let summaryAdded = !summaryText.isEmpty

                editorLoggingDelegate?.logEditSaveViewControllerDidTapPublish(source: source, summaryAdded: summaryAdded, isMinor: isMinor, isWatched: isWatched, project: project)
            }

            imageRecLoggingDelegate?.logEditSaveViewControllerDidTapPublish(minorEditEnabled: isMinor, watchlistEnabled: isWatched)
        }

        EditAttemptFunnel.shared.logSaveAttempt(pageURL: editURL)

        let section: String?
        if let sectionID {
            section = "\(sectionID)"
        } else {
            section = nil
        }

        guard !needsSuppressPosting else {
            let result = ["newrevid": UInt64(0)]
            self.handleEditSuccess(with: result)
            return
        }

        let editTagStrings = editTags?.map { $0.rawValue }

        wikiTextSectionUploader.uploadWikiText(wikitext, forArticleURL: editURL, section: section, summary: summaryText, isMinorEdit: minorEditToggle.isOn, addToWatchlist: addToWatchlistToggle.isOn, baseRevID: nil, captchaId: captchaViewController?.captcha?.classicInfo?.captchaID, captchaWord: captchaViewController?.solution, hCaptchaToken: hCaptchaToken, forceShowCaptcha: forceShowCaptcha, editTags: editTagStrings, completion: { (result, error) in

            DispatchQueue.main.async {

                if let error = error {
                    self.handleEditFailure(with: error, sentHCaptchaToken: hCaptchaToken, sentForceShowCaptcha: forceShowCaptcha)
                    return
                }
                if let result = result {
                    self.handleEditSuccess(with: result)
                } else {
                    self.handleEditFailure(with: RequestError.unexpectedResponse)
                }
            }
        })

    }

    private func handleEditSuccess(with result: [AnyHashable: Any]) {
        var needsNewTempAccountToast = false
        guard let dataStore else { return }
        if let wikiHasTempAccounts, wikiHasTempAccounts, !dataStore.authenticationManager.authStateIsPermanent {
            if dataStore.authenticationManager.authStateIsTemporary {
                if authState == .ipAccount {
                    needsNewTempAccountToast = true
                }
           }
      }

        let notifyDelegate: (Result<EditorChanges, Error>) -> Void = { result in
            self.delegate?.editSaveViewControllerDidSave(self, result: result, needsNewTempAccountToast: needsNewTempAccountToast)
        }
        guard let fetchedData = result as? [String: Any],
              let newRevID = fetchedData["newrevid"] as? UInt64 else {
            assertionFailure("Could not extract rev id as Int")
            DispatchQueue.main.async {
                notifyDelegate(.failure(RequestError.unexpectedResponse))
            }
            return
        }

        let completion: (UInt64) -> Void = { [weak self] newRevID in

            guard let self else {
                return
            }

            DispatchQueue.main.async {

                if let pageURL = self.pageURL,
                   let project = WikimediaProject(siteURL: pageURL) {

                    if let source = self.source {
                        self.editorLoggingDelegate?.logEditSaveViewControllerPublishSuccess(source: source, revisionID: newRevID, project: project)
                    }

                    EditAttemptFunnel.shared.logSaveSuccess(pageURL: pageURL, revisionId: Int(newRevID), project: WikimediaProject(siteURL: pageURL))

                }

                self.imageRecLoggingDelegate?.logEditSaveViewControllerPublishSuccess(revisionID: Int(newRevID), summaryAdded: !self.summaryText.isEmpty)

                notifyDelegate(.success(EditorChanges(newRevisionID: newRevID)))
            }
        }

        completion(newRevID)
    }

    private func handleEditFailure(with error: Error, sentHCaptchaToken: String? = nil, sentForceShowCaptcha: Bool = false) {
        let nsError = error as NSError
        let errorType = WikiTextSectionUploaderErrorType.init(rawValue: nsError.code) ?? .unknown

        var problemSource: EditInteractionFunnel.ProblemSource?

        switch errorType {
        case .needsHCaptcha:
            WMFToastManager.sharedInstance.dismissCurrentToast() // Hide "Publishing..."
            problemSource = .needsCaptcha

            guard let captcha = nsError.userInfo[WikiTextSectionUploaderErrorUserInfoCaptchaKey] as? [String: Any],
                  let requirement = WMFHCaptchaRequirement(captcha: captcha),
                  HCaptchaEditChallengePresenter.shouldPresent(sentToken: sentHCaptchaToken, sentForceShowCaptcha: sentForceShowCaptcha, requirement: requirement) else {
                WMFToastManager.sharedInstance.showErrorAlert(nsError, sticky: true, dismissPreviousToasts: true, tapCallBack: nil)
                break
            }

            wmf_hideKeyboard()
            HCaptchaEditChallengePresenter.present(on: self, theme: theme, requirement: requirement, onSuccess: { [weak self] token in
                self?.save(hCaptchaToken: token, forceShowCaptcha: requirement.forceShowCaptcha)
            })
        case .needsCaptcha:
            guard let captchaUrl = URL(string: nsError.userInfo["captchaUrl"] as? String ?? "") else {
                WMFToastManager.sharedInstance.showErrorAlert(nsError, sticky: true, dismissPreviousToasts: true, tapCallBack: nil)
                problemSource = .needsCaptcha
                break
            }

            let captchaId = nsError.userInfo["captchaId"] as? String ?? ""
            WMFToastManager.sharedInstance.showErrorAlert(nsError, sticky: false, dismissPreviousToasts: true, tapCallBack: nil)
            let classicInfo = WMFCaptcha.ClassicInfo(captchaID: captchaId, captchaURL: captchaUrl)
            captchaViewController?.captcha = WMFCaptcha(classicInfo: classicInfo, hCaptchaInfo: nil)
            mode = .captcha
            highlightCaptchaSubmitButton(false)
            dispatchOnMainQueueAfterDelayInSeconds(0.1) { // Prevents weird animation.
                self.captchaViewController?.captchaTextFieldBecomeFirstResponder()
            }
            problemSource = .needsCaptcha
        case .abuseFilterDisallowed, .abuseFilterWarning, .abuseFilterOther:
            wmf_hideKeyboard()
            WMFToastManager.sharedInstance.dismissCurrentToast() // Hide "Publishing..."

            guard let displayError = nsError.userInfo[NSErrorUserInfoDisplayError] as? MediaWikiAPIDisplayError,
                  let currentTitle = pageURL?.wmf_title else {
                return
            }

            if errorType == .abuseFilterDisallowed {
                mode = .abuseFilterDisallow
                abuseFilterCode = displayError.code

                wmf_showAbuseFilterDisallowPanel(messageHtml: displayError.messageHtml, linkBaseURL: displayError.linkBaseURL, currentTitle: currentTitle, theme: theme, goBackIsOnlyDismiss: false)

                problemSource = .abuseFilterBlocked
            } else {
                mode = .abuseFilterWarning
                abuseFilterCode = displayError.code

                wmf_showAbuseFilterWarningPanel(messageHtml: displayError.messageHtml, linkBaseURL: displayError.linkBaseURL, currentTitle: currentTitle, theme: theme, goBackIsOnlyDismiss: false, publishAnywayTapHandler: { [weak self] in

                    self?.dismiss(animated: true) {
                        self?.save()
                    }

                })

                problemSource = .abuseFilterWarned
            }

        case .server:
            WMFToastManager.sharedInstance.showErrorAlert(nsError, sticky: true, dismissPreviousToasts: true, tapCallBack: nil)
            problemSource = .serverError
        case .blocked:

            WMFToastManager.sharedInstance.dismissCurrentToast() // Hide "Publishing..."

            guard let displayError = nsError.userInfo[NSErrorUserInfoDisplayError] as? MediaWikiAPIDisplayError,
                  let currentTitle = pageURL?.wmf_title else {
                return
            }

            wmf_showBlockedPanel(messageHtml: displayError.messageHtml, linkBaseURL: displayError.linkBaseURL, currentTitle: currentTitle, theme: theme, linkLoggingAction: { [weak self] in

                guard let self else {
                    return
                }

                if let source,
                   let pageURL,
                let project = WikimediaProject(siteURL: pageURL) {

                    editorLoggingDelegate?.logEditSaveViewControllerDidTapBlockedMessageLink(source: source, project: project)

                    EditAttemptFunnel.shared.logAbort(pageURL: pageURL)
                }
            })

            problemSource = .blockedMessage

        case .protectedPage:
            WMFToastManager.sharedInstance.showErrorAlert(nsError, sticky: true, dismissPreviousToasts: true, tapCallBack: nil)
            problemSource = .protectedPage
        case .unknown:
            WMFToastManager.sharedInstance.showErrorAlert(nsError, sticky: true, dismissPreviousToasts: true, tapCallBack: nil)
            // leaving problemSource blank
        default:
            WMFToastManager.sharedInstance.showErrorAlert(nsError, sticky: true, dismissPreviousToasts: true, tapCallBack: nil)
            if nsError.wmf_isNetworkConnectionError() {
                problemSource = .connectionError
            }
        }

        if let pageURL,
        let project = WikimediaProject(siteURL: pageURL) {

            if let source {
                editorLoggingDelegate?.logEditSaveViewControllerPublishFailed(source: source, problemSource: problemSource, project: project)
            }


            EditAttemptFunnel.shared.logSaveFailure(pageURL: pageURL)
        }

        imageRecLoggingDelegate?.logEditSaveViewControllerLogPublishFailed(abortSource: problemSource?.rawValue)
    }

    internal func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if let solution = captchaViewController?.solution {
            if !solution.isEmpty {
                save()
            }
        }
        return true
    }

    func captchaSiteURL() -> URL {
        return pageURL?.wmf_site ?? Configuration.current.defaultSiteURL
    }

    func captchaReloadPushed(_ sender: AnyObject) {
    }

    func captchaHideSubtitle() -> Bool {
        return true
    }

    func captchaKeyboardReturnKeyTapped() {
        save()
    }

    func captchaSolutionChanged(_ sender: AnyObject, solutionText: String?) {
        highlightCaptchaSubmitButton(((solutionText?.count ?? 0) == 0) ? false : true)
    }

    func apply(theme: Theme) {
        self.theme = theme
        guard viewIfLoaded != nil else {
            return
        }
        view.backgroundColor = theme.colors.paperBackground
        scrollView.backgroundColor = theme.colors.paperBackground

        minorEditLabel.textColor = theme.colors.primaryText
        minorEditButton.titleLabel?.textColor = theme.colors.link
        minorEditButton.tintColor = theme.colors.link
        addToWatchlistLabel.textColor = theme.colors.primaryText
        addToWatchlistButton.titleLabel?.textColor = theme.colors.link
        addToWatchlistButton.tintColor = theme.colors.link
        scrollContainer.backgroundColor = theme.colors.paperBackground
        captchaContainer.backgroundColor = theme.colors.paperBackground

        editSummaryViewController?.apply(theme: theme)
        captchaViewController?.apply(theme: theme)

        applyThemeToTextViews()

        for dividerView in dividerViews {
            dividerView.backgroundColor = theme.colors.tertiaryText
        }
    }

    private func applyThemeToTextViews() {
        for textView in textViews {
            textView.backgroundColor = theme.colors.paperBackground
            textView.textColor = theme.colors.secondaryText
            textView.linkTextAttributes = [NSAttributedString.Key.foregroundColor: theme.colors.link]
        }
    }

    func learnMoreButtonTapped(sender: UIButton) {
        showHelpPage(url: URL(string: "https://meta.wikimedia.org/wiki/Help:Edit_summary"))
    }

    @IBAction public func minorEditButtonTapped(sender: UIButton) {
        imageRecLoggingDelegate?.logEditSaveViewControllerDidTapMinorEditsLearnMore()
        showHelpPage(url: URL(string: "https://www.mediawiki.org/wiki/Special:MyLanguage/Help:Minor_edit"))
    }

    @IBAction public func watchlistButtonTapped(sender: UIButton) {
        imageRecLoggingDelegate?.logEditSaveViewControllerDidTapWatchlistLearnMore()
        showHelpPage(url: URL(string: "https://www.mediawiki.org/wiki/Help:Watching_pages"))
    }

    private func showHelpPage(url: URL?) {
        guard let url else { return }

        let config = SinglePageWebViewController.StandardConfig(url: url, useSimpleNavigationBar: true, keepsLinksInPresentedStack: true)
        let webViewController = SinglePageWebViewController(configType: .standard(config), theme: theme)
        let helpNavigationController = WMFComponentNavigationController(rootViewController: webViewController, modalPresentationStyle: .formSheet)
        present(helpNavigationController, animated: true)
    }

    func summaryChanged(newSummary: String) {
        summaryText = newSummary
        buttonSave?.tintColor = newSummary.isEmpty ? theme.colors.secondaryText : theme.colors.link
    }

    // Keep bottom divider and license/login labels at bottom of screen while remaining scrollable.
    // (Having these bits scrollable is important for landscape, being covered by keyboard, captcha appearance, small screen devices, etc.)
    private func adjustHeightOfSpacerAboveBottomDividerSoContentViewIsAtLeastHeightOfScrollView() {
        spacerAboveBottomDividerHeightConstrait.constant = 0
        scrollContainer.setNeedsLayout()
        scrollContainer.layoutIfNeeded()
        spacerAboveBottomDividerHeightConstrait.constant = max(0, scrollView.frame.size.height - scrollContainer.frame.size.height)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        adjustHeightOfSpacerAboveBottomDividerSoContentViewIsAtLeastHeightOfScrollView()
    }
}

extension EditSaveViewController: EditingFlowViewController {

}
