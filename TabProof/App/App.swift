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
        // The test waits until nothing moves, and the caret never stops.
        UIView.setAnimationsEnabled(false)
        window = UIWindow(windowScene: scene)
        window?.tintColor = .clear
        window?.rootViewController = UINavigationController(rootViewController: WebPage(way: way))
        window?.makeKeyAndVisible()
    }
}

/// How the first field gets the focus after the first Tab.
enum Way: String {
    /// A finger, and no command of ours.
    case tap
    /// The web view takes the keyboard, then the script chooses the field.
    case keyboardFirst
    /// The page around it gives the keyboard away before the web view takes it.
    case giveAway
    /// As `keyboardFirst`, and the web page itself does the step for Tab.
    case pageHelps
}

final class WebPage: UIViewController, WKScriptMessageHandler {
    private let way: Way
    private let webView = WKWebView()
    private let label = UILabel()
    private var hasAppeared = false

    init(way: Way) {
        self.way = way
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override var canBecomeFirstResponder: Bool { way != .tap }

    override var keyCommands: [UIKeyCommand]? {
        way == .tap ? nil : WebFirstTab.keyCommands(for: webView, action: #selector(chooseFirstField))
    }

    @objc private func chooseFirstField() {
        if way == .giveAway { resignFirstResponder() }
        WebFirstTab.chooseFirstField(in: webView)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !hasAppeared, canBecomeFirstResponder { becomeFirstResponder() }
        hasAppeared = true
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        label.accessibilityIdentifier = "page"
        label.text = "nothing"
        label.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [label, webView])
        stack.axis = .vertical
        stack.frame = view.bounds.insetBy(dx: 0, dy: 100)
        stack.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(stack)
        webView.configuration.userContentController.add(self, name: "state")
        let hears = ProcessInfo.processInfo.environment["HEARS"] == "true"
        webView.loadHTMLString(Self.html(helps: way == .pageHelps, hears: hears), baseURL: nil)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        label.text = message.body as? String
    }

    /// - parameter hears: The page notes each key and its time. The proof that was red had a page that did not listen to keys at all.
    private static func html(helps: Bool, hears: Bool) -> String {
        """
        <!doctype html><meta name="viewport" content="width=device-width"><style>* { caret-color: transparent }</style>
        <form>
            <p><input id="one" aria-label="one"><p><input id="two" aria-label="two" type="password">
            <p><button id="send">send</button>
        </form>
        <script>
        let sent = 0
        const notes = []
        const note = text => notes.push(text + '@' + Math.round(performance.now()))
        const tell = () => webkit.messageHandlers.state.postMessage(
            `focus=${document.activeElement.id || 'none'} sent=${sent} ${JSON.stringify([one.value, two.value])} ${notes.join(' ')}`)
        addEventListener('focusin', event => { note('focus-' + event.target.id); tell() })
        addEventListener('focusout', () => setTimeout(tell))
        addEventListener('input', () => { note('input'); tell() })
        addEventListener('submit', event => { event.preventDefault(); sent++; tell() })
        if (\(hears)) { addEventListener('keydown', event => { note((event.shiftKey ? 'Shift-' : '') + event.key); setTimeout(tell) }) }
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
