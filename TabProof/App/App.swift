import UIKit
import WebKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let way = ProcessInfo.processInfo.environment["PAGE"].flatMap(Way.init) ?? .tap
        window = UIWindow(windowScene: scene)
        window?.rootViewController = UINavigationController(rootViewController: WebPage(way: way))
        window?.makeKeyAndVisible()
    }
}

/// How the first field gets the focus after the first Tab.
enum Way: String {
    /// A finger, and no command of ours. All keys work then, so it shows how a healthy page looks.
    case tap
    /// The web view takes the keyboard, then the script chooses the field.
    case keyboardFirst
    /// The script alone.
    case scriptOnly
    /// The script, and the keyboard after its answer.
    case scriptFirst
    /// The page around it gives the keyboard away before the web view takes it.
    case giveAway
    /// The page around the web view never has the keyboard. Is the command heard at all then?
    case neverOurs
    /// As the first one, and the web page itself does the step for Tab and the sending for Enter.
    case pageHelps
}

final class WebPage: UIViewController, WKScriptMessageHandler {
    private let way: Way
    private let webView = WKWebView()
    private let pageLabel = UILabel()
    private let appLabel = UILabel()
    private var hasAppeared = false
    private var callCount = 0

    init(way: Way) {
        self.way = way
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override var canBecomeFirstResponder: Bool { way != .neverOurs && way != .tap }

    override var keyCommands: [UIKeyCommand]? {
        way == .tap ? nil : WebFirstTab.keyCommands(for: webView, action: #selector(chooseFirstField))
    }

    @objc private func chooseFirstField() {
        callCount += 1
        switch way {
        case .tap: break
        case .keyboardFirst, .neverOurs, .pageHelps: WebFirstTab.chooseFirstField(in: webView)
        case .scriptOnly: webView.evaluateJavaScript(WebFirstTab.script)
        case .scriptFirst: webView.evaluateJavaScript(WebFirstTab.script) { [webView] _, _ in webView.becomeFirstResponder() }
        case .giveAway:
            resignFirstResponder()
            WebFirstTab.chooseFirstField(in: webView)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !hasAppeared, canBecomeFirstResponder { becomeFirstResponder() }
        hasAppeared = true
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        for (label, name) in [(pageLabel, "page"), (appLabel, "app")] {
            label.accessibilityIdentifier = name
            label.text = "nothing"
            label.numberOfLines = 0
        }
        let stack = UIStackView(arrangedSubviews: [pageLabel, appLabel, webView])
        stack.axis = .vertical
        stack.frame = view.bounds.insetBy(dx: 0, dy: 100)
        stack.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(stack)
        webView.configuration.userContentController.add(self, name: "state")
        webView.loadHTMLString(Self.html(helps: way == .pageHelps), baseURL: nil)
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.tellAboutTheApp() }
    }

    /// Who has the keyboard, who has the focus of the system for a keyboard, and what our command did.
    private func tellAboutTheApp() {
        guard let window = view.window else { return }
        let responder = isFirstResponder ? "ourPage" : Self.firstResponder(in: window).map { "\(type(of: $0))" } ?? "nobody"
        let focused = UIFocusSystem.focusSystem(for: window)?.focusedItem.map { "\(type(of: $0))" } ?? "nothing"
        let isOffered = keyCommands?.isEmpty == false
        appLabel.text = "keyboard=\(responder) systemFocus=\(focused) commandOffered=\(isOffered) commandCalls=\(callCount)"
    }

    private static func firstResponder(in view: UIView) -> UIView? {
        view.isFirstResponder ? view : view.subviews.lazy.compactMap(firstResponder).first
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        pageLabel.text = message.body as? String
    }

    private static func html(helps: Bool) -> String {
        """
        <!doctype html><meta name="viewport" content="width=device-width">
        <form>
            <p><input id="one" aria-label="one"><p><input id="two" aria-label="two" type="password">
            <p><button id="send">send</button>
        </form>
        <script>
        let sent = 0
        const heard = []
        const tell = () => webkit.messageHandlers.state.postMessage(
            `focus=${document.activeElement.id || 'none'} sent=${sent} active=${document.hasFocus()} heard=[${heard.slice(-6).join(' ')}] `
            + JSON.stringify([one.value, two.value]))
        for (const kind of ['focusin', 'input']) { addEventListener(kind, tell) }
        addEventListener('focusout', () => setTimeout(tell))
        // What the page heard, and if somebody has stopped what the key does by itself.
        addEventListener('keydown', event => setTimeout(() => {
            heard.push((event.shiftKey ? 'Shift-' : '') + event.key + (event.defaultPrevented ? '(stopped)' : ''))
            tell()
        }))
        addEventListener('submit', event => { event.preventDefault(); sent++; tell() })
        if (\(helps)) {
            addEventListener('keydown', event => {
                const fields = [one, two], index = fields.indexOf(event.target)
                if (index < 0 || !['Tab', 'Enter'].includes(event.key)) { return }
                event.preventDefault()
                if (event.key === 'Enter') { event.target.form.requestSubmit() } else { fields[index + (event.shiftKey ? -1 : 1)]?.focus() }
            })
        }
        tell()
        </script>
        """
    }
}
