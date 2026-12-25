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

import Combine
import SafariServices

public final class ModuleListViewController: ScreenViewTrackableViewController, ColoredNavViewProtocol, ErrorViewController {
    private let refreshControl = UIRefreshControl()
    @IBOutlet weak var emptyMessageLabel: UILabel!
    @IBOutlet weak var emptyTitleLabel: UILabel!
    @IBOutlet weak var emptyView: UIView!
    @IBOutlet weak var errorView: ListErrorView!
    @IBOutlet weak var spinnerView: CircleProgressView!
    @IBOutlet weak var tableView: UITableView!
    public let titleSubtitleView = TitleSubtitleView.create()

    private var env: AppEnvironment = .shared
    public var color: UIColor?
    private var courseID = ""
    private var moduleID: String?
    public lazy var screenViewTrackingParameters = ScreenViewTrackingParameters(
        eventName: "/courses/\(courses.first?.id ?? "")/modules"
    )

    lazy var colors = env.subscribe(GetCustomColors()) { [weak self] in
        self?.reloadCourse()
    }
    lazy var courses = env.subscribe(GetCourse(courseID: courseID)) { [weak self] in
        self?.reloadCourse()
        self?.update()
    }
    lazy var modules = env.subscribe(GetModules(courseID: courseID, shouldGetDiscussionCheckpoints: true)) { [weak self] in
        self?.update()
    }
    lazy var tabs = env.subscribe(GetContextTabs(context: .course(courseID))) { [weak self] in
        self?.update()
    }

    private var isPageDisabled: Bool {
        // Without an answer and without saved tabs, nobody knows if the page is disabled.
        !tabs.hasOnlyError && tabs.first { $0.id == "modules" } == nil && courses.first?.defaultView != .modules
    }
    /// The rows that the table has now. The modules can change before the table does, so they cannot tell which row was where.
    private var shownRows: [[RowID]] = []
    private lazy var collapsedIDs: [String: [String]] = env.userDefaults?.collapsedModules ?? [:] {
        didSet {
            env.userDefaults?.collapsedModules = collapsedIDs
        }
    }
    private lazy var publishInteractor = ModulesAssembly.publishInteractor(for: courseID, env: env)
    private var subscriptions = Set<AnyCancellable>()

    public static func create(env: AppEnvironment, courseID: String, moduleID: String? = nil) -> ModuleListViewController {
        let controller = loadFromStoryboard()
        controller.courseID = courseID
        controller.moduleID = moduleID
        controller.env = env
        return controller
    }

    public override func viewDidLoad() {
        super.viewDidLoad()

        if #available(iOS 26, *) {
            navigationItem.title = String(localized: "Modules", bundle: .core)
        } else {
            setupTitleViewInNavbar(title: String(localized: "Modules", bundle: .core))
        }

        collapsedIDs[courseID] = collapsedIDs[courseID] ?? []
        if let moduleID = moduleID {
            collapsedIDs[courseID]?.removeAll { $0 == moduleID }
        }

        emptyMessageLabel.text = String(localized: "There are no modules to display yet.", bundle: .core)
        emptyTitleLabel.text = String(localized: "No Modules", bundle: .core)
        errorView.retryButton.addTarget(self, action: #selector(refresh), for: .primaryActionTriggered)

        refreshControl.addTarget(self, action: #selector(refresh), for: .primaryActionTriggered)
        spinnerView.color = color

        view.backgroundColor = .backgroundLightest
        tableView.backgroundColor = .backgroundLightest
        tableView.refreshControl = refreshControl
        tableView.registerCell(EmptyCell.self)
        tableView.registerHeaderFooterView(ModuleSectionHeaderView.self, fromNib: false)
        if let footer = tableView.tableFooterView as? UILabel {
            footer.isHidden = true
            footer.text = String(localized: "Loading more modules...", bundle: .core)
            tableView.contentInset.bottom = -footer.frame.height
        }

        NotificationCenter.default.addObserver(self, selector: #selector(moduleItemViewDidLoad), name: .moduleItemViewDidLoad, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .moduleItemRequirementCompleted, object: nil)

        NotificationCenter.default
            .publisher(for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in
                guard self?.viewIfLoaded?.window != nil else { return }
                self?.refreshIfOld()
            }
            .store(in: &subscriptions)

        // A teacher can change the list at any time. So the page asks the server each time it opens, and shows the saved list until the answer comes.
        courses.refresh(force: true)
        colors.refresh()
        modules.refresh(force: true)
        tabs.refresh(force: true)
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let selectedIndexPath = tableView.indexPathForSelectedRow {
            tableView.deselectRow(at: selectedIndexPath, animated: false)
        }
        refreshIfOld()
        if #unavailable(iOS 26) {
            navigationController?.navigationBar.useContextColor(color)
        }
    }

    private func update() {
        let pending = modules.pending || tabs.pending || courses.pending
        let isListShown = !modules.isEmpty && !isPageDisabled
        spinnerView.isHidden = !pending || refreshControl.isRefreshing || isListShown
        emptyView.isHidden = modules.pending || !modules.isEmpty || modules.error != nil || isPageDisabled
        errorView.isHidden = pending || (!modules.hasOnlyError && !isPageDisabled)

        if isPageDisabled {
            errorView.messageLabel.text = String(localized: "This page has been disabled for this course.", bundle: .core)
            errorView.retryButton.isHidden = true
        } else {
            errorView.messageLabel.text = String(localized: "There was an error loading modules.", bundle: .core)
            errorView.retryButton.isHidden = false
        }
        tableView.tableFooterView?.setNeedsLayout()
        reloadTable()
        scrollToModule()

        if spinnerView.isHidden, emptyView.isHidden, errorView.isHidden {
            setupBulkPublishButtonInNavBar()
        }
    }

    private func setupBulkPublishButtonInNavBar() {
        guard navigationItem.rightBarButtonItem == nil,
              publishInteractor.isPublishActionAvailable
        else { return }

        let button = UIBarButtonItem(image: .moreLine)
        button.menu = .makePublishAllModulesMenu(host: self) { [weak self] action in
            self?.didPerformPublishAction(action: action)
        }
        button.accessibilityLabel = String(localized: "Publish options", bundle: .core)
        button.accessibilityIdentifier = "ModuleList.publishOptions"
        navigationItem.setRightBarButton(button, animated: true)

        publishInteractor
            .modulesUpdating
            .receive(on: RunLoop.main)
            .map { [modules] modulesUpdating in
                let allModules = modules.all.map { $0.id }
                return Set(modulesUpdating) == Set(allModules)
            }
            .sink { isAllModulesUpdating in
                button.isEnabled = !isAllModulesUpdating
            }
            .store(in: &subscriptions)
    }

    private func didPerformPublishAction(action: ModulePublishAction) {
        let moduleIds = modules.map { $0.id }
        let viewModel = ModulePublishProgressViewModel(
            action: action,
            allModules: true,
            moduleIds: moduleIds,
            interactor: publishInteractor,
            router: env.router
        )
        let viewController = CoreHostingController(ModulePublishProgressView(viewModel: viewModel))
        env.router.show(viewController, from: self, options: .modal(isDismissable: true, embedInNav: true))
    }

    private func reloadCourse() {
        if #available(iOS 26, *) {
            navigationItem.subtitle = courses.first?.nameWithClass
        } else {
            updateNavBar(subtitle: courses.first?.nameWithClass, color: courses.first?.color)
        }
        view.tintColor = color
    }

    @objc private func refresh() {
        modules.refresh(force: true) { [weak self] _ in
            self?.refreshControl.endRefreshing()
        }
        tabs.refresh(force: true)
        courses.refresh(force: true)
    }

    private func refreshIfOld() {
        guard !modules.pending, modules.isOlderThanAMinute else { return }
        refresh()
    }

    /// A new answer can have more or fewer rows. The rows on the screen keep their place, and the row that is open beside the list stays marked.
    private func reloadTable() {
        let selectedRow = tableView.indexPathForSelectedRow.flatMap { shownRow(at: $0) }
        let visibleRows = visibleRowsIfScrolled()

        shownRows = isPageDisabled ? [] : modules.all.map { module in
            let itemIDs: [String?] = module.items.isEmpty ? [nil] : module.items.map { $0.id }
            return itemIDs.map { RowID(moduleID: module.id, itemID: $0) }
        }
        tableView.reloadData()

        if let selectedRow, let selectedPath = indexPath(of: selectedRow) {
            tableView.selectRow(at: selectedPath, animated: false, scrollPosition: .none)
        }
        for row in visibleRows {
            guard let newPath = indexPath(of: row.id) else { continue }
            keepRow(at: newPath, distance: row.distance)
            break
        }
    }

    /// The rows on the screen, each with its distance from the top. Empty at the top of the list, where new rows can come into view.
    private func visibleRowsIfScrolled() -> [(id: RowID, distance: CGFloat)] {
        guard tableView.contentOffset.y > -tableView.adjustedContentInset.top else { return [] }
        var rows: [(id: RowID, distance: CGFloat)] = []
        for indexPath in tableView.indexPathsForVisibleRows ?? [] {
            guard let id = shownRow(at: indexPath) else { continue }
            rows.append((id: id, distance: tableView.rectForRow(at: indexPath).minY - tableView.contentOffset.y))
        }
        return rows
    }

    private func keepRow(at indexPath: IndexPath, distance: CGFloat) {
        tableView.layoutIfNeeded()
        let top = -tableView.adjustedContentInset.top
        let bottom = max(top, tableView.contentSize.height + tableView.adjustedContentInset.bottom - tableView.bounds.height)
        let offset = min(max(tableView.rectForRow(at: indexPath).minY - distance, top), bottom)
        if abs(offset - tableView.contentOffset.y) > 1 {
            tableView.contentOffset.y = offset
        }
    }

    private func shownRow(at indexPath: IndexPath) -> RowID? {
        shownRows[safeIndex: indexPath.section]?[safeIndex: indexPath.row]
    }

    private func indexPath(of rowID: RowID) -> IndexPath? {
        guard let section = shownRows.firstIndex(where: { $0.first?.moduleID == rowID.moduleID }),
              isSectionExpanded(section),
              let row = shownRows[section].firstIndex(of: rowID)
        else { return nil }
        return IndexPath(row: row, section: section)
    }

    private func isSectionExpanded(_ section: Int) -> Bool {
        guard let module = modules[section] else { return false }
        return collapsedIDs[courseID]?.contains(module.id) != true
    }

    private func scrollToModule() {
        if let moduleID = moduleID, let section = modules.all.firstIndex(where: { $0.id == moduleID }), section < tableView.numberOfSections {
            let indexPath = IndexPath(row: 0, section: section)
            tableView.scrollToRow(at: indexPath, at: .top, animated: true)
            self.moduleID = nil
        }
    }

    @objc private func moduleItemViewDidLoad(_ notification: Notification) {
        guard
            splitViewController?.isCollapsed == false,
            let userInfo = notification.userInfo,
            let moduleID = userInfo["moduleID"] as? String,
            let itemID = userInfo["itemID"] as? String,
            let section = modules.all.firstIndex(where: { $0.id == moduleID })
        else {
            return
        }
        let module = modules[section]
        guard let row = module?.items.firstIndex(where: { $0.id == itemID }) else { return }
        let indexPath = IndexPath(row: row, section: section)
        if tableView.indexPathsForSelectedRows?.contains(indexPath) == true { return }
        tableView.indexPathsForSelectedRows?.forEach { tableView.deselectRow(at: $0, animated: true) }
        if tableView.cellForRow(at: indexPath) != nil {
            tableView.selectRow(
                at: indexPath,
                animated: true,
                scrollPosition: tableView.indexPathsForVisibleRows?.contains(indexPath) == true
                    ? .none
                    : .bottom
            )
        }
    }
}

extension ModuleListViewController: UITableViewDataSource {
    public func numberOfSections(in tableView: UITableView) -> Int {
        return isPageDisabled ? 0 : modules.count
    }

    public func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard let module = modules[section] else { return nil }
        let header = tableView.dequeueHeaderFooter(ModuleSectionHeaderView.self)
        header.update(module, section: section, isExpanded: isSectionExpanded(section), host: self, publishInteractor: publishInteractor) { [weak self] in
            self?.toggleSection(section)
        }
        header.onLockTap = { [weak self] in
            self?.showLockedMessage(module: module)
        }
        return header
    }

    private func toggleSection(_ section: Int) {
        guard let module = modules[section] else { return }
        if isSectionExpanded(section) {
            collapsedIDs[courseID]?.append(module.id)
        } else {
            collapsedIDs[courseID]?.removeAll { $0 == module.id }
        }
        tableView.reloadSections([section], with: .automatic)
    }

    private func showLockedMessage(module: Module) {
        guard let message = module.lockedMessage else { return }
        let alert = UIAlertController(
            title: String(localized: "Locked", bundle: .core),
            message: message,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(
            title: String(localized: "OK", bundle: .core),
            style: .default,
            handler: nil
        ))
        env.router.show(alert, from: self)
    }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard isSectionExpanded(section) else { return 0 }
        return max(modules[section]?.items.count ?? 0, 1)
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let item = modules[indexPath.section]?.items[safeIndex: indexPath.row] else {
            return tableView.dequeue(for: indexPath) as EmptyCell
        }
        let cell: ModuleItemCell = tableView.dequeue(for: indexPath)
        cell.update(item, indexPath: indexPath, color: color, publishInteractor: publishInteractor, host: self)
        return cell
    }
}

extension ModuleListViewController: UITableViewDelegate {
    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard let module = modules[indexPath.section], module.items.count > indexPath.row else { return }
        let item = module.items[indexPath.row]
        if let masteryPath = item.masteryPath, masteryPath.needsSelection {
            let viewController = MasteryPathViewController.create(masteryPath: masteryPath)
            viewController.delegate = self
            env.router.show(viewController, from: self)
            return
        }
        guard let htmlURL = item.htmlURL else {
            tableView.deselectRow(at: indexPath, animated: true)
            return
        }
        env.router.route(
            to: htmlURL,
            from: self,
            options: .detail
        )
    }

    public func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        moduleID = nil // stop auto scrolling
    }
}

extension ModuleListViewController {
    private struct RowID: Equatable {
        let moduleID: String
        /// Nil for the row that says that the module is empty.
        let itemID: String?
    }

    class EmptyCell: UITableViewCell {
        override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
            super.init(style: .default, reuseIdentifier: reuseIdentifier)
            backgroundColor = .backgroundLightest
            isUserInteractionEnabled = false
            fullDivider = true
            let label = UILabel()
            label.translatesAutoresizingMaskIntoConstraints = false
            label.text = String(localized: "This module is empty.", bundle: .core)
            label.textAlignment = .center
            label.font = .scaledNamedFont(.medium12)
            label.textColor = .textDark
            contentView.addSubview(label)
            label.pin(inside: contentView, leading: 8, trailing: -8, top: 12, bottom: 12)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }
    }
}

extension ModuleListViewController: MasteryPathDelegate {
    func didSelectMasteryPath(id: String, inModule moduleID: String, item itemID: String) {
        spinnerView.isHidden = false
        let request = PostSelectMasteryPath(
            courseID: courseID,
            moduleID: moduleID,
            moduleItemID: itemID,
            assignmentSetID: id
        )
        env.api.makeRequest(request) { [weak self] _, _, error in performUIUpdate {
            self?.spinnerView.isHidden = true
            if let error = error {
                self?.showError(error)
                return
            }
            self?.refresh()
        } }
    }
}

extension ModuleListViewController: DefaultViewProvider {
    public var defaultViewRoute: DefaultViewRouteParameters? { "/empty" }
    public func setDefaultViewRoute(_ route: DefaultViewRouteParameters?) {}
}
