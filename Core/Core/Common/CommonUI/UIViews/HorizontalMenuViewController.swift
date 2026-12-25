//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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

open class HorizontalMenuViewController: ScreenViewTrackerViewController {

    fileprivate static let defaultMenuHeight: CGFloat = 52
    var menu: UICollectionView?
    public private(set) var pages: UICollectionView?
    var underlineView: UIView?
    var bottomBorder: UIView?
    var underlineWidthConstraint: NSLayoutConstraint?
    var underlineLeftConstraint: NSLayoutConstraint?
    var menuHeightConstraint: NSLayoutConstraint?
    var isMultiPage = true
    public weak var delegate: HorizontalPagedMenuDelegate?
    public private(set) var selectedIndexPath: IndexPath = IndexPath(item: 0, section: 0)

    public var itemCount: Int {
        return delegate?.numberOfMenuItems ?? 0
    }

    private var menuCellHeight: CGFloat {
        return delegate?.menuHeight ?? HorizontalMenuViewController.defaultMenuHeight
    }

    private var menuCellWidths: [CGFloat] {
        guard let delegate, itemCount > 0 else { return [] }
        let safeWidth = view.bounds.size.width - view.safeAreaInsets.left - view.safeAreaInsets.right
        let textWidths = (0..<itemCount).map { item in
            let title = delegate.menuItemTitle(at: IndexPath(item: item, section: 0))
            return title.size(withAttributes: [.font: delegate.menuItemFont]).width.rounded(.up)
        }
        return Self.menuCellWidths(textWidths: textWidths, available: safeWidth)
    }

    /// All tabs are equally wide as long as each text fits. With a larger text, each tab gets the width of its own text. If they do
    /// not fit beside each other then, the row scrolls.
    static func menuCellWidths(textWidths: [CGFloat], available: CGFloat) -> [CGFloat] {
        guard !textWidths.isEmpty, available > 0 else { return textWidths.map { _ in 0 } }
        let count = CGFloat(textWidths.count)
        let equalWidth = available / count
        if count == 1 || textWidths.allSatisfy({ $0 + 8 <= equalWidth }) {
            return textWidths.map { _ in equalWidth }
        }
        let ownWidths = textWidths.map { $0 + 32 }
        let freeSpace = max(0, available - ownWidths.reduce(0, +))
        return ownWidths.map { $0 + freeSpace / count }
    }

    /// Between two pages, the line is also between their two tabs.
    /// - parameters:
    ///   - position: The number of the page. 0.5 is in the middle between the first two.
    ///   - tabs: Where the tabs really are in the row, so that a space between them counts too.
    static func underline(at position: CGFloat, tabs: [CGRect]) -> (left: CGFloat, width: CGFloat) {
        guard !tabs.isEmpty else { return (0, 0) }
        let position = min(max(position, 0), CGFloat(tabs.count - 1))
        let tab = tabs[Int(position)]
        let next = tabs[min(Int(position) + 1, tabs.count - 1)]
        let progress = position - position.rounded(.down)
        return (
            left: tab.minX + (next.minX - tab.minX) * progress,
            width: tab.width + (next.width - tab.width) * progress
        )
    }

    private func placeUnderline() {
        var position = CGFloat(selectedIndexPath.item)
        if isMultiPage, let pages, pages.bounds.width > 0 {
            position = pages.contentOffset.x / pages.bounds.width
        }
        // The row can know fewer tabs than there are now, until it loads again.
        let tabs = (0..<min(itemCount, menu?.numberOfItems(inSection: 0) ?? 0)).compactMap { item in
            menu?.layoutAttributesForItem(at: IndexPath(item: item, section: 0))?.frame
        }
        let underline = Self.underline(at: position, tabs: tabs)
        underlineLeftConstraint?.constant = underline.left - (menu?.contentOffset.x ?? 0)
        underlineWidthConstraint?.constant = underline.width
    }

    override open func viewDidLoad() {
        super.viewDidLoad()
        edgesForExtendedLayout = []
        view.backgroundColor = UIColor.backgroundLightest
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(splitViewControllerWillChangeDisplayModes(_:)),
            name: .SplitViewControllerWillChangeDisplayModeNotification,
            object: nil
        )
    }

    override open func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        pages?.collectionViewLayout.invalidateLayout()
        menu?.collectionViewLayout.invalidateLayout()
        placeUnderline()
    }

    override open func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Only now the tabs have their places.
        placeUnderline()
    }

    public func reload() {
        menu?.reloadData()
        pages?.reloadData()
        chooseTab(at: selectedIndexPath)
        underlineView?.backgroundColor = delegate?.menuItemSelectedColor ?? .blue
    }

    /// The row itself must know the chosen tab. It tells each tab that it shows if it is chosen, and that comes after the data source.
    private func chooseTab(at indexPath: IndexPath, scrollPosition: UICollectionView.ScrollPosition = [], animated: Bool = false) {
        guard let menu, indexPath.item < menu.numberOfItems(inSection: 0) else { return }
        menu.selectItem(at: indexPath, animated: animated, scrollPosition: scrollPosition)
    }

    public func layoutViewControllers() {
        if itemCount == 0 { return }
        if menu != nil {
            updateFrames()
        } else {
            setupMenu()
            setupPages()
            setupBottomBorder()
            chooseTab(at: selectedIndexPath)

            // Only show the underline on iOS 26 if there are more than one tabs
            if #available(iOS 26, *) {
                if itemCount > 1 {
                    setupUnderline()
                }
            } else {
                setupUnderline()
            }
        }
    }

    func updateFrames() {
        guard let menu else { return }
        menu.collectionViewLayout.invalidateLayout()
        menuHeightConstraint?.constant = itemCount == 1 && isMultiPage ? 0 : menuCellHeight
        placeUnderline()
        view.layoutIfNeeded()
        reload()
    }

    func setupMenu() {
        assert(delegate != nil)
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        // Tabs of different widths get the space between items too, and not only the one between lines.
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0

        menu = UICollectionView(frame: .zero, collectionViewLayout: layout)
        guard let menu = menu else { return }
        menu.backgroundColor = UIColor.backgroundLightest
        menu.register(MenuCell.self, forCellWithReuseIdentifier: String(describing: MenuCell.self))
        menu.showsHorizontalScrollIndicator = false
        menu.dataSource = self
        menu.delegate = self

        view.addSubview(menu)
        menu.translatesAutoresizingMaskIntoConstraints = false
        menu.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor).isActive = true
        menu.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor).isActive = true
        let h = itemCount == 1 && isMultiPage ? 0 : menuCellHeight
        menuHeightConstraint = menu.addConstraintsWithVFL("V:[view(height)]", metrics: ["height": h])?.first
        menu.addConstraintsWithVFL("V:|[view]")
    }

    open func setupPages() {
        assert(delegate != nil)
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.itemSize = CGSize(width: view.frame.width, height: view.frame.height)
        layout.minimumLineSpacing = 0.0

        pages = UICollectionView(frame: .zero, collectionViewLayout: layout)
        guard let pages = pages, let menu = menu else { return }
        pages.backgroundColor = UIColor.backgroundLightest
        pages.isPagingEnabled = true
        pages.showsHorizontalScrollIndicator = false
        pages.dataSource = self
        pages.delegate = self
        pages.allowsSelection = false

        // we do not want to reuse these cells
        for i in 0..<itemCount {
            pages.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "child_\(i)")
        }

        view.addSubview(pages)
        pages.translatesAutoresizingMaskIntoConstraints = false
        pages.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor).isActive = true
        pages.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor).isActive = true
        pages.addConstraintsWithVFL("V:[menu][view]|", views: ["menu": menu])
    }

    func setupUnderline() {
        underlineView = UIView()
        guard let underlineView = underlineView else { return }
        view.addSubview(underlineView)
        underlineWidthConstraint = underlineView.addConstraintsWithVFL("H:[view(w)]", metrics: ["w": 0])?.first
        underlineLeftConstraint = underlineView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor)
        underlineLeftConstraint?.isActive = true
        placeUnderline()
        underlineView.addConstraintsWithVFL("V:[view(2)]")
        let bottoms = NSLayoutConstraint(item: underlineView, attribute: .bottom, relatedBy: .equal, toItem: menu, attribute: .bottom, multiplier: 1.0, constant: -1.1)
        view.addConstraint(bottoms)
        underlineView.backgroundColor = delegate?.menuItemSelectedColor ?? UIColor.blue
    }

    func setupBottomBorder() {
        bottomBorder = UIView()
        guard let bottomBorder = bottomBorder, let underlineView = underlineView else { return }
        bottomBorder.backgroundColor = UIColor.borderMedium
        view.insertSubview(bottomBorder, belowSubview: underlineView)
        bottomBorder.pinToLeftAndRightOfSuperview()
        let bottoms = NSLayoutConstraint(item: bottomBorder, attribute: .bottom, relatedBy: .equal, toItem: menu, attribute: .bottom, multiplier: 1.0, constant: -1)
        view.addConstraint(bottoms)
        bottomBorder.addConstraintsWithVFL("V:[view(\(1.0 / UIScreen.main.scale))]")
    }
}

extension HorizontalMenuViewController: UICollectionViewDataSource, UICollectionViewDelegate, UICollectionViewDelegateFlowLayout {
    public func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        if collectionView == menu { return itemCount }
        return isMultiPage ? itemCount : delegate?.viewControllers.count ?? 0
    }

    public func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        if collectionView == menu {
            let cell: MenuCell = collectionView.dequeue(for: indexPath)
            cell.title?.text = delegate?.menuItemTitle(at: indexPath)
            cell.title?.font = delegate?.menuItemFont
            cell.title?.textColor = delegate?.menuItemDefaultColor
            cell.selectionColor = delegate?.menuItemSelectedColor
            cell.isAccessibilityElement = true
            cell.accessibilityTraits = [.button]
            cell.accessibilityIdentifier = delegate?.accessibilityIdentifier(at: indexPath)
            cell.accessibilityLabel = cell.title?.text
            if indexPath == selectedIndexPath {
                cell.isSelected = true
                cell.accessibilityTraits.insert(.selected)
            }

            return cell
        } else {
            let identifier = "child_\(indexPath.item)"
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: identifier, for: indexPath)
            if let vc = delegate?.viewControllers[indexPath.item] {
                embed(vc, in: cell.contentView)
            }
            return cell
        }
    }

    public func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if collectionView == menu {
            selectedIndexPath = indexPath
            if isMultiPage {
                pages?.scrollToItem(at: indexPath, at: .centeredHorizontally, animated: true)
            } else {
                placeUnderline()
                UIView.animate(withDuration: 0.2) { [weak self] in
                    self?.underlineView?.superview?.layoutIfNeeded()
                }
            }
            chooseTab(at: indexPath, scrollPosition: .centeredHorizontally, animated: true)
            delegate?.didSelectMenuItem(at: indexPath)
        }
    }

    public func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        if collectionView == menu {
            let widths = menuCellWidths
            return CGSize(width: widths.indices.contains(indexPath.item) ? widths[indexPath.item] : 0, height: max(0, menuCellHeight))
        } else {
            return collectionView.bounds.size
        }
    }

    public func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard collectionView != menu, let item = delegate?.viewControllers[indexPath.row] as? HorizontalPagedMenuItem else {
            return
        }
        item.menuItemWillBeDisplayed()
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard itemCount > 0 else { return }
        placeUnderline()
        if scrollView == pages {
            fixVoiceOverScrollResetOnFocus()
        }
    }

    public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        // The row of tabs can scroll too, and that chooses no page.
        guard scrollView == pages else { return }
        let rect = CGRect(origin: scrollView.contentOffset, size: CGSize(width: 1, height: 1))
        let attributes = pages?.collectionViewLayout.layoutAttributesForElements(in: rect)

        if let indexPath = attributes?.first?.indexPath {
            selectedIndexPath = indexPath
            chooseTab(at: indexPath, scrollPosition: .centeredHorizontally, animated: true)
        }
    }

    override open func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { [weak self] _ in
            self?.refreshOnLayoutTransitions()
        }, completion: nil)
    }

    func refreshOnLayoutTransitions() {
        layoutViewControllers()
        reload()

        guard menu?.numberOfItems(inSection: 0) != 0 else { return }
        menu?.scrollToItem(at: selectedIndexPath, at: .left, animated: false)
        pages?.scrollToItem(at: selectedIndexPath, at: .left, animated: false)
    }

    @objc public func splitViewControllerWillChangeDisplayModes(_ notification: NSNotification) {
        guard let changedSplitView = notification.object as? UISplitViewController, splitViewController == changedSplitView else {
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
            UIView.animate(withDuration: 0.1) {
                self?.refreshOnLayoutTransitions()
            }
        }
    }

    public func viewForMenuItem(at indexPath: IndexPath) -> UIView? {
        return menu?.cellForItem(at: indexPath)
    }

    /**
     When VoiceOver focus moves from `menu` to `pages` the scroll offset on `pages` resets to 0, no matter which menu item is selected. The same applies if the focus moves from the tab bar up to `pages`, in this case the scroll offset moves to the last page. This method sets back the scroll offset to show the selected menu item's content.
     */
    private func fixVoiceOverScrollResetOnFocus() {
        guard UIAccessibility.isVoiceOverRunning, let pages = pages else { return }

        let scrollPos = pages.contentOffset.x
        let isScrollOnLastPage = scrollPos == pages.contentSize.width - pages.frame.width
        let isFirstPageSelected = selectedIndexPath.row == 0

        let isScrolledToFirstPage = scrollPos == 0 && selectedIndexPath.row != 0
        let isScrolledToLastPage = isScrollOnLastPage && isFirstPageSelected

        if isScrolledToFirstPage || isScrolledToLastPage {
            pages.scrollToItem(at: selectedIndexPath, at: .left, animated: false)
        }
    }

    public class MenuCell: UICollectionViewCell {
        public var title: UILabel?
        public var selectionColor: UIColor? = UIColor.borderDarkest

        override init(frame: CGRect) {
            super.init(frame: frame)
            setup()
        }

        required init?(coder: NSCoder) {
            super.init(coder: coder)
            setup()
        }

        func setup() {
            title = UILabel(frame: .zero)
            guard let title = title else { return }
            title.textAlignment = .center
            contentView.addSubview(title)
            title.pin(inside: contentView)
            title.textColor = .systemBlue
            backgroundColor = .backgroundLightest
        }

        override public var isSelected: Bool {
            didSet {
                UIView.animate(withDuration: 0.2) { [weak self] in
                    let selected = self?.isSelected ?? false
                    let selectedColor = self?.selectionColor?.ensureContrast(against: UIColor.backgroundLightest)
                    let deSelectedColor = UIColor.textDark.ensureContrast(against: UIColor.backgroundLightest)
                    self?.title?.textColor = selected ? selectedColor : deSelectedColor
                }
            }
        }
    }
}

public extension HorizontalMenuViewController {
    func titleForSelectedTab() -> String? {
        return delegate?.menuItemTitle(at: selectedIndexPath)
    }
}

public protocol HorizontalPagedMenuDelegate: AnyObject {
    var viewControllers: [UIViewController] { get }
    var menuHeight: CGFloat { get }
    var menuItemSelectedColor: UIColor? { get }
    var menuItemDefaultColor: UIColor? { get }
    var menuItemFont: UIFont { get }
    var numberOfMenuItems: Int { get }

    func menuItemTitle(at: IndexPath) -> String
    func accessibilityIdentifier(at: IndexPath) -> String
    func didSelectMenuItem(at: IndexPath)

}

public extension HorizontalPagedMenuDelegate {
    var menuHeight: CGFloat {
        HorizontalMenuViewController.defaultMenuHeight
    }

    var menuItemDefaultColor: UIColor? { UIColor.textDark }

    var menuItemFont: UIFont { .scaledNamedFont(.semibold16) }

    var numberOfMenuItems: Int {
        return viewControllers.count
    }

    func didSelectMenuItem(at: IndexPath) {}
}

public protocol HorizontalPagedMenuItem {
    func menuItemWillBeDisplayed()
}
