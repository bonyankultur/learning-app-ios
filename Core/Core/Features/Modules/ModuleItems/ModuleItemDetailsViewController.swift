//
// This file is part of Canvas.
// Copyright (C) 2020-present  Instructure, Inc.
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

public final class ModuleItemDetailsViewController: UIViewController, ColoredNavViewProtocol, ErrorViewController {

    var courseID: String!
    var moduleID: String!
    var itemID: String!
    var offlineModeInteractor: OfflineModeInteractor = OfflineModeAssembly.make()

    @IBOutlet weak var container: UIView!
    @IBOutlet weak var errorView: ListErrorView!
    @IBOutlet weak var lockedView: UIView!
    @IBOutlet weak var lockExplanation: CoreWebView!
    @IBOutlet weak var lockedTitleLabel: UILabel!
    @IBOutlet weak var spinnerView: CircleProgressView!

    private var env: AppEnvironment = .defaultValue

    private lazy var optionsButton = UIBarButtonItem(image: UIImage.moreLine, style: .plain, target: self, action: #selector(optionsButtonPressed))

    lazy var store = env.subscribe(GetModuleItem(courseID: courseID, moduleID: moduleID, itemID: itemID)) { [weak self] in
        self?.update()
    }

    public var color: UIColor?
    public var titleSubtitleView = TitleSubtitleView.create()
    lazy var colors = env.subscribe(GetCustomColors()) { [weak self] in
        self?.updateNavBar()
    }
    lazy var course = env.subscribe(GetCourse(courseID: courseID)) { [weak self] in
        self?.updateNavBar()
    }

    private var item: ModuleItem? { store.first }
    private var observations: [NSKeyValueObservation]?
    private var isMarkingModule = false
    private var isMarkingAsViewed = false
    /// What is on the page now. The answer of the server only changes the page if it says something else than the saved item.
    private var shownContent: Content?

    private struct Content: Equatable {
        let type: ModuleItemType?
        let url: URL?
    }
    private var isOfflineStudioItem: Bool {
        guard
            offlineModeInteractor.isNetworkOffline(),
            case let .externalTool(_, url) = item?.type
        else { return false }
        return url.isStudioMediaLTILaunchURL
    }

    public static func create(env: AppEnvironment, courseID: String, moduleID: String, itemID: String) -> Self {
        let controller = loadFromStoryboard()
        controller.env = env
        controller.courseID = courseID
        controller.moduleID = moduleID
        controller.itemID = itemID
        return controller
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .backgroundLightest
        if #available(iOS 26, *) {
            navigationItem.title = String(localized: "Module Item", bundle: .core)
        } else {
            setupTitleViewInNavbar(title: String(localized: "Module Item", bundle: .core))
        }
        Analytics.shared.logEvent("module_item", parameters: ["moduleID": moduleID!, "itemID": itemID!])
        errorView.isHidden = true
        errorView.retry = { [weak self] in self?.retryButtonPressed() }
        lockedView.isHidden = true
        lockExplanation.backgroundColor = .clear
        spinnerView.isHidden = false
        spinnerView.tellsWhenSlow = true
        store.refresh(force: true)
        course.refresh()
        colors.refresh()
    }

    private func update() {
        // The list of the modules has saved the item, so its page does not wait for the answer.
        guard store.requested, !store.isLoadingFirstTime, !isMarkingModule else { return }
        let showLocked = env.app != .teacher && item?.visibleWhenLocked != true && item?.lockedForUser == true
        lockedView.isHidden = !showLocked
        lockedTitleLabel.text = item?.title
        if let lockExplanation = item?.lockExplanation {
            self.lockExplanation.loadHTMLString("<p class=\"lock-explanation\">\(lockExplanation)</p>")
        }
        showContent(showLocked ? nil : item.map { Content(type: $0.type, url: $0.url) })
        // The saved item can be one that the app cannot show. Only the answer tells.
        let isEmpty = shownContent == nil && !showLocked
        spinnerView.isHidden = !isEmpty || !store.pending
        errorView.update(isShown: isEmpty && !store.pending, error: store.error)
        container.isHidden = shownContent == nil
        // The saved item can be old, so only the answer counts here.
        if shownContent != nil, !store.pending, store.error == nil,
           item?.completionRequirementType == .must_view, item?.completed == false, item?.lockedForUser == false {
            markAsViewed()
        }
        updateNavBar()
    }

    private func showContent(_ content: Content?) {
        if let content, content == shownContent { return }
        children.forEach { $0.unembed() }
        observations = nil
        shownContent = nil
        guard let content, let viewController = itemViewController() else { return }
        shownContent = content
        embed(viewController, in: container)
        navigationItem.rightBarButtonItems = item?.completionRequirementType == .must_mark_done ? [optionsButton] : []
        observations = syncNavigationBar(with: viewController)
        NotificationCenter.default.post(name: .moduleItemViewDidLoad, object: nil, userInfo: [
            "moduleID": moduleID!,
            "itemID": itemID!
        ])
    }

    private func updateNavBar() {
        // When embedded view controllers adapt course color for their own spinner view,
        // we should enable this line below.
        // spinnerView.color = course.first?.color
        if #available(iOS 26, *) {
            navigationItem.subtitle = course.first?.nameWithClass
        } else {
            updateNavBar(subtitle: course.first?.nameWithClass, color: course.first?.color)
        }

        let title: String
        switch item?.type {
        case .assignment:
            title = String(localized: "Assignment Details", bundle: .core)
        case .discussion:
            title = String(localized: "Discussion Details", bundle: .core)
        case .externalTool where isOfflineStudioItem:
            title = item?.title ?? String(localized: "External Tool", bundle: .core)
        case .externalTool:
            title = String(localized: "External Tool", bundle: .core)
        case .externalURL:
            title = String(localized: "External URL", bundle: .core)
        case .file:
            title = String(localized: "File Details", bundle: .core)
        case .quiz:
            title = String(localized: "Quiz Details", bundle: .core)
        case .page:
            title = String(localized: "Page Details", bundle: .core)
        case nil, .subHeader:
            title = String(localized: "Module Item", bundle: .core)
        }

        if #available(iOS 26, *) {
            // The inner page can have a better one, for example the name of the file.
            navigationItem.title = children.first?.navigationItem.title ?? title
        } else {
            setupTitleViewInNavbar(title: title)
        }

        // The inner page can have buttons too, and they stay.
        if item?.completionRequirementType == .must_mark_done, navigationItem.rightBarButtonItems?.contains(optionsButton) != true {
            navigationItem.rightBarButtonItems = (navigationItem.rightBarButtonItems ?? []) + [optionsButton]
        }
    }

    private func itemViewController() -> UIViewController? {
        guard let item = item else { return nil }
        switch item.type {
        case .externalURL(let url):
            return ExternalURLViewController.create(env: env, name: item.title, url: url, courseID: item.courseID)
        case let .externalTool(toolID, url):

            if isOfflineStudioItem, let sessionID = env.currentSession?.uniqueID {
                return StudioOfflineModuleItemViewController.create(
                    sessionID: sessionID,
                    courseID: courseID,
                    moduleItemID: itemID,
                    title: item.title
                )
            }

            let tools = LTITools(
                context: .course(courseID),
                id: toolID,
                url: url,
                launchType: .module_item,
                isQuizLTI: item.isQuizLTI,
                moduleID: moduleID,
                moduleItemID: itemID,
                env: env
            )
            return LTIViewController.create(env: env, tools: tools, name: item.title)
        default:
            guard let url = item.url else { return nil }
            let preparedURL = url.appendingOrigin("module_item_details")
            let itemViewController = env.router.match(preparedURL)

            if let itemViewController, let routeTemplate = env.router.template(for: preparedURL) {
                RemoteLogger.shared.logBreadcrumb(route: routeTemplate, viewController: itemViewController)
            }

            return itemViewController
        }
    }

    @objc private func retryButtonPressed() {
        errorView.isHidden = true
        spinnerView.isHidden = false
        store.refresh(force: true)
    }

    @objc private func optionsButtonPressed(_ sender: UIBarButtonItem) {
        let alert = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        alert.addAction(AlertAction(
            item?.completed == true
                ? String(localized: "Mark as Undone", bundle: .core)
                : String(localized: "Mark as Done", bundle: .core),
            style: .default
        ) { [weak self] _ in
            self?.markAsDone()
        })
        alert.addAction(AlertAction(String(localized: "Cancel", bundle: .core), style: .cancel))
        alert.popoverPresentationController?.barButtonItem = sender
        env.router.show(alert, from: self, options: .modal())
    }

    private func markAsDone() {
        spinnerView.isHidden = false
        let request = PutMarkModuleItemDone(courseID: courseID, moduleID: moduleID, moduleItemID: itemID, done: item?.completed == false)
        env.api.makeRequest(request) { [weak self] _, _, error in performUIUpdate {
            self?.spinnerView.isHidden = true
            if let error = error {
                self?.showError(error)
                return
            }
            self?.isMarkingModule = true
            NotificationCenter.default.post(name: .moduleItemRequirementCompleted, object: nil)
        } }
    }

    private func markAsViewed() {
        guard !isMarkingAsViewed else { return }
        isMarkingAsViewed = true
        let request = PostMarkModuleItemRead(courseID: courseID, moduleID: moduleID, moduleItemID: itemID)
        env.api.makeRequest(request) { [weak self] _, _, error in performUIUpdate {
            self?.isMarkingAsViewed = false
            if error == nil {
                self?.isMarkingModule = true
                NotificationCenter.default.post(name: .moduleItemRequirementCompleted, object: nil)
            }
        } }
    }
}

extension Notification.Name {
    public static let moduleItemViewDidLoad = Notification.Name(rawValue: "com.instructure.core.notification.ModuleItemViewDidLoad")
    public static let moduleItemRequirementCompleted = Notification.Name(rawValue: "com.instructure.core.notification.ModuleItemRequirementCompleted")
}
