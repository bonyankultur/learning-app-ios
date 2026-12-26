//
// This file is part of Canvas.
// Copyright (C) 2018-present  Instructure, Inc.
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
import UIKit
import SwiftUI

public protocol ColorDelegate: AnyObject {
    var iconColor: UIColor? { get }
}

public class SyllabusSummaryViewController: UITableViewController {
    private(set) var env = AppEnvironment.shared
    var courseID: String!
    var context: Context { Context(.course, id: courseID) }
    public weak var colorDelegate: ColorDelegate?
    public var titleSubtitleView: TitleSubtitleView = TitleSubtitleView.create()
    private var shownIDs: [String] = []
    private var lostID: String?
    private var subscriptions = Set<AnyCancellable>()

    public lazy var summary = env.subscribe(GetSyllabusSummary(context: context)) { [weak self] in
        self?.update()
    }

    lazy var course = env.subscribe(GetCourse(courseID: courseID)) { [weak self] in
        self?.update()
    }

    lazy var color = env.subscribe(GetCustomColors()) { [weak self] in
        self?.update()
    }

    private var emptyPandaViewController: CoreHostingController<InteractivePanda> = {
        let vc = CoreHostingController(
            InteractivePanda(
                scene: SpacePanda(),
                title: Text("No syllabus", bundle: .core),
                subtitle: Text("There is no syllabus to display.", bundle: .core)
            )
        )
        vc.view.backgroundColor = .backgroundLightest
        return vc
    }()

    public static func create(courseID: String, colorDelegate: ColorDelegate? = nil, env: AppEnvironment) -> SyllabusSummaryViewController {
        let viewController = SyllabusSummaryViewController(nibName: nil, bundle: nil)
        viewController.courseID = courseID
        viewController.colorDelegate = colorDelegate
        viewController.env = env
        return viewController
    }

    override public func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .backgroundLightest
        tableView.backgroundColor = .backgroundLightest
        tableView.separatorInset = .zero
        tableView.tableFooterView = UIView()
        tableView.registerCell(SyllabusSummaryItemCell.self)

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(refresh(_:)), for: .primaryActionTriggered)
        tableView.refreshControl = refresh

        course.refresh()
        color.refresh()

        summary.exhaust(force: true)

        NotificationCenter.default
            .publisher(for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in
                guard self?.viewIfLoaded?.window != nil else { return }
                self?.refreshIfOld()
            }
            .store(in: &subscriptions)
    }

    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshIfOld()
    }

    private func refreshIfOld() {
        guard !summary.pending, summary.isOlderThanAMinute else { return }
        summary.exhaust(force: true)
    }

    private func showLoadError(isLoading: Bool) {
        LoadErrorView.update(in: view, isShown: !isLoading && summary.hasOnlyError, isLoading: isLoading, error: summary.error) { [weak self] in
            self?.course.refresh()
            self?.summary.exhaust(force: true)
        }
    }

    func update() {
        let isPending = summary.pending || course.pending
        // Saved rows do not wait for the answer.
        guard !isPending || !summary.isEmpty else {
            // "No syllabus" stays until another answer comes.
            if emptyPandaViewController.parent == nil { showLoadError(isLoading: true) }
            return
        }

        if !isPending, tableView.refreshControl?.isRefreshing == true {
            tableView.refreshControl?.endRefreshing()
        }

        showLoadError(isLoading: false)
        if !isPending { showNotUpdatedLine(summary.isNotUpdated, under: tableView) }
        if summary.isEmpty, !summary.hasOnlyError {
            tableView.backgroundColor = .clear
            addChild(emptyPandaViewController)
            emptyPandaViewController.didMove(toParent: self)
            tableView.addSubview(emptyPandaViewController.view)
            emptyPandaViewController.view.pin(inside: tableView)
            NSLayoutConstraint.activate([
                emptyPandaViewController.view.heightAnchor.constraint(equalTo: view.heightAnchor),
                emptyPandaViewController.view.widthAnchor.constraint(equalTo: view.widthAnchor)
            ])
        } else if emptyPandaViewController.parent != nil, emptyPandaViewController.view.superview != nil {
            emptyPandaViewController.removeFromParent()
            emptyPandaViewController.view.removeFromSuperview()
        }
        tableView.reloadData(
            rowID: { shownIDs[safeIndex: $0.row] },
            update: { shownIDs = summary.all.map { $0.id } },
            newPath: { id in shownIDs.firstIndex(of: id).map { IndexPath(row: $0, section: 0) } },
            lostRow: &lostID
        )
        if !summary.pending { lostID = nil }
    }

    @objc func refresh(_ sender: UIRefreshControl) {
        summary.exhaust(force: true)
    }

    override public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return summary.count
    }

    override public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeue(SyllabusSummaryItemCell.self, for: indexPath)
        let item = summary[indexPath.row]
        let color = colorDelegate?.iconColor ?? course.first?.color
        cell.update(item, indexPath: indexPath, color: color)
        return cell
    }

    override public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let item = summary[indexPath]
        if let url = item?.htmlURL {
            env.router.route(to: url, from: self)
        }
    }
}

class SyllabusSummaryItemCell: UITableViewCell {
    @IBOutlet weak var dateLabel: DynamicLabel!
    @IBOutlet weak var itemNameLabel: DynamicLabel!
    @IBOutlet weak var subtitleLabel: DynamicLabel!
    @IBOutlet weak var stackView: UIStackView!
    @IBOutlet weak var iconImageView: UIImageView!

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .subtitle, reuseIdentifier: reuseIdentifier)
        loadFromXib()
        setupCell()
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
        loadFromXib()
        setupCell()
    }

    func setupCell() {
        backgroundColor = .backgroundLightest
    }

    func update(_ item: Plannable?, indexPath: IndexPath, color: UIColor?) {
        backgroundColor = .backgroundLightest
        itemNameLabel?.setText(item?.title, style: .textCellTitle)
        subtitleLabel.setText(item?.discussionCheckpointStep?.text, style: .textCellSupportingText)
        iconImageView?.image = item?.icon
        iconImageView?.tintColor = color
        dateLabel?.setText(item?.dateFormatted ?? DueDateFormatter.noDueDateText, style: .textCellSupportingText)
        accessibilityIdentifier = "itemCell.\(item?.id ?? "")"
        selectedBackgroundView = ContextCellBackgroundView.create(color: color)
    }
}
