//
// This file is part of a modified copy of Canvas.
// Copyright (C) 2026-present  The contributors of this copy.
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

/// The first page of a tab with two columns. Its buttons can stand in the row of the tabs.
public protocol PageWithTopRow: UIViewController {
    /// - parameter topRow: Nil if the page has a bar of its own, and must show its buttons there.
    func putButtons(in topRow: UINavigationItem?)
}

/// A tab with two columns on an iPad. In a wide window, its buttons stand in one row with the tabs.
///
/// The system gives that row only to a navigation that stands directly in the tabs. The bar of a column always gets a row of its own below it. So
/// the two columns lie inside the only page of this navigation, and the left column has no bar as long as it shows its first page. In a narrow
/// window the two columns work as they do without all this, and this navigation has no bar.
public final class TabWithColumns: CoreNavigationController {

    public let columns: UISplitViewController

    private let page = UIViewController()
    /// Nil before the first layout.
    private var isRowShown: Bool?
    private lazy var columnButton = UIBarButtonItem(primaryAction: UIAction(image: UIImage(systemName: "sidebar.leading")) { [weak self] _ in
        self?.openOrCloseLeftColumn()
    })

    private var leftColumn: UINavigationController? { columns.viewControllers.first as? UINavigationController }

    /// - returns: The two columns themselves on a phone, or if the first page keeps its buttons.
    public static func make(
        with columns: UISplitViewController,
        isPad: Bool = UIDevice.current.userInterfaceIdiom == .pad
    ) -> UIViewController {
        let firstPage = (columns.viewControllers.first as? UINavigationController)?.viewControllers.first
        return isPad && firstPage is PageWithTopRow ? TabWithColumns(columns: columns) : columns
    }

    private init(columns: UISplitViewController) {
        self.columns = columns
        super.init(rootViewController: page)
    }

    required init?(coder: NSCoder) { nil }

    public override func viewDidLoad() {
        super.viewDidLoad()
        page.embed(columns, in: page.view)
        leftColumn?.delegate = self
        // The system would put a second button for the left column below the row.
        columns.presentsWithGesture = false
        columnButton.accessibilityIdentifier = "TabWithColumns.columnButton"
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(columnsDidChange),
            name: UIViewController.showDetailTargetDidChangeNotification,
            object: columns
        )
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (self: TabWithColumns, _) in self.updateRow() }
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateRow()
    }

    @objc private func columnsDidChange() { updateRow() }

    /// The columns themselves still tell the old state while the window changes.
    private var isWide: Bool { traitCollection.horizontalSizeClass != .compact }

    func updateRow() {
        updateColumnButton()
        defer {
            updateLeftBar()
            updateTop()
        }
        guard isRowShown != isWide else { return }
        isRowShown = isWide
        // The two columns change only after this. Then an open page has left the left column, or has come into it, and the bars must be right for
        // that. So there is one more layout.
        DispatchQueue.main.async { [weak self] in self?.view.setNeedsLayout() }

        let row = page.navigationItem
        row.leftBarButtonItems = nil
        row.rightBarButtonItems = nil
        if let firstPage = leftColumn?.viewControllers.first as? PageWithTopRow {
            firstPage.loadViewIfNeeded()
            firstPage.putButtons(in: isWide ? row : nil)
        }
        // The space makes two buttons of them. Without it, the system draws one around both.
        if isWide { row.leftBarButtonItems = (row.leftBarButtonItems ?? []) + [.fixedSpace(0), columnButton] }
        setNavigationBarHidden(!isWide, animated: false)
    }

    /// A page that opens inside the left column needs the bar for its way back.
    private func updateLeftBar() {
        guard let leftColumn else { return }
        let isHidden = isWide && leftColumn.viewControllers.count < 2
        if leftColumn.isNavigationBarHidden != isHidden { leftColumn.setNavigationBarHidden(isHidden, animated: false) }
    }

    /// When the window gets wide, the tabs come back to the top before this bar is there. The system then keeps free the height of the tabs as well
    /// as that of the bar, also after a turn of the device, but both stand in one row. So the columns begin right below the bar here.
    private func updateTop() {
        let top = page.view.safeAreaInsets.top - page.additionalSafeAreaInsets.top
        let tooMuch = isNavigationBarHidden ? 0 : top - navigationBar.frame.maxY
        // More than the height of the tabs is an old value that still has the last correction in it.
        guard tooMuch < 100 else { return }
        // A few points can belong to the look of the bar.
        let correction = tooMuch > 30 ? -tooMuch : 0
        if abs(page.additionalSafeAreaInsets.top - correction) > 0.5 { page.additionalSafeAreaInsets.top = correction }
    }

    // MARK: - Left column

    /// What the person has asked for. The columns get there only at the end of the movement, and until then they tell the old state.
    private var isLeftColumnOpen: Bool { columns.preferredDisplayMode != .secondaryOnly }

    private func openOrCloseLeftColumn() {
        let change = { [columns, isLeftColumnOpen] in columns.preferredDisplayMode = isLeftColumnOpen ? .secondaryOnly : .oneBesideSecondary }
        if UIAccessibility.isReduceMotionEnabled { change() } else { UIView.animate(withDuration: 0.3, animations: change) }
        updateColumnButton()
    }

    private func updateColumnButton() {
        let label = isLeftColumnOpen ? String(localized: "Hide List", bundle: .core) : String(localized: "Show List", bundle: .core)
        if columnButton.accessibilityLabel != label { columnButton.accessibilityLabel = label }
    }
}

extension TabWithColumns: UINavigationControllerDelegate {

    /// Only for the left column.
    public func navigationController(_ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
        updateLeftBar()
    }
}

extension UIViewController {

    /// The two columns of a tab, on each device.
    public var columnsOfTab: UISplitViewController? {
        self as? UISplitViewController ?? (self as? TabWithColumns)?.columns
    }
}
