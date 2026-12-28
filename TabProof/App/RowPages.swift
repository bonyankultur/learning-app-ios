import SwiftUI
import UIKit

/// The same two columns in three ways, each in the class of the app. The question is where the buttons stand, and if the system adds one.
enum RowPages {

    static func make() -> UITabBarController {
        let tabs = UITabBarController()
        tabs.viewControllers = [
            tab("Double", UISplitViewController(style: .doubleColumn), MonthPage()),
            tab("Hosted", UISplitViewController(), HostedPage()),
            tab("Classic", UISplitViewController(), MonthPage())
        ]
        return tabs
    }

    private static func tab(_ name: String, _ columns: UISplitViewController, _ first: UIViewController) -> UIViewController {
        columns.viewControllers = [
            CoreNavigationController(rootViewController: first),
            CoreNavigationController(rootViewController: UIViewController())
        ]
        columns.preferredDisplayMode = .oneBesideSecondary
        if columns.style != .unspecified { columns.displayModeButtonVisibility = .never }
        let page = TabWithColumns.make(with: columns)
        page.tabBarItem = UITabBarItem(title: name, image: nil, selectedImage: nil)
        return page
    }

    static func button(_ name: String, _ image: String, _ action: @escaping () -> Void = {}) -> UIBarButtonItem {
        let button = UIBarButtonItem(primaryAction: UIAction(image: UIImage(systemName: image)) { _ in action() })
        button.accessibilityLabel = name
        return button
    }

    static func openEvent(from page: UIViewController?) {
        let event = UIViewController()
        event.view.backgroundColor = .secondarySystemBackground
        event.title = "some event"
        event.navigationItem.rightBarButtonItem = button("edit", "pencil")
        page?.showDetailViewController(CoreNavigationController(rootViewController: event), sender: nil)
    }

    /// As if a person made the window narrow, or wide again.
    static func changeWidth(of page: UIViewController?) {
        guard let tabs = page?.view.window?.rootViewController else { return }
        tabs.traitOverrides.horizontalSizeClass = tabs.traitCollection.horizontalSizeClass == .compact ? .regular : .compact
    }
}

/// The name of the month at the top, as in the calendar.
final class MonthPage: UIViewController, PageWithTopRow {
    private let buttons = (
        menu: RowPages.button("menu", "line.3.horizontal"), add: RowPages.button("add", "plus"), today: RowPages.button("today", "calendar")
    )

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        putButtons(in: nil)
        let month = UILabel()
        month.text = "some month"
        let open = UIButton(configuration: .plain(), primaryAction: UIAction(title: "open event") { [weak self] _ in
            RowPages.openEvent(from: self)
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

    func putButtons(in topRow: UINavigationItem?) {
        navigationItem.leftBarButtonItem = nil
        navigationItem.rightBarButtonItems = nil
        let item = topRow ?? navigationItem
        item.leftBarButtonItem = buttons.menu
        item.rightBarButtonItems = [buttons.add, buttons.today]
    }
}

/// As the list of messages: SwiftUI fills the bar of its own page, and could show it again.
final class HostedPage: UIHostingController<HostedList>, PageWithTopRow {
    private let model = HostedModel()

    init() {
        super.init(rootView: HostedList(model: model))
        model.page = self
    }

    @objc required dynamic init?(coder: NSCoder) { nil }

    func putButtons(in topRow: UINavigationItem?) {
        model.hasButtonsInTopRow = topRow != nil
        topRow?.leftBarButtonItem = RowPages.button("menu", "line.3.horizontal")
        topRow?.rightBarButtonItem = RowPages.button("add", "plus")
    }
}

final class HostedModel: ObservableObject {
    @Published var hasButtonsInTopRow = false
    weak var page: UIViewController?
}

struct HostedList: View {
    @ObservedObject var model: HostedModel

    var body: some View {
        VStack(alignment: .leading) {
            Text(verbatim: "some month")
            Button { RowPages.openEvent(from: model.page) } label: { Text(verbatim: "open event") }
            List { Text(verbatim: "some message") }.listStyle(.plain)
        }
        .toolbar {
            if !model.hasButtonsInTopRow {
                ToolbarItem(placement: .topBarLeading) {
                    Button {} label: { Image(systemName: "line.3.horizontal") }.accessibilityLabel(Text(verbatim: "menu"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {} label: { Image(systemName: "plus") }.accessibilityLabel(Text(verbatim: "add"))
                }
            }
        }
        .toolbar(model.hasButtonsInTopRow ? .hidden : .automatic, for: .navigationBar)
    }
}
