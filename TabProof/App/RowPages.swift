import UIKit

/// Four tabs as in the app: a page that shares the row with the tabs, two columns as they are now, and two columns inside one navigation.
/// The question is if the buttons of the last one stand in the row of the tabs.
enum RowPages {

    static func make() -> UITabBarController {
        let tabs = UITabBarController()
        tabs.viewControllers = [
            tab("Shared", UINavigationController(rootViewController: ButtonPage())),
            tab("Before", columns(hasBar: true)),
            tab("After", TopRow(split: columns(hasBar: false))),
            tab("Other", UINavigationController(rootViewController: ButtonPage()))
        ]
        return tabs
    }

    private static func tab(_ name: String, _ page: UIViewController) -> UIViewController {
        page.tabBarItem = UITabBarItem(title: name, image: nil, selectedImage: nil)
        return page
    }

    private static func columns(hasBar: Bool) -> UISplitViewController {
        let split = UISplitViewController()
        let left = UINavigationController(rootViewController: hasBar ? ButtonPage() : MonthPage())
        left.setNavigationBarHidden(!hasBar, animated: false)
        split.viewControllers = [left, UINavigationController(rootViewController: UIViewController())]
        split.preferredDisplayMode = .oneBesideSecondary
        return split
    }

    static func button(_ name: String, _ image: String, _ action: @escaping () -> Void = {}) -> UIBarButtonItem {
        let button = UIBarButtonItem(primaryAction: UIAction(image: UIImage(systemName: image)) { _ in action() })
        button.accessibilityLabel = name
        return button
    }
}

/// The name of the month at the top, and a row that opens an event in the other column.
class MonthPage: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let month = UILabel()
        month.text = "some month"
        let open = UIButton(configuration: .plain(), primaryAction: UIAction(title: "open event") { [weak self] _ in
            let event = UIViewController()
            event.view.backgroundColor = .secondarySystemBackground
            event.title = "some event"
            event.navigationItem.rightBarButtonItem = RowPages.button("edit", "pencil")
            self?.showDetailViewController(UINavigationController(rootViewController: event), sender: nil)
        })
        let stack = UIStackView(arrangedSubviews: [month, open])
        stack.axis = .vertical
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16)
        ])
    }
}

final class ButtonPage: MonthPage {
    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.leftBarButtonItem = RowPages.button("menu", "line.3.horizontal")
        navigationItem.rightBarButtonItems = [RowPages.button("add", "plus"), RowPages.button("today", "calendar")]
    }
}

/// One navigation directly in the tab, with the two columns inside its only page.
final class TopRow: UINavigationController {
    init(split: UISplitViewController) {
        let page = UIViewController()
        page.addChild(split)
        page.view.addSubview(split.view)
        split.view.frame = page.view.bounds
        split.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        split.didMove(toParent: page)
        page.navigationItem.leftBarButtonItems = [
            RowPages.button("menu", "line.3.horizontal"),
            RowPages.button("column", "sidebar.left") { [weak split] in
                UIView.animate(withDuration: 0.3) {
                    split?.preferredDisplayMode = split?.displayMode == .secondaryOnly ? .oneBesideSecondary : .secondaryOnly
                }
            }
        ]
        page.navigationItem.rightBarButtonItems = [RowPages.button("add", "plus"), RowPages.button("today", "calendar")]
        super.init(rootViewController: page)
    }

    required init?(coder: NSCoder) { nil }
}
