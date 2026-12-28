import UIKit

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
        window = UIWindow(windowScene: scene)
        window?.rootViewController = RowPages.make()
        window?.makeKeyAndVisible()
        let width = UIButton(configuration: .filled(), primaryAction: UIAction(title: "width") { [weak self] _ in
            RowPages.changeWidth(of: self?.window?.rootViewController)
        })
        width.frame = CGRect(x: 300, y: 600, width: 100, height: 44)
        window?.addSubview(width)

        // The numbers behind the places, for the lines of the proof.
        let numbers = UILabel(frame: CGRect(x: 300, y: 660, width: 500, height: 30))
        window?.addSubview(numbers)
        Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self, weak numbers] _ in
            guard let tabs = self?.window?.rootViewController as? UITabBarController,
                  let tab = tabs.selectedViewController as? TabWithColumns, let page = tab.topViewController else { return }
            let values: [CGFloat] = [
                page.view.safeAreaInsets.top, page.additionalSafeAreaInsets.top, tab.navigationBar.frame.maxY,
                tab.view.safeAreaInsets.top, tab.columns.view.safeAreaInsets.top
            ]
            numbers?.text = "page,extra,bar,tab,columns " + values.map { String(Int($0)) }.joined(separator: ",")
        }
    }
}

// MARK: - What the file of the app needs

open class CoreNavigationController: UINavigationController {
    public override init(nibName: String?, bundle: Bundle?) { super.init(nibName: nibName, bundle: bundle) }
    public override init(rootViewController: UIViewController) { super.init(rootViewController: rootViewController) }
    public required init?(coder: NSCoder) { nil }
}

extension Bundle {
    static let core = Bundle.main
}

extension UIViewController {
    func embed(_ child: UIViewController, in container: UIView) {
        addChild(child)
        child.view.frame = container.bounds
        child.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(child.view)
        child.didMove(toParent: self)
    }
}
