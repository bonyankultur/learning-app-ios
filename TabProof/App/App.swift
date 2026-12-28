import SwiftUI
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
        let page: UIViewController = switch ProcessInfo.processInfo.environment["PAGE"] {
        case "native": UIHostingController(rootView: NativePage())
        case "keys": KeysPage()
        default: WebPage()
        }
        window = UIWindow(windowScene: scene)
        let isRow = ProcessInfo.processInfo.environment["PAGE"] == "row"
        window?.rootViewController = isRow ? RowPages.make() : UINavigationController(rootViewController: page)
        window?.makeKeyAndVisible()
    }
}

/// The label says where the focus is, how often it has moved, and what stands in the fields.
class WebPage: UIViewController, WKScriptMessageHandler {
    let webView = WKWebView()
    private let label = UILabel()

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
        prepare()
        webView.configuration.userContentController.add(self, name: "state")
        webView.loadHTMLString("""
        <!doctype html><meta name="viewport" content="width=device-width">
        <form>
            <p><input id="one" aria-label="one"><p><input id="two" aria-label="two" type="password">
            <p><button id="send">send</button>
        </form>
        <script>
        let moves = 0, keys = 0, sent = 0
        const tell = () => webkit.messageHandlers.state.postMessage(
            `focus=${document.activeElement.id || 'none'} moves=${moves} keys=${keys} sent=${sent} ` + JSON.stringify([one.value, two.value]))
        addEventListener('focusin', () => { moves++; tell() })
        addEventListener('focusout', () => setTimeout(tell))
        addEventListener('keydown', event => { if (event.key === 'Tab') { keys++; tell() } })
        addEventListener('input', tell)
        addEventListener('submit', event => { event.preventDefault(); sent++; tell() })
        tell()
        </script>
        """, baseURL: nil)
    }

    func prepare() {}

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        label.text = message.body as? String
    }
}

/// As the login page of the app does it.
final class KeysPage: WebPage {
    override var canBecomeFirstResponder: Bool { true }
    override var keyCommands: [UIKeyCommand]? { WebFormFocus.keyCommands(next: #selector(goOn), previous: #selector(goBack)) }

    override func prepare() { WebFormFocus.install(in: webView) }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !WebFormFocus.hasKeyboard(webView) { becomeFirstResponder() }
    }

    @objc private func goOn() { WebFormFocus.move(isForward: true, in: webView) }
    @objc private func goBack() { WebFormFocus.move(isForward: false, in: webView) }
}

private struct NativePage: View {
    @FocusState private var focus: String?
    @State private var line = ""
    @State private var growing = ""
    @State private var text = ""

    var body: some View {
        VStack {
            Text(verbatim: "focus=\(focus ?? "none") \([line, growing, text])").accessibilityIdentifier("state")
            TextField(text: $line) { Text(verbatim: "line") }.focused($focus, equals: "line").accessibilityIdentifier("line")
            TextField(text: $growing, axis: .vertical) { Text(verbatim: "growing") }
                .focused($focus, equals: "growing").accessibilityIdentifier("growing")
            TextEditor(text: $text).focused($focus, equals: "text").accessibilityIdentifier("text")
        }
        .padding()
    }
}
