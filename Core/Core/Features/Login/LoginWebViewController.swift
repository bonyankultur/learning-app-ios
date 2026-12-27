//
// This file is part of Canvas.
// Copyright (C) 2018-present  Instructure, Inc.
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU Affero General Public License as
// published by the Free Software Foundation, either version 3 of the
// License, or (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU Affero General Public License for more details.
//
// You should have received a copy of the GNU Affero General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.
//

import UIKit
@preconcurrency import WebKit

public enum AuthenticationMethod {
    case normalLogin
    case canvasLogin
    case siteAdminLogin
    case manualOAuthLogin
}

public class LoginWebViewController: UIViewController, ErrorViewController {
    var mobileVerifyModel: APIVerifyClient?
    var mdmLogin: MDMLogin?
    var host = ""
    var authenticationProvider: String?
    var method = AuthenticationMethod.normalLogin
    var pairingCode: String?
    /// If this block has a value then when the login finishes the session object will be passed through this,
    /// otherwise the regular login flow will be invoked.
    var loginCompletion: ((LoginSession) -> Void)?
    lazy var webView: WKWebView = {
        let configuration = WKWebViewConfiguration()
        // Each login page starts with an empty store of its own. The shared login keeps its session only in cookies, so the page
        // always asks for name and password, and nobody comes back into the account of the person before them.
        configuration.websiteDataStore = .nonPersistent()
        return WKWebView(frame: UIScreen.main.bounds, configuration: configuration)
    }()

    private let progressView = UIProgressView()
    private let indeterminateLoadingIndicator = CircleProgressView()
    private let env = AppEnvironment.shared
    private weak var loginDelegate: LoginDelegate?
    private var task: APITask?
    private var hasLoadedPage = false
    private var hasAppeared = false
    private var loadObservation: NSKeyValueObservation?
    private var themeColorObservation: NSKeyValueObservation?
    private var progressTop: NSLayoutConstraint?

    /// The colour that the page gives for the edges of the screen. Such a page goes to all four edges and keeps its own texts free of the clock.
    /// Any other page stays below the bar.
    private var pageColor: UIColor?
    /// What the page says about itself. A theme colour alone is no sign: Canvas's own pages have one too, and their top would be behind the bar.
    private var pageGoesToTheEdges = false
    private lazy var edgeConstraints = [
        webView.topAnchor.constraint(equalTo: view.topAnchor),
        webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        webView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
    ]
    private lazy var safeAreaConstraints = [
        webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
        webView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        webView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
        webView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor)
    ]

    /// The clock and the battery stand on the page, so the page decides their colour, and not light or dark mode. Before iOS 26 they stand on
    /// the bar.
    public override var preferredStatusBarStyle: UIStatusBarStyle {
        guard #available(iOS 26, *), let pageColor else { return .default }
        return pageColor.contrast(against: .black) > pageColor.contrast(against: .white) ? .darkContent : .lightContent
    }

    deinit {
        task?.cancel()
    }

    public static func create(
        authenticationProvider: String? = nil,
        mdmLogin: MDMLogin? = nil,
        loginDelegate: LoginDelegate?,
        method: AuthenticationMethod,
        pairingCode: String? = nil
    ) -> LoginWebViewController {
        let controller = LoginWebViewController()
        controller.authenticationProvider = authenticationProvider
        let school = SchoolLogin.current
        controller.host = school?.host ?? ""
        controller.mobileVerifyModel = school?.client
        controller.mdmLogin = mdmLogin
        controller.loginDelegate = loginDelegate
        controller.method = method
        controller.pairingCode = pairingCode
        return controller
    }

    // MARK: - ViewController Lifecycle

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .backgroundLightest
        SchoolTelemetry.cover(view)
        setupNavigationItem()
        setupWebView()
        setupProgressView()
        setupIndeterminateLoadingIndicator()

        loadLoginWebRequest()
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(false, animated: true)
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // A key must find this page also before the person has touched a field. Later it could disturb a password that iOS fills in.
        if !hasAppeared, !WebFormFocus.hasKeyboard(webView) { becomeFirstResponder() }
        hasAppeared = true
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Without the bar of the navigation, the safe area ends at the clock. A sheet has no clock, and there the line stands below the bar.
        let clock = navigationController?.view.safeAreaInsets.top ?? 0
        progressTop?.constant = clock > 0 ? clock : view.safeAreaInsets.top
    }

    // MARK: - Keyboard

    public override var canBecomeFirstResponder: Bool { true }

    public override var keyCommands: [UIKeyCommand]? {
        guard isPageInFront else { return super.keyCommands }
        return WebFormFocus.keyCommands(next: #selector(focusNextField), previous: #selector(focusPreviousField))
    }

    /// False while a message, another page or the error of a load is over the login.
    private var isPageInFront: Bool {
        viewIfLoaded?.window != nil
            && presentedViewController == nil
            && (navigationController == nil || navigationController?.topViewController === self)
            && !view.subviews.contains { $0 is LoadErrorView }
    }

    @objc func focusNextField() {
        if isPageInFront { WebFormFocus.move(isForward: true, in: webView) }
    }

    @objc func focusPreviousField() {
        if isPageInFront { WebFormFocus.move(isForward: false, in: webView) }
    }

    // MARK: - Private Methods

    /// Only the buttons of the bar float over the page. They always leave the login, also from the second page of a login.
    private func setupNavigationItem() {
        // Before iOS 26 the text of the buttons has a colour that needs the ground of the bar.
        guard #available(iOS 26, *) else { return }
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        navigationItem.standardAppearance = appearance
        navigationItem.compactAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
        navigationItem.compactScrollEdgeAppearance = appearance
    }

    private func setupWebView() {
        view.addSubview(webView)
        webView.translatesAutoresizingMaskIntoConstraints = false
        // Our own login page comes first and goes to the edges, so nothing moves when it is there.
        NSLayoutConstraint.activate(edgeConstraints)
        extendedLayoutIncludesOpaqueBars = true
        // The page knows the safe area. With the space of the system, it would get a white bar at the top and at the bottom.
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        // The system would draw a pale veil over the picture, behind the buttons.
        if #available(iOS 26, *) { webView.scrollView.topEdgeEffect.isHidden = true }
        webView.accessibilityIdentifier = "LoginWeb.webView"
        webView.backgroundColor = .backgroundLightest
        webView.underPageBackgroundColor = .backgroundLightest
        // Until the first page is there, a web view would be white in dark mode too.
        webView.isOpaque = false
        webView.customUserAgent = UserAgent.safari.description
        webView.navigationDelegate = self
        webView.uiDelegate = self
        WebFormFocus.install(in: webView)
        webView.handle("selfRegistrationError") { [weak self] _ in performUIUpdate {
            self?.showAlert(
                title: String(localized: "Self Registration Not Allowed", bundle: .core),
                message: String(localized: "Contact your school to create an account.", bundle: .core)
            )
        } }
        observeThemeColor()
    }

    private func observeThemeColor() {
        // Between two pages there is no colour for a moment. The page must not jump then, so only the answer of the new page takes it away.
        themeColorObservation = webView.observe(\.themeColor, options: .new) { [weak self] _, _ in
            performUIUpdate { self?.useThemeColor() }
        }
        webView.handle("pageGoesToTheEdges") { [weak self] message in
            let answer = message.body as? Bool == true
            performUIUpdate {
                self?.pageGoesToTheEdges = answer
                if answer { self?.useThemeColor() } else { self?.usePageColor(nil) }
            }
        }
        // This runs before the pictures of the page are there. The end of the load would be too late, and the page would jump under the finger.
        webView.addScript("""
        window.webkit.messageHandlers.pageGoesToTheEdges.postMessage(
            [...document.querySelectorAll('meta[name="viewport"]')].some(meta => meta.content.replaceAll(' ', '').includes('viewport-fit=cover'))
            && [...document.querySelectorAll('meta[name="theme-color"]')].some(meta => !meta.media || matchMedia(meta.media).matches)
        )
        """)
    }

    /// The colour and the answer of the page come in any order.
    private func useThemeColor() {
        guard pageGoesToTheEdges, let color = webView.themeColor else { return }
        usePageColor(color)
    }

    func usePageColor(_ color: UIColor?) {
        pageColor = color
        NSLayoutConstraint.deactivate(color == nil ? edgeConstraints : safeAreaConstraints)
        NSLayoutConstraint.activate(color == nil ? safeAreaConstraints : edgeConstraints)
        setNeedsStatusBarAppearanceUpdate()
    }

    private func setupIndeterminateLoadingIndicator() {
        indeterminateLoadingIndicator.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(indeterminateLoadingIndicator)
        indeterminateLoadingIndicator.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor).isActive = true
        indeterminateLoadingIndicator.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor).isActive = true
        indeterminateLoadingIndicator.widthAnchor.constraint(equalToConstant: 40).isActive = true
        indeterminateLoadingIndicator.heightAnchor.constraint(equalToConstant: 40).isActive = true
        indeterminateLoadingIndicator.startAnimating()
    }

    private func hideIndeterminateLoadingIndicator() {
        UIView.animate(withDuration: 0.3) { [indeterminateLoadingIndicator] in
            indeterminateLoadingIndicator.alpha = 0
        } completion: { [indeterminateLoadingIndicator] _ in
            indeterminateLoadingIndicator.stopAnimating()
        }
    }

    private func setupProgressView() {
        view.addSubview(progressView)
        progressView.pin(inside: view, leading: 0, trailing: 0, top: nil, bottom: nil)
        progressTop = progressView.topAnchor.constraint(equalTo: view.topAnchor)
        progressTop?.isActive = true
        progressView.progress = 0
        progressView.progressTintColor = Brand.shared.primary
        loadObservation = webView.observe(\.estimatedProgress, options: .new) { [weak self] webView, _ in
            guard let progressView = self?.progressView else { return }
            let newValue = Float(webView.estimatedProgress)
            progressView.setProgress(newValue, animated: newValue >= progressView.progress)
            guard newValue >= 1 else { return }
            UIView.animate(withDuration: 0.3, animations: {
                progressView.alpha = 0
            }, completion: { _ in
                progressView.isHidden = true
            })
        }
    }

    private func loadLoginWebRequest() {
        guard let verify = mobileVerifyModel, let url = verify.base_url, let clientID = verify.client_id else {
            SchoolTelemetry.loginFailed(.loginPage)
            showLoadError()
            return
        }

        let requestable = LoginWebRequest(authMethod: method, clientID: clientID, provider: authenticationProvider)
        if var request = try? requestable.urlRequest(relativeTo: url, accessToken: nil, actAsUserID: nil) {
            request.timeoutInterval = 30
            webView.load(request)
        }
    }

    private func showSelfRegistration(pairingCode: String) {
        webView.evaluateJavaScript("""
        function showSelfRegistration() {
            var meta = document.createElement('meta')
            meta.name = 'viewport'
            meta.content = 'initial-scale=1, minimum-scale=1, maximum-scale=1, user-scalable=no'
            var head = document.querySelector('head')
            head.appendChild(meta)

            let registerLink = document.querySelector('a#register_link')
            if (registerLink) {
                registerLink.click()
                return
            }
            let enrollLink = document.querySelector('a[data-template="newParentDialog"]') || document.querySelector('#coenrollment_link a') || document.querySelector('a#signup_parent')
            if (!enrollLink) {
                window.webkit.messageHandlers.selfRegistrationError.postMessage('')
                return
            }
            enrollLink.click()
            document.querySelector('input#pairing_code').value = \(CoreWebView.jsString(pairingCode))
            document.querySelector('.ui-dialog-titlebar-close').style.display = 'none'
            document.querySelector('.ui-dialog-buttonpane button.dialog_closer').style.display = 'none'
            let content = document.querySelector('.ui-dialog-content')
            let height = `${parseInt(content.style.height) - \(view.frame.origin.y)}px`
            content.style.height = height
            document.querySelector('.ui-widget-overlay').style.height = height
        }
        showSelfRegistration()
        """)
    }

    private func showLoadError(_ error: Error? = nil) {
        hideIndeterminateLoadingIndicator()
        guard !hasLoadedPage else {
            // The login page stays, with what the person has typed.
            return showError(message: NSError.noAnswerText)
        }
        LoadErrorView.update(in: view, isShown: true, error: error) { [weak self] in
            self?.indeterminateLoadingIndicator.alpha = 1
            self?.indeterminateLoadingIndicator.startAnimating()
            self?.loadLoginWebRequest()
        }
    }
}

// MARK: - WKNavigationDelegate

extension LoginWebViewController: WKNavigationDelegate {
    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return decisionHandler(.allow)
        }

        if components.scheme == "about" && components.path == "blank" {
            return decisionHandler(.cancel)
        }

        // Wait for authentication code
        if let mobileVerify = mobileVerifyModel,
           let baseURL = mobileVerify.base_url,
           let code = MobileVerify.getAuthenticationCode(client: mobileVerify, url: url) {

            task?.cancel()
            task = API().makeRequest(PostLoginOAuthRequest(client: mobileVerify, code: code)) { [weak self] (response, _, error) in performUIUpdate {
                guard let self = self else { return }
                guard let token = response, error == nil else {
                    SchoolTelemetry.loginFailed(.token, error: error)
                    self.showError(error ?? NSError.internalError())
                    return
                }
                SchoolTelemetry.loginDone()
                let session = LoginSession(
                    accessToken: token.access_token,
                    baseURL: baseURL,
                    expiresAt: token.expires_in.flatMap { Clock.now + $0 },
                    locale: token.user.effective_locale,
                    refreshToken: token.refresh_token,
                    userID: token.user.id.value,
                    userName: token.user.name,
                    clientID: mobileVerify.client_id,
                    clientSecret: mobileVerify.client_secret,
                    canvasRegion: token.canvas_region
                )

                if let completion = self.loginCompletion {
                    completion(session)
                } else {
                    self.env.router.show(LoadingViewController.create(), from: self)
                    self.loginDelegate?.userDidLogin(session: session)
                }
            } }
            return decisionHandler(.cancel)
        } else if components.queryItems?.first(where: { $0.name == "error" })?.value == "access_denied" {
            // access_denied is the only currently implemented error code
            // https://canvas.instructure.com/doc/api/file.oauth.html#oauth2-flow-2
            SchoolTelemetry.loginFailed(.loginPage, reason: .refused)
            self.showAlert(title: nil, message: String(localized: "Authentication failed. Most likely the user denied the request for access.", bundle: .core))
            return decisionHandler(.cancel)
        }
        decisionHandler(.allow)
    }

    public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        progressView.alpha = 1
        progressView.isHidden = false
    }

    /** A navigation inside the main frame failed. */
    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        // In case we cancel a navigation we receive a "Frame load interrupted" error, we can ignore that.
        // A new load ends the one before it, and that is no fault either.
        if error.isFrameLoadInterrupted || (error as NSError).code == NSURLErrorCancelled {
            return
        }

        // Only the code of the error goes to the school, never the address.
        SchoolTelemetry.loginFailed(.loginPage, error: error)
        showLoadError(error)
    }

    /// From here on, the person sees a page.
    public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        hasLoadedPage = true
        LoadErrorView.update(in: view, isShown: false) {}
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        hideIndeterminateLoadingIndicator()
        // A page without a colour of its own has black text, so it needs the white ground of a web view.
        webView.isOpaque = true

        if let login = mdmLogin {
            mdmLogin = nil
            webView.evaluateJavaScript("""
            const form = document.querySelector('#login_form')
            form.querySelector('[type=email],[type=text]').value = \(CoreWebView.jsString(login.username))
            form.querySelector('[type=password]').value = \(CoreWebView.jsString(login.password))
            form.submit()
            """)
        } else if let pairingCode = pairingCode {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.showSelfRegistration(pairingCode: pairingCode)
            }
        }
    }

    public func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard [NSURLAuthenticationMethodNTLM, NSURLAuthenticationMethodHTTPBasic].contains(challenge.protectionSpace.authenticationMethod) else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        performUIUpdate {
            let alert = UIAlertController(title: String(localized: "Login", bundle: .core), message: nil, preferredStyle: .alert)
            alert.addTextField { textField in
                textField.placeholder = String(localized: "Username", bundle: .core)
            }
            alert.addTextField { textField in
                textField.placeholder = String(localized: "Password", bundle: .core)
                textField.isSecureTextEntry = true
            }
            alert.addAction(AlertAction(String(localized: "Cancel", bundle: .core), style: .cancel) { _ in
                completionHandler(.performDefaultHandling, nil)
            })
            alert.addAction(AlertAction(String(localized: "OK", bundle: .core), style: .default) { _ in
                if let username = alert.textFields?.first?.text, let password = alert.textFields?.last?.text {
                    let credential = URLCredential(user: username, password: password, persistence: .forSession)
                    completionHandler(.useCredential, credential)
                }
            })
            self.env.router.show(alert, from: self, options: .modal())
        }
    }
}

// MARK: - WKUIDelegate

extension LoginWebViewController: WKUIDelegate {
    public func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame?.isMainFrame != true {
            webView.load(navigationAction.request)
        }
        return nil
    }
}
