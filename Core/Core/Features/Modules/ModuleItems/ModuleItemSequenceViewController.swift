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

public final class ModuleItemSequenceViewController: ScreenViewTrackableViewController {
    public typealias AssetType = GetModuleItemSequenceRequest.AssetType

    @IBOutlet weak var pagesContainer: UIView!
    @IBOutlet weak var buttonsContainer: UIView!
    @IBOutlet weak var buttonsHeightConstraint: NSLayoutConstraint!
    @IBOutlet weak var previousButton: UIButton!
    @IBOutlet weak var nextButton: UIButton!

    /// These should get set only once in viewDidLoad
    private var leftBarButtonItems: [UIBarButtonItem]?
    private var rightBarButtonItems: [UIBarButtonItem]?

    private var env: AppEnvironment = .defaultValue
    private var courseID: String!
    public lazy var screenViewTrackingParameters = ScreenViewTrackingParameters(
        eventName: "/courses/\(courseID!)/modules/items"
    )
    private var assetType: AssetType!
    private var assetID: String!
    private var url: URLComponents!
    private var offlineModeInteractor: OfflineModeInteractor!

    let pages = PagesViewController()
    private var hasPage = false
    /// The answer opens another page only if it names another item.
    private var openedItemID: String?
    private var observations: [NSKeyValueObservation]?

    private lazy var store = env.subscribe(GetModuleItemSequence(courseID: courseID, assetType: assetType, assetID: assetID)) { [weak self] in
        self?.update(embed: true)
    }
    private var sequence: ModuleItemSequence? { store.first }

    public static func create(
        env: AppEnvironment,
        courseID: String,
        assetType: AssetType,
        assetID: String,
        url: URLComponents,
        offlineModeInteractor: OfflineModeInteractor = OfflineModeAssembly.make()
    ) -> Self {
        let controller = loadFromStoryboard()
        controller.courseID = courseID
        controller.assetType = assetType
        controller.assetID = assetID
        controller.env = env
        controller.url = url
        controller.offlineModeInteractor = offlineModeInteractor
        return controller
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        leftBarButtonItems = navigationItem.leftBarButtonItems
        rightBarButtonItems = navigationItem.rightBarButtonItems

        if #available(iOS 26, *) {
            // Since titleSubtitleView is in use, we need to set the toolbar appearance to match the screen's
            navigationItem.setNavigationBarBackground(to: .backgroundLightest)
        }

        showSequenceButtons(prev: false, next: false)
        pages.scrollView.isScrollEnabled = false
        embed(pages, in: pagesContainer)

        previousButton.setTitle(String(localized: "Previous", bundle: .core), for: .normal)
        nextButton.setTitle(String(localized: "Next", bundle: .core), for: .normal)

        // places the next arrow on the opposite side
        let transform = CGAffineTransform(scaleX: -1, y: 1)
        nextButton.transform = transform
        nextButton.titleLabel?.transform = transform
        nextButton.imageView?.transform = transform

        // Sometimes module links within Pages are referenced by their pageId ("/pages/my-module") instead of their id.
        // When downloading module item sequences for offline usage, we always download with the id field so we need to
        // find the matching `ModuleItem` and replace the assetID for the `GetModuleItemSequence` request.
        if offlineModeInteractor.isOfflineModeEnabled() {
            if Int(assetID) == nil, let model: ModuleItem = env.database.viewContext.fetch(scope: .where(#keyPath(ModuleItem.pageId), equals: assetID)).first {
                store = env.subscribe(GetModuleItemSequence(courseID: courseID, assetType: .moduleItem, assetID: model.id)) { [weak self] in
                    self?.update(embed: true)
                }
            }
        }

        openKnownItem()

        // force refresh because we don't provide a refresh control
        store.refresh(force: true)
    }

    /// The page does not wait for the question which items stand beside it. The two buttons have their place from the start, so that nothing
    /// moves when they come.
    private func openKnownItem() {
        guard let item = knownItem else { return }
        openedItemID = item.id
        setCurrentPage(ModuleItemDetailsViewController.create(env: env, courseID: courseID, moduleID: item.moduleID, itemID: item.id))
        showSequenceButtons(prev: sequence?.prev != nil, next: sequence?.next != nil, keepsPlace: true)
    }

    /// The item, if an earlier answer or the list of the modules has saved it. An item that was taken out of its module stays in the database
    /// without a module, and does not count. Nil if the same thing stands in more than one place, because
    /// only the server knows which one it means.
    private var knownItem: (id: String, moduleID: String)? {
        if let current = sequence?.current { return (current.id, current.moduleID) }
        let assetType: AssetType = self.assetType
        let items: [ModuleItem] = env.database.viewContext.fetch(NSPredicate(key: #keyPath(ModuleItem.courseID), equals: courseID))
        let matches = items.filter { item in
            guard item.module != nil else { return false }
            if assetType == .moduleItem { return item.id == assetID }
            return switch (assetType, item.type) {
            case (.file, .file(let id)), (.discussion, .discussion(let id)), (.assignment, .assignment(let id)), (.quiz, .quiz(let id)),
                 (.page, .page(let id)), (.externalTool, .externalTool(let id, _)): id == assetID
            default: false
            }
        }
        guard matches.count == 1, let match = matches.first else { return nil }
        return (match.id, match.moduleID)
    }

    private func update(embed: Bool) {
        if store.requested, store.pending {
            if !hasPage { LoadErrorView.update(in: view, isShown: false, isLoading: true) {} }
            return
        }
        let isAnotherItem = store.error == nil && sequence != nil && sequence?.current?.id != openedItemID
        if embed, !hasPage || isAnotherItem {
            let viewController = createCurrentViewController()
            if let viewController {
                openedItemID = sequence?.current?.id
                setCurrentPage(viewController)
            }
            LoadErrorView.update(in: view, isShown: viewController == nil && store.hasOnlyError, error: store.error) { [weak self] in
                self?.store.refresh(force: true)
            }
        }
        showSequenceButtons(prev: sequence?.prev != nil, next: sequence?.next != nil)
    }

    private func createCurrentViewController() -> UIViewController? {
        guard let url = url.url else { return nil }
        if let current = sequence?.current {
            return ModuleItemDetailsViewController.create(env: env, courseID: courseID, moduleID: current.moduleID, itemID: current.id)
        } else if assetType != .moduleItem,
                  let match = env.router.match(url.appendingOrigin("module_item_details")) {
            return match
        } else if store.hasOnlyError {
            // The app does not know what this item is, and that is not the same as an item that it cannot show.
            return nil
        } else {
            let external = ExternalURLViewController.create(
                env: env,
                name: String(localized: "Unsupported Item", bundle: .core),
                url: url,
                courseID: courseID
            )
            external.authenticate = true
            return external
        }
    }

    private func showSequenceButtons(prev: Bool, next: Bool, keepsPlace: Bool = false) {
        let show = prev || next || keepsPlace
        self.buttonsContainer.isHidden = show == false
        self.buttonsHeightConstraint.constant = show ? 56 : 0
        previousButton.isHidden = prev == false
        nextButton.isHidden = next == false
        self.view.layoutIfNeeded()
    }

    private func show(item: ModuleItemSequenceNode, direction: PagesViewController.Direction? = nil) {
        let details = ModuleItemDetailsViewController.create(env: env, courseID: courseID, moduleID: item.moduleID, itemID: item.id)
        // From here on only the page inside knows its address.
        openedAddress = nil
        setCurrentPage(details, direction: direction)
        store = env.subscribe(GetModuleItemSequence(courseID: courseID, assetType: .moduleItem, assetID: item.id)) { [weak self] in
            self?.update(embed: false)
        }
        // Without a saved answer the buttons stay as they are until the new one comes.
        if let sequence { showSequenceButtons(prev: sequence.prev != nil, next: sequence.next != nil) }
        store.refresh(force: true)
    }

    internal func setCurrentPage(_ page: UIViewController, direction: PagesViewController.Direction? = nil) {
        pages.currentPage?.pauseWebViewPlayback()
        // The old page stays loaded beside the new one for the move, and still hears the server.
        (pages.currentPage as? ModuleItemDetailsViewController)?.personDidLeave()
        pages.setCurrentPage(page, direction: direction)
        hasPage = true
        navigationItem.rightBarButtonItems = rightBarButtonItems
        navigationItem.leftBarButtonItems = leftBarButtonItems
        observations = syncNavigationBar(with: page)
        (navigationController as? CoreNavigationController)?.updateWaysBack()
    }

    @IBAction private func goPrevious() {
        guard let prev = sequence?.prev else { return }
        UnsentPages.askBeforeLeaving(self, env: env) { [weak self] in self?.show(item: prev, direction: .reverse) }
    }

    @IBAction private func goNext() {
        guard let next = sequence?.next else { return }
        UnsentPages.askBeforeLeaving(self, env: env) { [weak self] in self?.show(item: next, direction: .forward) }
    }
}

extension ModuleItemSequenceViewController: FixedBottomBarPage {
    public var fixedBottomBar: UIView? { buttonsContainer }
}
