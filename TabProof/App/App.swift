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

extension Bundle {
    static let core = Bundle.main
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        window = UIWindow(windowScene: scene)
        window?.rootViewController = switch ProcessInfo.processInfo.environment["PAGE"] {
        case "menu": Pages(hasMenu: true)
        case "no menu": Pages(hasMenu: false)
        default: UINavigationController(rootViewController: WebPage())
        }
        window?.makeKeyAndVisible()
    }
}

// MARK: - Menu of the back button

/// Three pages, as class, list and discussion. A label says which way back the system has taken.
final class Pages: UINavigationController {
    private let label = UILabel()
    private var ways: [String] = []

    init(hasMenu: Bool) {
        super.init(nibName: nil, bundle: nil)
        let pages = ["some class", "some list", "some discussion"].map { name in
            let page = UIViewController()
            page.title = name
            page.view.backgroundColor = .systemBackground
            return page
        }
        if !hasMenu { pages[1].navigationItem.backBarButtonItem = BackButtonWithoutMenu.make() }
        pages[2].navigationItem.backAction = UIAction { [weak self] _ in self?.note("action") }
        viewControllers = pages
        label.accessibilityIdentifier = "state"
        label.text = "nothing"
        label.frame = CGRect(x: 40, y: 300, width: 600, height: 40)
        view.addSubview(label)
    }

    required init?(coder: NSCoder) { nil }

    private func note(_ way: String) {
        ways.append(way)
        label.text = "\(ways) pages=\(viewControllers.count)"
    }

    override func popViewController(animated: Bool) -> UIViewController? {
        defer { note("popViewController") }
        return super.popViewController(animated: animated)
    }

    override func popToViewController(_ page: UIViewController, animated: Bool) -> [UIViewController]? {
        defer { note("popToViewController") }
        return super.popToViewController(page, animated: animated)
    }

    override func popToRootViewController(animated: Bool) -> [UIViewController]? {
        defer { note("popToRootViewController") }
        return super.popToRootViewController(animated: animated)
    }

    override func setViewControllers(_ pages: [UIViewController], animated: Bool) {
        super.setViewControllers(pages, animated: animated)
        if !ways.isEmpty || label.superview != nil { note("setViewControllers") }
    }
}

// MARK: - First Tab

/// As the login page of the app would do it.
final class WebPage: UIViewController, WKScriptMessageHandler {
    private let webView = WKWebView()
    private let label = UILabel()
    private var hasAppeared = false

    override var canBecomeFirstResponder: Bool { true }
    override var keyCommands: [UIKeyCommand]? { WebFirstTab.keyCommands(for: webView, action: #selector(chooseFirstField)) }
    @objc private func chooseFirstField() { WebFirstTab.chooseFirstField(in: webView) }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !hasAppeared { becomeFirstResponder() }
        hasAppeared = true
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        label.accessibilityIdentifier = "state"
        label.text = "nothing"
        label.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [label, webView])
        stack.axis = .vertical
        stack.frame = view.bounds.insetBy(dx: 0, dy: 100)
        stack.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(stack)
        webView.configuration.userContentController.add(self, name: "state")
        webView.loadHTMLString("""
        <!doctype html><meta name="viewport" content="width=device-width">
        <form>
            <p><input id="one" aria-label="one"><p><input id="two" aria-label="two" type="password">
            <p><button id="send">send</button>
        </form>
        <script>
        let moves = 0, sent = 0
        const tell = () => webkit.messageHandlers.state.postMessage(
            `focus=${document.activeElement.id || 'none'} moves=${moves} sent=${sent} ` + JSON.stringify([one.value, two.value]))
        addEventListener('focusin', () => { moves++; tell() })
        addEventListener('focusout', () => setTimeout(tell))
        addEventListener('input', tell)
        addEventListener('submit', event => { event.preventDefault(); sent++; tell() })
        tell()
        </script>
        """, baseURL: nil)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        label.text = message.body as? String
    }
}
