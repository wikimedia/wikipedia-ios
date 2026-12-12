@preconcurrency import WebKit
import CocoaLumberjackSwift
import WMF
import WMFComponents
import WMFData
import WMFNativeLocalizations

class SinglePageWebViewController: ThemeableViewController, WMFNavigationBarConfiguring {
    
    // MARK: - Nested Types
    
    final class DonateConfig {
        let url: URL
        let dataController: WMFDonateDataController
        weak var coordinatorDelegate: DonateCoordinatorDelegate?
        weak var loggingDelegate: WMFDonateLoggingDelegate?
        let completeButtonTitle: String

        internal init(url: URL, dataController: WMFDonateDataController, coordinatorDelegate: DonateCoordinatorDelegate?, loggingDelegate: WMFDonateLoggingDelegate?, completeButtonTitle: String) {
            self.url = url
            self.dataController = dataController
            self.coordinatorDelegate = coordinatorDelegate
            self.loggingDelegate = loggingDelegate
            self.completeButtonTitle = completeButtonTitle
        }
    }
    
    final class YiRLearnMoreConfig {
        let url: URL
        let slideLoggingID: String
        let donateButtonTitle: String
        var donateCoordinator: DonateCoordinator?
        
        internal init(url: URL, slideLoggingID: String, donateButtonTitle: String) {
            self.url = url
            self.slideLoggingID = slideLoggingID
            self.donateButtonTitle = donateButtonTitle
        }
    }
    
    final class StandardConfig {
        /// A native button shown over the page, for example to finish on the device what the page asks for.
        struct PageAction {
            let title: String
            /// Short text shown under the button.
            let hint: String?
            let handler: @MainActor () -> Void

            init(title: String, hint: String? = nil, handler: @escaping @MainActor () -> Void) {
                self.title = title
                self.hint = hint
                self.handler = handler
            }
        }

        let url: URL
        let useSimpleNavigationBar: Bool
        // The app router dismisses all presented views before it opens a link. Set this when the
        // page is presented on top of another modal flow that must stay open, such as Year in Review.
        let keepsLinksInPresentedStack: Bool
        /// Called after each page load. Returns the button to show, or nil to show only the page.
        let pageActionForLoadedPage: (@MainActor (WKWebView) async -> PageAction?)?

        internal init(url: URL, useSimpleNavigationBar: Bool, keepsLinksInPresentedStack: Bool = false, pageActionForLoadedPage: (@MainActor (WKWebView) async -> PageAction?)? = nil) {
            self.url = url
            self.useSimpleNavigationBar = useSimpleNavigationBar
            self.keepsLinksInPresentedStack = keepsLinksInPresentedStack
            self.pageActionForLoadedPage = pageActionForLoadedPage
        }
    }
    
    enum ConfigType {
        case donate(DonateConfig)
        case yirLearnMore(YiRLearnMoreConfig)
        case standard(StandardConfig)
    }
    
    // MARK: - Properties
    
    private let configType: ConfigType
    private var didReachThankYouPage = false
    
    private var loaded = false
    private var didHandleInitialNavigation = false
    private var pageAction: StandardConfig.PageAction?
    
    var useSimpleNavigationBar: Bool {
        switch configType {
        case .donate:
            return true
        case .yirLearnMore:
            return true
        case .standard(let config):
            return config.useSimpleNavigationBar
        }
    }
    
    private var url: URL {
        switch configType {
        case .donate(let config):
            return config.url
        case .yirLearnMore(let config):
            return config.url
        case .standard(let config):
            return config.url
        }
    }
    
    private lazy var webViewConfiguration: WKWebViewConfiguration = {
        let config = WKWebViewConfiguration()
        let controller = WKUserContentController()
        // hide mobile frontend header chrome
        let script = """
            let style = document.createElement('style')
            style.innerHTML = '.header-chrome { display: none; }'
            document.head.appendChild(style)
        """
        controller.addUserScript(PageUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        config.userContentController = controller
        config.applicationNameForUserAgent = "WikipediaApp"
        config.websiteDataStore = WKWebsiteDataStore.nonPersistent()
        return config
    }()

    private(set) lazy var webView: WKWebView = {
        let webView = WKWebView(frame: UIScreen.main.bounds, configuration: webViewConfiguration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        
#if WMF_ALPHA || WMF_EXPERIMENTAL
        webView.isInspectable = true
#endif
        
        return webView
    }()

    private lazy var overlayButtonContainer: UIView = {
        let contentView = UIView(frame: .zero)
        contentView.translatesAutoresizingMaskIntoConstraints = false
        contentView.backgroundColor = self.theme.colors.paperBackground
        return contentView
    }()
    
    private lazy var overlayHintLabel: UILabel = {
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.numberOfLines = 0
        label.textAlignment = .center
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    private var overlayHeightConstraint: NSLayoutConstraint?
    private var overlayButtonBottomConstraint: NSLayoutConstraint?

    private lazy var overlayButtonSpinner: UIActivityIndicatorView = {
        let activityIndicator = UIActivityIndicatorView(style: .medium)
        activityIndicator.translatesAutoresizingMaskIntoConstraints = false
        activityIndicator.hidesWhenStopped = true
        activityIndicator.color = .white
        return activityIndicator
    }()

    private lazy var overlayButton: UIButton = {
        let button = UIButton()
        button.translatesAutoresizingMaskIntoConstraints = false
        
        let title: String
        switch configType {
        case .donate(let config):
            button.setTitle(config.completeButtonTitle, for: .normal)
            button.titleLabel?.font = WMFFont.for(.body, compatibleWith: traitCollection)
        case .yirLearnMore(let config):
            button.setTitle(config.donateButtonTitle, for: .normal)
            button.titleLabel?.font = WMFFont.for(.body, compatibleWith: traitCollection)
        case .standard(let config):
            break
        }
        
        button.backgroundColor = self.theme.colors.link
        button.titleLabel?.textColor = .white
        button.layer.cornerRadius = 8
        
        button.addTarget(self, action: #selector(didTapOverlayButton), for: .touchUpInside)
        return button
    }()
    
    lazy var searchBarButtonItem: UIBarButtonItem = {
        let button = UIBarButtonItem(image: UIImage(named: "search"), style: .plain, target: self, action: #selector(userDidTapSearchButton))
        button.accessibilityLabel = CommonStrings.searchButtonAccessibilityLabel
        return button
    }()
    
    private var dataStore: MWKDataStore {
        return MWKDataStore.shared()
    }
    
    // MARK: - Lifecycle

    required init(configType: ConfigType, theme: Theme) {
        self.configType = configType
        super.init(nibName: nil, bundle: nil)
        self.theme = theme
        configureHidesBottomBarWhenPushed()
    }
    
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        
        view.wmf_addSubviewWithConstraintsToEdges(webView)

        if useSimpleNavigationBar {
            navigationItem.setRightBarButtonItems([], animated: false)
            navigationItem.titleView = nil
        } else {
            
        }

        copyCookiesFromSession()
    }
    
    
    private func configureNavigationBar() {
        
        var closeConfig: WMFLargeCloseButtonConfig? = nil
        
        if useSimpleNavigationBar {
            let titleConfig = WMFNavigationBarTitleConfig(title: "", customView: nil, alignment: .hidden)
            
            if navigationController?.viewControllers.first === self {
                closeConfig = WMFLargeCloseButtonConfig(imageType: .plainX, target: self, action: #selector(closeButtonTapped(_:)), alignment: .leading)

            }
            configureNavigationBar(titleConfig: titleConfig, closeButtonConfig: closeConfig, profileButtonConfig: nil, tabsButtonConfig: nil, searchBarConfig: nil, hideNavigationBarOnScroll: false)

        } else {
            let wButton = UIButton(type: .custom)
            wButton.setImage(UIImage(named: "W"), for: .normal)
            wButton.addTarget(self, action: #selector(wButtonTapped(_:)), for: .touchUpInside)
            
            let titleConfig = WMFNavigationBarTitleConfig(title: "", customView: wButton, alignment: .hidden)
            
            configureNavigationBar(titleConfig: titleConfig, closeButtonConfig: closeConfig, profileButtonConfig: nil, tabsButtonConfig: nil, searchBarConfig: nil, hideNavigationBarOnScroll: false)
            
            let safariItem = UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(tappedAction(_:)))
            navigationItem.setRightBarButtonItems([searchBarButtonItem, safariItem], animated: false)
            
            if let rightBarButtonItems = navigationItem.rightBarButtonItems {
                for item in rightBarButtonItems {
                    item.tintColor = theme.colors.primaryText
                }
            }
        }
    }
    
    @objc private func wButtonTapped(_ sender: UIButton) {
        navigationController?.popToRootViewController(animated: true)
    }

    var fetched = false

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        guard !loaded else {
            return
        }
        loaded = true
        load()
        
        configureNavigationBar()
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        
        switch configType {
        case .donate(let config):
            if config.url.isDonationURL {
                config.loggingDelegate?.handleDonateLoggingAction(.webViewFormDidAppear)
            }
        case .yirLearnMore:
            setupButtonOverlay()
        case .standard:
            break
        }
    }
    
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        
        switch configType {
        case .donate(let config):
            if didReachThankYouPage {
                config.loggingDelegate?.handleDonateLoggingAction(.webViewFormThankYouDidDisappear)
                config.coordinatorDelegate?.handleDonateAction(.webViewFormThankYouDidDisappear)
            }
        case .yirLearnMore:
            break
        case .standard:
            break
        }
    }
    
    public override var preferredContentSize: CGSize {
        get {
            return CGSize(width: 1400, height: 1400)
        } set {
            super.preferredContentSize = newValue
        }
    }
    
    // MARK: - Actions
    
    @objc func userDidTapSearchButton() {
        
        let searchVC = SearchViewController(source: .unknown)
        searchVC.dataStore = dataStore
        searchVC.theme = theme
        navigationController?.pushViewController(searchVC, animated: true)
    }
    
    @objc private func tappedAction(_ sender: UIBarButtonItem) {
        let activityViewController = UIActivityViewController(activityItems: [url], applicationActivities: [TUSafariActivity()])
        
        if let popover = activityViewController.popoverPresentationController {
            popover.barButtonItem = sender
            popover.permittedArrowDirections = .any
        }

        activityViewController.excludedActivityTypes = [.addToReadingList]
        present(activityViewController, animated: true)
    }
    
    @objc private func closeButtonTapped(_ sender: UIButton) {
        
        switch configType {
        case .donate:
            break
        case .yirLearnMore(let config):
            config.donateCoordinator = nil
        case .standard:
            break
        }
        
        navigationController?.dismiss(animated: true)
    }

    @objc private func didTapOverlayButton() {
        switch configType {
        case .donate(let config):
            config.loggingDelegate?.handleDonateLoggingAction(.webViewFormThankYouDidTapReturn)
            config.coordinatorDelegate?.handleDonateAction(.webViewFormThankYouDidTapReturn)
        case .yirLearnMore(let config):
            
            guard let navigationController else {
                return
            }
            
            let getDonateButtonGlobalRect: () -> CGRect = { [weak self] in
                return self?.overlayButtonContainer.frame ?? .zero
            }
            
            let coordinator = DonateCoordinator(
                navigationController: navigationController,
                source: .yearInReview(slideLoggingID: config.slideLoggingID),
                dataStore: dataStore,
                theme: theme,
                navigationStyle: .push,
                setLoadingBlock: { [weak self] isLoading in
                    self?.setOverlayButtonLoading(isLoading)
                }, getDonateButtonGlobalRect: getDonateButtonGlobalRect)
            coordinator.start()
            config.donateCoordinator = coordinator
        case .standard:
            pageAction?.handler()
        }
    }
    
    // MARK: - Private

    private static let overlayHeight: CGFloat = 90

    private func updatePageAction() {
        guard case .standard(let config) = configType,
              let pageActionForLoadedPage = config.pageActionForLoadedPage else {
            return
        }
        Task { [weak self] in
            guard let self else { return }
            let pageAction = await pageActionForLoadedPage(self.webView)
            self.pageAction = pageAction
            guard let pageAction else {
                self.overlayButtonContainer.isHidden = true
                self.webView.scrollView.contentInset.bottom = 0
                return
            }
            if self.overlayButtonContainer.superview == nil {
                self.setupButtonOverlay()
            }
            self.overlayButton.setTitle(pageAction.title, for: .normal)
            self.overlayButton.titleLabel?.font = WMFFont.for(.boldCallout, compatibleWith: self.traitCollection)
            if let hint = pageAction.hint {
                self.showOverlayHint(hint)
            }
            self.overlayButtonContainer.isHidden = false
            // Keep the end of the page, such as the field for the code, above the button.
            self.overlayButtonContainer.layoutIfNeeded()
            self.webView.scrollView.contentInset.bottom = max(Self.overlayHeight, self.overlayButtonContainer.frame.height)
        }
    }
    
    /// Shows a short text under the overlay button. The container grows to fit it.
    private func showOverlayHint(_ hint: String) {
        overlayHintLabel.text = hint
        overlayHintLabel.font = WMFFont.for(.footnote, compatibleWith: traitCollection)
        overlayHintLabel.textColor = theme.colors.secondaryText
        guard overlayHintLabel.superview == nil else {
            return
        }
        overlayButtonContainer.addSubview(overlayHintLabel)
        overlayHeightConstraint?.isActive = false
        overlayButtonBottomConstraint?.isActive = false
        NSLayoutConstraint.activate([
            overlayButton.heightAnchor.constraint(equalToConstant: Self.overlayHeight - 12 - 32),
            overlayHintLabel.topAnchor.constraint(equalTo: overlayButton.bottomAnchor, constant: 8),
            overlayHintLabel.leadingAnchor.constraint(equalTo: overlayButtonContainer.leadingAnchor, constant: 16),
            overlayHintLabel.trailingAnchor.constraint(equalTo: overlayButtonContainer.trailingAnchor, constant: -16),
            overlayHintLabel.bottomAnchor.constraint(equalTo: overlayButtonContainer.bottomAnchor, constant: -32)
        ])
    }

    private func copyCookiesFromSession() {
        let cookies = Session.sharedCookieStorage.cookies ?? []
        for cookie in cookies {
            webView.configuration.websiteDataStore.httpCookieStore
                .setCookie(cookie)
        }
    }

    private func load() {
        webView.load(URLRequest(url: url))
    }

    private func setupButtonOverlay() {
        webView.addSubview(overlayButtonContainer)
        overlayButtonContainer.addSubview(overlayButton)
        overlayButton.addSubview(overlayButtonSpinner)

        let bottom = overlayButtonContainer.bottomAnchor.constraint(equalTo: webView.bottomAnchor)
        let leading = overlayButtonContainer.leadingAnchor.constraint(equalTo: webView.leadingAnchor)
        let trailing = overlayButtonContainer.trailingAnchor.constraint(equalTo: webView.trailingAnchor)
        let height = overlayButtonContainer.heightAnchor.constraint(equalToConstant: Self.overlayHeight)

        let buttonTop = overlayButton.topAnchor.constraint(equalTo: overlayButtonContainer.topAnchor, constant: 12)
        let buttonLeading = overlayButton.leadingAnchor.constraint(equalTo: overlayButtonContainer.leadingAnchor, constant: 12)
        let buttonTrailing = overlayButton.trailingAnchor.constraint(equalTo: overlayButtonContainer.trailingAnchor, constant: -12)
        let buttonBottom = overlayButton.bottomAnchor.constraint(equalTo: overlayButtonContainer.bottomAnchor, constant: -32)
        
        let spinnerCenterX = overlayButtonSpinner.centerXAnchor.constraint(equalTo: overlayButton.centerXAnchor)
        let spinnerCenterY = overlayButtonSpinner.centerYAnchor.constraint(equalTo: overlayButton.centerYAnchor)

        overlayHeightConstraint = height
        overlayButtonBottomConstraint = buttonBottom

        webView.addConstraints([bottom, leading, trailing, height, buttonTop, buttonLeading, buttonTrailing, buttonBottom, spinnerCenterX, spinnerCenterY])
    }

    private func handleNavigation(with action: WKNavigationAction) -> Bool {
        guard didHandleInitialNavigation else {
            didHandleInitialNavigation = true
            return true
        }
        
        guard
            let relativeActionURL = action.request.url,
            let actionURL = URL(string: relativeActionURL.absoluteString, relativeTo: webView.url)?.absoluteURL else {
            return true
        }
        
        // Fake a donation if developer settings toggle is on
        if WMFDeveloperSettingsDataController.shared.bypassDonation,
           let host = actionURL.host(),
           host == "payments.wikimedia.org",
           let thankYouURL = URL(string: "https://thankyou.wikipedia.org/wiki/Thank_You/en?country=US") {
            
            // Skip to thank you page
            webView.load(URLRequest(url: thankYouURL))
            
            // Save fake donation
            saveDonationToLocalHistory(donationInfo: DonationInfo(amount: "1", country: "US", currency: "USD", isRecurring: false), dataController: WMFDonateDataController.shared)
            return false
        }
        
        if action.navigationType == .linkActivated {

            if case .standard(let config) = configType, config.keepsLinksInPresentedStack {
                return openLinkInPresentedStack(actionURL, config: config)
            }

            let legacyNavigateAction = { [weak self] in
                let userInfo: [AnyHashable : Any] = [RoutingUserInfoKeys.source: RoutingUserInfoSourceValue.inAppWebView.rawValue]
                self?.navigate(to: actionURL, userInfo: userInfo)
            }
            
            // first try to navigate using LinkCoordinator. If it fails, use the legacy approach.
            if let navigationController {
                let linkCoordinator = LinkCoordinator(navigationController: navigationController, url: actionURL, dataStore: dataStore, theme: theme, articleSource: .undefined)
                let success = linkCoordinator.start()
                guard success else {
                    legacyNavigateAction()
                    return false
                }
                
                return false
            }
            
            legacyNavigateAction()
            return false
        } else if action.navigationType == .other {
            
            switch configType {
            case .donate(let config):
                if actionURL.isThankYouDonationURL {
                    didReachThankYouPage = true
                    let parsedDonationInfo = parseThankYouURL(actionURL)
                    saveDonationToLocalHistory(donationInfo: parsedDonationInfo, dataController: config.dataController)
                    setupButtonOverlay()
                    config.loggingDelegate?.handleDonateLoggingAction(.webViewFormThankYouPageDidAppear)
                }
            case .yirLearnMore:
                break
            case .standard:
                break
            }
        }
        
        return true
    }

    /// Returns true to load the link in this web view, false when the link opens somewhere else.
    private func openLinkInPresentedStack(_ url: URL, config: StandardConfig) -> Bool {
        if isLinkToCurrentPageSection(url) {
            return true
        }

        guard let navigationController,
              url.scheme == "https" || url.scheme == "http" else {
            UIApplication.shared.open(url)
            return false
        }

        let linkCoordinator = LinkCoordinator(navigationController: navigationController, url: url, dataStore: dataStore, theme: theme, articleSource: .undefined)
        if linkCoordinator.start() {
            return false
        }

        let nextConfig = StandardConfig(url: url, useSimpleNavigationBar: config.useSimpleNavigationBar, keepsLinksInPresentedStack: true)
        let nextViewController = SinglePageWebViewController(configType: .standard(nextConfig), theme: theme)
        navigationController.pushViewController(nextViewController, animated: true)
        return false
    }

    private func isLinkToCurrentPageSection(_ url: URL) -> Bool {
        guard url.fragment != nil,
              let currentURL = webView.url,
              var linkComponents = URLComponents(url: url, resolvingAgainstBaseURL: false),
              var currentComponents = URLComponents(url: currentURL, resolvingAgainstBaseURL: false) else {
            return false
        }
        linkComponents.fragment = nil
        currentComponents.fragment = nil
        return linkComponents == currentComponents
    }

    // MARK: - Donate Config Logic

    func parseThankYouURL(_ url: URL) -> DonationInfo? {
        guard let urlComponents = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }

        let queryItems = urlComponents.queryItems ?? []
        let queryDict = Dictionary(uniqueKeysWithValues: queryItems.compactMap { item in
            (item.name, item.value)
        })

        guard let amount = queryDict["amount"],
              let country = queryDict["country"],
              let currency = queryDict["currency"] else {
            return nil
        }

        let isRecurring = queryDict["recurring"] == "true" || queryDict.keys.contains("recurring") && queryDict["recurring"] == nil

        let donationInfo = DonationInfo(amount: amount, country: country, currency: currency, isRecurring: isRecurring)

        return donationInfo
    }

    private func saveDonationToLocalHistory(donationInfo: DonationInfo?, dataController: WMFDonateDataController) {
        guard let donationInfo,
        let decimalAmount = Decimal(string: donationInfo.amount ?? String()),
                let currency = donationInfo.currency else {
            return
        }

        let donationType: WMFDonateLocalHistory.DonationType = donationInfo.isRecurring ? .recurring : .oneTime

        dataController.saveLocalDonationHistory(type: donationType, amount: decimalAmount, currencyCode: currency, isNative: false)
    }
    
    // MARK: - YiR Learn More Config Logic
        
    private func setOverlayButtonLoading(_ isLoading: Bool) {
        switch configType {
        case .donate:
            DDLogError("Unexpected config for setOverlayButtonLoading")
        case .yirLearnMore:
            
            if isLoading {
                overlayButton.titleLabel?.alpha = 0
                overlayButtonSpinner.startAnimating()
            } else {
                overlayButton.titleLabel?.alpha = 1
                overlayButtonSpinner.stopAnimating()
            }
            
            
        case .standard:
            DDLogError("Unexpected config for setOverlayButtonLoading")
        }
    }
    
    override func apply(theme: Theme) {
        super.apply(theme: theme)
        
        themeNavigationBarCustomCenteredTitleView()
        
        if let rightBarButtonItems = navigationItem.rightBarButtonItems {
            for item in rightBarButtonItems {
                item.tintColor = theme.colors.primaryText
            }
        }
    }
}

// MARK: - WKNavigationDelegate

extension SinglePageWebViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard handleNavigation(with: navigationAction) else {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }
    
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, preferences: WKWebpagePreferences, decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        guard handleNavigation(with: navigationAction) else {
            decisionHandler(.cancel, preferences)
            return
        }
        decisionHandler(.allow, preferences)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        DDLogWarn("Error loading single page - did fail provisional navigation: \(error)")
        WMFToastManager.sharedInstance.showErrorAlert(error as NSError, sticky: false, dismissPreviousToasts: true)
    }
    
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        DDLogWarn("Error loading single page: \(error)")

        // Avoid displaying "Plug-in handled load" noise to users.
        if (error as NSError).isPluginHandledLoadError {
            return
        }

        WMFToastManager.sharedInstance.showErrorAlert(error as NSError, sticky: false, dismissPreviousToasts: false)
    }
    
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        updatePageAction()
    }
}

// MARK: - WKUIDelegate

extension SinglePageWebViewController: WKUIDelegate {
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        
        let alertController = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        let action1 = UIAlertAction(title: CommonStrings.okTitle, style: .default) { _ in
            completionHandler(true)
        }
        let action2 = UIAlertAction(title: CommonStrings.cancelActionTitle, style: .default) { _ in
            completionHandler(false)
        }
        alertController.addAction(action1)
        alertController.addAction(action2)
        
        present(alertController, animated: true)
    }
}

private extension NSError {
  var isPluginHandledLoadError: Bool {
      domain == "WebKitErrorDomain" && code == 204
  }
}

struct DonationInfo {
    let amount: String?
    let country: String?
    let currency: String?
    let isRecurring: Bool
}
