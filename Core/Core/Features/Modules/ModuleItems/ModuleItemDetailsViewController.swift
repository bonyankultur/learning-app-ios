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
    @IBOutlet weak var lockExplanationPlace: UIView!
    @IBOutlet weak var lockedTitleLabel: UILabel!
    @IBOutlet weak var lockedStateLabel: UILabel!
    @IBOutlet weak var spinnerView: CircleProgressView!

    let lockExplanation = CoreWebView()
    private var env: AppEnvironment = .defaultValue
    /// The login of the person who has opened the page. The page can live until the answer comes, and the account can change before that.
    private var api: API!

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
    /// The page itself, while the saved item is on it and the answer is on its way. The person can read it and go on before that, and the item
    /// must count as seen all the same. Else the next one can stay locked.
    private var selfUntilAnswer: ModuleItemDetailsViewController?
    /// Another item has taken the place of this page. The page can still be loaded beside it.
    private var hasLeft = false
    /// Another page or another tab is in front of this one, and the person can come back to it.
    private var isCovered = false
    /// The person has had the content before their eyes. Only then the item counts as seen.
    private var isSeen = false
    /// An item was done, and the server can open the lock of this one now.
    private var hasToAskAgain = false
    /// What is on the page now. The answer of the server only changes the page if it says something else than the saved item.
    private var shownContent: Content?

    private struct Content: Equatable {
        let type: ModuleItemType?
        let url: URL?
    }
    private var isLocked: Bool { env.app != .teacher && item?.visibleWhenLocked != true && item?.lockedForUser == true }
    /// The item is gone, or the person may not see it any more. After any other fault the page stays.
    private var isRefused: Bool {
        store.error.map { $0.isNotFound || $0.isForbidden || $0.isUnauthorized } == true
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
        controller.api = env.api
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
        lockedStateLabel.text = String(localized: "Locked", bundle: .core)
        lockExplanation.embed(in: lockExplanationPlace, growsWithText: true)
        lockExplanation.backgroundColor = .clear
        spinnerView.isHidden = false
        spinnerView.tellsWhenSlow = true
        refreshItem()
        NotificationCenter.default.addObserver(self, selector: #selector(requirementCompleted), name: .moduleItemRequirementCompleted, object: nil)
        course.refresh()
        colors.refresh()
    }

    /// Not in viewWillAppear: a swipe back that the person stops halfway comes there too, and the end of an old "did disappear" can come after it.
    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard isCovered else { return }
        isCovered = false
        if shownContent != nil { isSeen = true }
        update()
        askAgainIfLocked()
    }

    public override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        isCovered = true
    }

    /// Call it before another item takes the place of this page.
    func personDidLeave() {
        hasLeft = true
    }

    private func refreshItem() {
        store.refresh(force: true) { [weak self] _ in
            self?.askAgainIfLocked()
            self?.selfUntilAnswer = nil
        }
        if store.pending, shownContent != nil { selfUntilAnswer = self }
    }

    /// The item before this one can open the lock, and the server can hear of it after the answer for this page.
    @objc private func requirementCompleted() {
        performUIUpdate { [weak self] in
            self?.hasToAskAgain = true
            self?.askAgainIfLocked()
        }
    }

    /// One time for each item that was done, so that a lock that stays makes no loop. If an answer is on its way, the server can have written
    /// it before that, so the page waits for it and then asks one more time.
    private func askAgainIfLocked() {
        guard hasToAskAgain, !store.pending, !isCovered, !hasLeft else { return }
        hasToAskAgain = false
        if !lockedView.isHidden { refreshItem() }
    }

    private func update() {
        // The list of the modules has saved the item, so its page does not wait for the answer.
        guard store.requested, !store.isLoadingFirstTime, !isMarkingModule else { return }
        // The person has gone on before there was something to see. It must not open behind the next page.
        guard !hasLeft || shownContent != nil else { return }
        // A saved lock can be open since, so it shows only after an answer, or in the offline mode.
        let showLocked = isLocked && !store.pending && store.error == nil
        lockedView.isHidden = !showLocked
        lockedTitleLabel.text = item?.title
        if let lockExplanation = item?.lockExplanation {
            self.lockExplanation.loadHTMLString("<p class=\"lock-explanation\">\(lockExplanation)</p>")
        }
        showContent(isLocked || isRefused ? nil : item.map { Content(type: $0.type, url: $0.url) })
        // The saved item can be one that the app cannot show. Only the answer tells.
        let isEmpty = shownContent == nil && !showLocked
        spinnerView.isHidden = !isEmpty || !store.pending
        errorView.update(isShown: isEmpty && !store.pending, error: store.error)
        container.isHidden = shownContent == nil
        // The saved item can be old, so only the answer counts here.
        if shownContent != nil, isSeen, !store.pending, store.error == nil,
           item?.completionRequirementType == .must_view, item?.completed == false, item?.lockedForUser == false {
            markAsViewed()
        }
        updateNavBar()
    }

    private func showContent(_ content: Content?) {
        if let content, content == shownContent { return }
        children.forEach { $0.unembed() }
        observations = nil
        // The buttons of the old inner page go with it.
        if shownContent != nil { navigationItem.rightBarButtonItems = [] }
        shownContent = nil
        guard let content, let viewController = itemViewController() else {
            isSeen = false
            return
        }
        shownContent = content
        if !isCovered { isSeen = true }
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
        if item?.completionRequirementType == .must_mark_done, !isLocked, !isRefused, navigationItem.rightBarButtonItems?.contains(optionsButton) != true {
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
        refreshItem()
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
        api.makeRequest(request) { [weak self] _, _, error in performUIUpdate {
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
        // The page can be gone before the answer. An `API` that nobody holds does not renew an old login.
        api.makeRequest(request) { [weak self, api] _, _, error in performUIUpdate {
            withExtendedLifetime(api) {}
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
