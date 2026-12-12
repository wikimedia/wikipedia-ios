import UIKit
import WMFComponents
import WMFNativeLocalizations
import WMFTestKitchen

fileprivate enum WMFTwoFactorNextFirstResponderDirection: Int {
    case forward = 1
    case reverse = -1
}

fileprivate enum WMFTwoFactorTokenDisplayMode {
    case shortNumeric
    case shortAlphanumeric
    case longAlphaNumeric
}

class WMFTwoFactorPasswordViewController: WMFScrollViewController, UITextFieldDelegate, WMFDeleteBackwardReportingTextFieldDelegate, Themeable, WMFNavigationBarConfiguring {
    
    @IBOutlet fileprivate var titleLabel: UILabel!
    @IBOutlet fileprivate var subTitleLabel: UILabel!
    @IBOutlet fileprivate var tokenLabel: UILabel!
    @IBOutlet fileprivate var tokenAlertLabel: UILabel!
    @IBOutlet fileprivate var oathTokenFields: [ThemeableTextField]!
    @IBOutlet fileprivate var oathTokenFieldsStackView: UIStackView!
    @IBOutlet fileprivate var displayModeToggle: UILabel!
    @IBOutlet fileprivate var backupOathTokenField: ThemeableTextField!
    @IBOutlet fileprivate var loginButton: WMFAuthButton!
    
    fileprivate var theme = Theme.standard
    
    public var loginSuccessCompletion: (() -> Void)?
    
    public var userName:String?
    public var password:String?
    public var captchaID:String?
    public var captchaWord:String?
    
    var category: EventCategoryMEP?
    public var authInstrument: InstrumentImpl?
    
    @objc public var cancelAction: (() -> Void)?
    @objc public var mediaWikiMessage: String?

    private var isEmailAuth: Bool = false
    private var loggingElementId: String {
        isEmailAuth ? "2fa_email" : "2fa_oath"
    }
    
    private var loggingCustomActionSource: String? {
        isEmailAuth ? "email_verification_form" : "oath_verification_form"
    }

    @objc public func setDisplayModeToShortAlphanumeric() {
        isEmailAuth = true
    }

    @objc func emailCodeHelpTapped(_ recognizer: UITapGestureRecognizer) {
        let title = WMFLocalizedString("two-factor-email-code-not-received", value: "Didn't get the code?", comment: "Link on the email verification code screen. Tapping it explains what to do when the email with the code does not arrive.")
        let message = WMFLocalizedString("two-factor-email-code-not-received-help", value: "The code can take a few minutes to arrive. Check your spam folder, or send a new code.", comment: "Help shown when the user taps \"Didn't get the code?\" on the email verification code screen.")
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        // Only the automatic login can start over by itself; the manual login has the typed password and its own screen.
        if userName == nil || password == nil {
            let sendNewCodeTitle = WMFLocalizedString("two-factor-email-send-new-code", value: "Send a new code", comment: "Button in the help for an email verification code that did not arrive. Sends a new code to the user's email address.")
            alert.addAction(UIAlertAction(title: sendNewCodeTitle, style: .default) { [weak self] _ in
                self?.requestNewEmailCode(becauseCodeExpired: false)
            })
        }
        alert.addAction(UIAlertAction(title: CommonStrings.okTitle, style: .default))
        present(alert, animated: true)
    }

    @objc func displayModeToggleTapped(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else {
            return
        }
        switch displayMode {
        case .longAlphaNumeric:
            displayMode = .shortNumeric
        case .shortNumeric:
            displayMode = .longAlphaNumeric
        case .shortAlphanumeric:
            displayMode = .shortAlphanumeric
        }
    }

    fileprivate var displayMode: WMFTwoFactorTokenDisplayMode = .shortNumeric {
        didSet {
            switch displayMode {
            case .longAlphaNumeric:
                backupOathTokenField.isHidden = false
                oathTokenFieldsStackView.isHidden = true
                tokenLabel.text = WMFLocalizedString("field-backup-token-title", value:"Backup code", comment:"Title for backup token field")
                displayModeToggle.text = WMFLocalizedString("two-factor-login-with-regular-code", value:"Use verification code", comment:"Button text for showing text fields for normal two factor login")
            case .shortNumeric:
                backupOathTokenField.isHidden = true
                oathTokenFieldsStackView.isHidden = false
                tokenLabel.text = WMFLocalizedString("field-token-title", value:"Verification code", comment:"Title for token field")
                displayModeToggle.text = WMFLocalizedString("two-factor-login-with-backup-code", value:"Use one of your backup codes", comment:"Button text for showing text field for backup code two factor login")
            case .shortAlphanumeric:
                backupOathTokenField.isHidden = false
                oathTokenFieldsStackView.isHidden = true
                tokenLabel.text = WMFLocalizedString("field-backup-token-title-email", value:"Email code", comment:"Title for email token field")
            }
            oathTokenFields.forEach {$0.text = nil}
            backupOathTokenField.text = nil
            if isViewLoaded && (view.window != nil) {
                makeAppropriateFieldFirstResponder()
            }
        }
    }
    
    fileprivate func makeAppropriateFieldFirstResponder() {
        switch displayMode {
        case .longAlphaNumeric:
            backupOathTokenField?.becomeFirstResponder()
        case .shortNumeric:
            oathTokenFields.first?.becomeFirstResponder()
        case.shortAlphanumeric:
            backupOathTokenField?.becomeFirstResponder()
        }
    }
    
    @IBAction fileprivate func loginButtonTapped(withSender sender: UIButton) {
        authInstrument?.submitInteraction(action: "click", actionSource: loggingCustomActionSource, elementId: "login_button")
        save()
    }
    
    fileprivate func areRequiredFieldsPopulated() -> Bool {
        switch displayMode {
        case .longAlphaNumeric:
            guard backupOathTokenField.text.wmf_safeCharacterCount > 0 else {
                return false
            }
            return true
        case .shortNumeric:
            return oathTokenFields.first(where: { $0.text.wmf_safeCharacterCount == 0 }) == nil
        case .shortAlphanumeric:
            guard backupOathTokenField.text.wmf_safeCharacterCount > 0 else {
                return false
            }
            return true
        }
    }
    
    @IBAction func textFieldDidChange(_ sender: ThemeableTextField) {
        enableProgressiveButton(areRequiredFieldsPopulated())
        guard
            displayMode == .shortNumeric,
            sender.text.wmf_safeCharacterCount > 0
        else {
            return
        }
        // AutoFill, such as Passwords, types the code one digit at a time, like the keyboard. Send it when the last digit arrives.
        if sender === oathTokenFields.last, areRequiredFieldsPopulated() {
            save()
            return
        }
        makeNextTextFieldFirstResponder(currentTextField: sender, direction: .forward)
    }
    
    fileprivate func makeNextTextFieldFirstResponder(currentTextField: ThemeableTextField, direction: WMFTwoFactorNextFirstResponderDirection) {
        guard let index = oathTokenFields.firstIndex(of: currentTextField) else {
            return
        }
        let nextIndex = index + direction.rawValue
        guard
            nextIndex > -1,
            nextIndex < oathTokenFields.count
        else {
            return
        }
        oathTokenFields[nextIndex].becomeFirstResponder()
    }
    
    func wmf_deleteBackward(_ sender: WMFDeleteBackwardReportingTextField) {
        guard
            displayMode == .shortNumeric,
            sender.text.wmf_safeCharacterCount == 0
        else {
            return
        }
        makeNextTextFieldFirstResponder(currentTextField: sender, direction: .reverse)
    }
    
    func enableProgressiveButton(_ highlight: Bool) {
        loginButton.isEnabled = highlight
    }
    
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        enableProgressiveButton(false)
        configureNavigationBar()
    }
    
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        let actionContext = category.map { ["invoke_source": $0.invokeSource] }
        authInstrument?.submitInteraction(action: "impression", actionContext: actionContext)

        makeAppropriateFieldFirstResponder()
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        enableProgressiveButton(false)
    }
    
    private func configureNavigationBar() {
        let titleConfig = WMFNavigationBarTitleConfig(title: "", customView: nil, alignment: .hidden)
        
        let closeConfig = WMFLargeCloseButtonConfig(imageType: .plainX, target: self, action: #selector(closeButtonPushed(_:)), alignment: .leading)
        
        configureNavigationBar(titleConfig: titleConfig, closeButtonConfig: closeConfig, profileButtonConfig: nil, tabsButtonConfig: nil, searchBarConfig: nil, hideNavigationBarOnScroll: false)
    }
    
    fileprivate func allowedCharacterSet() -> CharacterSet {
        switch displayMode {
        case .longAlphaNumeric:
            return CharacterSet.init(charactersIn: " ").union(CharacterSet.alphanumerics)
        case .shortNumeric:
            return CharacterSet.decimalDigits
        case .shortAlphanumeric:
            return CharacterSet.init(charactersIn: " ").union(CharacterSet.alphanumerics)
        }
    }

    fileprivate func maxTextFieldCharacterCount() -> Int {
        // Presently backup tokens are 16 digit, but may contain spaces and their length 
        // may change in future, so for now just set a sensible upper limit.
        switch displayMode {
        case .longAlphaNumeric:
            return 24
        case .shortNumeric:
            return 1
        case .shortAlphanumeric:
            return 6
        }
    }
    
    func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
        // Disallow invalid characters.
        guard string.rangeOfCharacter(from: allowedCharacterSet().inverted) == nil else {
            return false
        }
        // Always allow backspace.
        guard string != "" else {
            return true
        }
        
        // Support numeric code pasting when showing individual digit UITextFields - i.e. when displayMode == .shortNumeric.
        // If displayMode == .shortNumeric 'string' has been verified to be comprised of decimal digits by this point.
        // Backup code (when displayMode == .longAlphaNumeric) pasting already works as-is because it uses a single UITextField.
        if displayMode == .shortNumeric && string.count == oathTokenFields.count {
            for (field, char) in zip(oathTokenFields, string) {
                field.text = String(char)
            }
            enableProgressiveButton(areRequiredFieldsPopulated())
            // A pasted code arrives at once. Send it right away.
            if areRequiredFieldsPopulated() {
                DispatchQueue.main.async { [weak self] in
                    self?.save()
                }
            }
            return false
        }
        
        // Enforce max count.
        let countIfAllowed = textField.text.wmf_safeCharacterCount + string.count
        return (countIfAllowed <= maxTextFieldCharacterCount())
    }
    
    func textFieldDidBeginEditing(_ textField: UITextField) {
        tokenAlertLabel.isHidden = true

        // In the storyboard we've set the text fields' to "Clear when editing begins", but
        // the "Editing changed" handler "textFieldDidChange" isn't called when this clearing
        // happens, so update progressive buttons' enabled state here too.
        enableProgressiveButton(areRequiredFieldsPopulated())
        
        authInstrument?.submitInteraction(action: "type", actionSource: loggingCustomActionSource, elementId: loggingElementId)
    }
    
    public func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        guard displayMode == .longAlphaNumeric else {
            return true
        }
        save()
        return true
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        titleLabel.text = WMFLocalizedString("two-factor-login-title", value:"Log in to your account", comment:"Title for two factor login interface")

        if isEmailAuth {
            displayMode = .shortAlphanumeric
            backupOathTokenField.textContentType = .oneTimeCode

            // Email codes have no backup codes, so the toggle link becomes the help for a code that did not arrive.
            displayModeToggle.text = WMFLocalizedString("two-factor-email-code-not-received", value: "Didn't get the code?", comment: "Link on the email verification code screen. Tapping it explains what to do when the email with the code does not arrive.")
            displayModeToggle.accessibilityTraits = .link
            displayModeToggle.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(emailCodeHelpTapped(_:))))

            loginButton.setTitle(WMFLocalizedString("two-factor-email-login-continue", value:"Continue log in", comment:"Button text for finishing email two factor login"), for: .normal)
            
            subTitleLabel.text = mediaWikiMessage ?? WMFLocalizedString("two-factor-email-login-instructions", value:"Please enter email verification code", comment:"Instructions for email two factor login interface")
        } else {

            oathTokenFields.sort { $0.tag < $1.tag }

            oathTokenFields.forEach {
                $0.rightViewMode = .never
                $0.textAlignment = .center
            }
            // Lets iOS suggest the code from Passwords. It goes into the first field, and the paste handling fills the others.
            oathTokenFields.first?.textContentType = .oneTimeCode

            // Cast fields once here to set 'deleteBackwardDelegate' rather than casting everywhere else UITextField is expected.
            if let fields = oathTokenFields as? [WMFDeleteBackwardReportingTextField] {
                fields.forEach {$0.deleteBackwardDelegate = self}
            } else {
                assertionFailure("Underlying oathTokenFields from storyboard were expected to be of type 'WMFDeleteBackwardReportingTextField'.")
            }

            loginButton.setTitle(WMFLocalizedString("two-factor-login-continue", value:"Continue log in", comment:"Button text for finishing two factor login"), for: .normal)
            subTitleLabel.text = mediaWikiMessage ?? WMFLocalizedString("two-factor-login-instructions", value:"Please enter two factor verification code", comment:"Instructions for two factor login interface")

            displayMode = .shortNumeric

            displayModeToggle.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(displayModeToggleTapped(_:))))
        }

        view.wmf_configureSubviewsForDynamicType()
        
        apply(theme: theme)
    }
    
    @objc func closeButtonPushed(_ : UIBarButtonItem) {
        authInstrument?
            .submitInteraction(action: "click", actionSource: loggingCustomActionSource, elementId: "cancel")
        dismiss(animated: true) { [weak self] in
            self?.cancelAction?()
        }
    }
    
    fileprivate func token() -> String {
        switch displayMode {
        case .longAlphaNumeric:
            return backupOathTokenField.text!
        case .shortNumeric:
            return oathTokenFields.reduce("", { $0 + ($1.text ?? "") })
        case .shortAlphanumeric:
            return backupOathTokenField.text!
        }
    }
    
    fileprivate func save() {
        wmf_hideKeyboard()
        tokenAlertLabel.isHidden = true
        enableProgressiveButton(false)
        
        guard
            let userName = userName,
            let password = password
        else {
            
            // This case likely happens when we're trying to autologin in the background. Try to log in with saved credentials.
            let token = token()
            MWKDataStore.shared().authenticationManager.loginWithSavedCredentials(emailToken: token, oathToken: token, backgroundAuthInstrument: authInstrument) { [weak self] result in
                guard let self else { return }
                switch result {
                case .success:
                    self.loginSuccessCompletion?()
                    self.dismiss(animated: true)
                case .failure(let error):
                    self.showSavedCredentialsLoginFailure(error)
                }
            }
            return
        }

        WMFToastManager.sharedInstance.showToast(WMFLocalizedString("account-creation-logging-in", value:"Logging in...", comment:"Alert shown after account successfully created and the user is being logged in automatically. {{Identical|Logging in}}"), sticky: true, dismissPreviousToasts: true, tapCallBack: nil)

        MWKDataStore.shared().authenticationManager.login(username: userName, password: password, retypePassword: nil, oathToken: token(), emailAuthCode: token(), captchaID: captchaID, captchaWord: captchaWord) { [weak self] (loginResult) in // check if it's valid for email token formatting
            
            guard let self else { return }
            
            switch loginResult {
            case .success:
                self.loginSuccessCompletion?()
                let loggedInMessage = String.localizedStringWithFormat(WMFLocalizedString("main-menu-account-title-logged-in", value:"Logged in as %1$@", comment:"Header text used when account is logged in. %1$@ will be replaced with current username."), userName)

                WMFToastManager.sharedInstance.showToast(loggedInMessage, sticky: false, dismissPreviousToasts: true, tapCallBack: nil)
                
                var actionContext: [String: String]? = nil
                if let category {
                    actionContext = ["invoke_source": category.invokeSource]
                }
                self.authInstrument?.submitInteraction(action: "success", actionSource: self.loggingCustomActionSource, actionContext: actionContext)

                let presenter = self.presentingViewController
                self.dismiss(animated: true, completion: {
                    presenter?.wmf_showEnableReadingListSyncPanel(theme: self.theme, oncePerLogin: true)
                })
            case .failure(let error):
                                
                if let error = error as? WMFAccountLoginError {
                    
                    defer {
                        self.authInstrument?.submitInteraction(action: "error", actionSource: loggingCustomActionSource, actionContext: ["validation_error": error.testKitchenValidationError])
                    }
                    
                    switch error {
                    case .temporaryPasswordNeedsChange:
                        WMFToastManager.sharedInstance.dismissCurrentToast()
                        self.showChangeTempPasswordViewController()
                        return
                    case .wrongToken:
                        self.tokenAlertLabel.text = error.localizedDescription
                        self.tokenAlertLabel.isHidden = false
                        WMFToastManager.sharedInstance.dismissCurrentToast()
                        return
                    default:
                        break
                    }
                    
                    self.enableProgressiveButton(true)
                    WMFToastManager.sharedInstance.showErrorAlert(error as NSError, sticky: true, dismissPreviousToasts: true, tapCallBack: nil)
                    self.oathTokenFields.forEach {$0.text = nil}
                    self.backupOathTokenField.text = nil
                    self.makeAppropriateFieldFirstResponder()
                } else {
                    self.authInstrument?.submitInteraction(action: "error", actionSource: loggingCustomActionSource, actionContext: ["code": error.logDescription])
                }
            }
        }
    }
    
    /// A failed answer in the automatic login. The authentication manager has already logged out
    /// or asked the user to log in again when needed; this screen only shows what happened.
    private func showSavedCredentialsLoginFailure(_ error: Error) {
        switch WMFAuthenticationManager.backgroundLoginFailureResponse(for: error) {
        case .askForEmailCode, .askForOathToken:
            // The server asks for the code again: the code was wrong or expired.
            showInvalidCode(message: (error as? WMFAccountLoginError)?.errorDescription)
        case .retryLater:
            if case WMFAccountLoginError.wrongToken = error {
                showInvalidCode(message: nil)
            } else {
                enableProgressiveButton(true)
                WMFToastManager.sharedInstance.showErrorAlert(error as NSError, sticky: true, dismissPreviousToasts: true, tapCallBack: nil)
            }
        case .startOver:
            requestNewEmailCode(becauseCodeExpired: true)
        case .askToLogIn, .logOutPasswordRejected, .logOut:
            dismiss(animated: true)
        }
    }

    /// Starts the automatic login again. For an email code, the server sends a new code.
    private func requestNewEmailCode(becauseCodeExpired: Bool) {
        wmf_hideKeyboard()
        tokenAlertLabel.isHidden = true
        enableProgressiveButton(false)
        MWKDataStore.shared().authenticationManager.loginWithSavedCredentials(isRequestingNewCode: true, backgroundAuthInstrument: authInstrument) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                self.loginSuccessCompletion?()
                self.dismiss(animated: true)
            case .failure(WMFAccountLoginError.needsEmailAuthToken(let message)) where message?.code == Self.emailCodeSentMessageCode:
                self.subTitleLabel.text = message?.text ?? self.subTitleLabel.text
                self.oathTokenFields.forEach { $0.text = nil }
                self.backupOathTokenField.text = nil
                let codeSent = becauseCodeExpired
                    ? WMFLocalizedString("two-factor-email-code-expired-new-code-sent", value: "This code expired. We sent a new code to your email.", comment: "Shown on the email verification code screen when the code expired and a new one was sent.")
                    : WMFLocalizedString("two-factor-email-new-code-sent", value: "We sent a new code to your email.", comment: "Shown on the email verification code screen after the user asked for a new code.")
                WMFToastManager.sharedInstance.showToast(codeSent, sticky: false, dismissPreviousToasts: true, tapCallBack: nil)
                self.makeAppropriateFieldFirstResponder()
            case .failure(let error):
                if WMFAuthenticationManager.backgroundLoginFailureResponse(for: error) == .startOver {
                    // Starting over failed the same way: do not loop.
                    self.enableProgressiveButton(true)
                    WMFToastManager.sharedInstance.showErrorAlert(error as NSError, sticky: true, dismissPreviousToasts: true, tapCallBack: nil)
                } else {
                    // For example "Too many emails requested", or the code for a two-factor app.
                    self.showSavedCredentialsLoginFailure(error)
                }
            }
        }
    }

    /// The message code of the server's first request for an email code. A different code is an error, such as too many emails.
    private static let emailCodeSentMessageCode = "emailauth-login-message"

    private func showInvalidCode(message: String?) {
        tokenAlertLabel.text = message ?? WMFAccountLoginError.wrongToken(nil).localizedDescription
        tokenAlertLabel.isHidden = false
        oathTokenFields.forEach { $0.text = nil }
        backupOathTokenField.text = nil
        makeAppropriateFieldFirstResponder()
    }

    func showChangeTempPasswordViewController() {
        guard
            let presenter = presentingViewController,
            let changePasswordVC = WMFChangePasswordViewController.wmf_initialViewControllerFromClassStoryboard()
        else {
            assertionFailure("Expected view controller(s) not found")
            return
        }
        changePasswordVC.apply(theme: theme)
        dismiss(animated: true, completion: {
            changePasswordVC.userName = self.userName
            let navigationController = WMFComponentNavigationController(rootViewController: changePasswordVC, modalPresentationStyle: .overFullScreen)
            presenter.present(navigationController, animated: true, completion: nil)
        })
    }
    
    func apply(theme: Theme) {
        self.theme = theme
        guard viewIfLoaded != nil else {
            return
        }
        
        view.backgroundColor = theme.colors.paperBackground
        view.tintColor = theme.colors.link
        
        tokenAlertLabel.textColor = theme.colors.error
        
        var fields = oathTokenFields ?? []
        fields.append(backupOathTokenField)
        
        for textField in fields {
            textField.apply(theme: theme)
        }
        
        titleLabel.textColor = theme.colors.primaryText
        tokenLabel.textColor = theme.colors.secondaryText
        
        displayModeToggle.textColor = theme.colors.link
        subTitleLabel.textColor = theme.colors.secondaryText
        
        loginButton.apply(theme: theme)
    }
}
