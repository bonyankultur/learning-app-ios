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

import PhotosUI
import UIKit

/// A page that keeps what a person makes there, so that it is still there after the page has closed.
protocol KeepsUnsentWork: UIViewController {
    /// False while something is not saved, for example because the phone is full.
    var keepsUnsentWork: Bool { get }
    /// The page closes because the user changes, and not with a button of its own.
    func willCloseForAnotherUser()
}

extension KeepsUnsentWork {
    func willCloseForAnotherUser() {}
}

/// The pages that lie over the first one. Most of them can hold a text or a recording that is only there.
public enum UnsentPages {
    static let willCloseForAnotherUser = Notification.Name("UnsentPages.willCloseForAnotherUser")

    /// What goes away if these pages close now.
    public enum Loss {
        case nothing
        case recording
        /// An answer that is written in the web page of a discussion.
        case discussion
        /// The app does not know what is on a page, or a page could not save it.
        case unknown
    }

    /// If it is not `nothing`, a person must hear it before these pages close.
    public static func loss(env: AppEnvironment = .shared) -> Loss {
        // Some of it belongs to a page that is closed already.
        guard !env.hasUnsentWorkInMemory else { return .unknown }
        return loss(of: pages(env: env))
    }

    private static func loss(of pages: [UIViewController]) -> Loss {
        let recordings = UnsentRecording.all
        let others = pages.filter { page in !recordings.contains { $0.page === page } }
        // Only the pages on top are asked. A picker of the system that lies directly over a tab can belong to a web page there, such as a
        // discussion, in which the person has written something.
        if let first = others.first, isPickerOfTheSystem(first) { return .unknown }
        guard others.allSatisfy(losesNothing) else { return .unknown }
        return recordings.isEmpty ? .nothing : .recording
    }

    /// Asks the discussions in the tabs too, also one in a module or behind another page. A person who only reads there loses nothing.
    ///
    /// The app cannot know what a person writes in an external tool or a web address of a module, because that page belongs to somebody
    /// else. So there is no warning for those.
    /// - parameters:
    ///   - loss: The answer of `loss(env:)`.
    ///   - pages: The pages that close, if not all of them do.
    ///   - timeout: A discussion that does not answer in this time can hold something.
    public static func addDiscussions(
        to loss: Loss,
        in pages: [UIViewController]? = nil,
        env: AppEnvironment = .shared,
        timeout: TimeInterval = 2,
        completion: @escaping (Loss) -> Void
    ) {
        let pages = pages ?? [env.window?.rootViewController].compactMap { $0 }
        // A conversation in a tab has a text that the phone can not save.
        if pages.flatMap({ unsavedTalks(in: $0) }).contains(where: { !$0.keepsUnsentWork }) { return completion(.unknown) }
        let webViews = loss == .unknown ? [] : pages.flatMap { discussions(in: $0) }
        ask(webViews, timeout: timeout) { replies in
            let answers = replies.map { $0.hasText }
            if answers.allSatisfy({ $0 == false }) { return completion(loss) }
            completion(loss == .nothing && !answers.contains(nil) ? .discussion : .unknown)
        }
    }

    /// Nil if the page did not answer in time.
    private typealias Reply = (webView: CoreWebView, hasText: Bool?)

    private static func ask(_ webViews: [CoreWebView], timeout: TimeInterval = 2, completion: @escaping ([Reply]) -> Void) {
        guard !webViews.isEmpty else { return completion([]) }
        var replies: [Reply] = []
        for webView in webViews {
            webView.askForUnsentText(timeout: timeout) { hasText in
                replies.append((webView, hasText))
                if replies.count == webViews.count { completion(replies) }
            }
        }
    }

    /// The page with the choice has closed, and the person can open it again before a discussion has answered. The first choice counts.
    private static var isAskingBeforeChange = false
    /// A person can tap a notice while the check for another link still runs. The last tap counts then, and it gets a check of its own.
    private static var newerLink: (() -> Void)?

    /// For each menu in which a person chooses another user. Close that menu first: it is a page on top too.
    /// - parameters:
    ///   - change: Called at once if nothing is lost, or when the person wants to change all the same.
    public static func askBeforeChangeOfUser(env: AppEnvironment, change: @escaping () -> Void) {
        guard !isAskingBeforeChange else { return }
        isAskingBeforeChange = true
        let account = env.sessionOnScreen
        // The account can also change without this choice, for example with a notice.
        let changeIfStillThere = { if env.sessionOnScreen == account { change() } }
        addDiscussions(to: loss(env: env), env: env) { loss in
            isAskingBeforeChange = false
            // It would open a page for the person who is about to leave.
            newerLink = nil
            guard env.sessionOnScreen == account, let page = env.topViewController else { return changeIfStillThere() }
            LoginAgainViewModel.confirmChangeOfUser(losing: loss, from: page, router: env.router, change: changeIfStillThere)
        }
    }

    /// For a link to a page that is a tab.
    /// - parameters:
    ///   - tabPages: What closes in the tabs, or nil if that is not known. The pages that lie over everything close too, and a discussion or
    ///     an announcement there is asked in the same way: a person who opened it from a notice and only reads loses nothing.
    ///   - open: Called at once if nothing is lost, or when the person wants to leave all the same.
    public static func askBeforeOpeningTab(closing tabPages: [UIViewController]? = nil, env: AppEnvironment, open: @escaping () -> Void) {
        guard !isAskingBeforeChange else {
            newerLink = { askBeforeOpeningTab(closing: tabPages, env: env, open: open) }
            return
        }
        isAskingBeforeChange = true
        let account = env.sessionOnScreen
        let onTop = pages(env: env)
        let inTabs = tabPages ?? [env.window?.rootViewController].compactMap { $0 }
        addDiscussions(to: loss(of: onTop.filter { !isDiscussionToRead($0) }), in: inTabs + onTop, env: env) { loss in
            isAskingBeforeChange = false
            let newer = newerLink
            newerLink = nil
            guard env.sessionOnScreen == account else { return }
            if let newer { return newer() }
            guard loss != .nothing, let page = env.topViewController else { return open() }
            let message = loss == .discussion
                ? String(localized: "Your answer in the discussion is not sent. It is lost if you leave.", bundle: .core)
                : String(localized: "Anything that you have not sent or saved is lost.", bundle: .core)
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(AlertAction(String(localized: "Cancel", bundle: .core), style: .cancel))
            alert.addAction(AlertAction(String(localized: "Leave", bundle: .core), style: .default) { _ in
                UnsentRecording.all.forEach { $0.discard() }
                open()
            })
            env.router.show(alert, from: page, options: .modal())
        }
    }

    // MARK: - The way back

    /// For each step that takes away a page inside the tabs. The announcement or discussion can stand deep in it, for example in a module.
    /// - parameters:
    ///   - leave: Called at once if there is no discussion, soon after if nothing is written, and else only if the person says so.
    static func askBeforeLeaving(_ page: UIViewController, env: AppEnvironment = .shared, leave: @escaping () -> Void) {
        // Perhaps there is room on the phone now.
        if unsavedTalks(in: page).contains(where: { !$0.keepsUnsentWork }) {
            // A second tap can come before the answer.
            guard page.presentedViewController == nil else { return }
            let message = String(localized: "The message cannot be saved, because the storage is full.", bundle: .core)
            return CloseQuestion.ask(on: page, router: env.router, message: message, close: leave)
        }
        let webViews = discussions(in: page)
        guard !webViews.isEmpty else { return leave() }
        ask(webViews) { [weak page] replies in
            // A second tap can come before the answer.
            guard let page, page.presentedViewController == nil else { return }
            let mustAsk = replies.filter { $0.hasText != false }
            if mustAsk.isEmpty { return leave() }
            CloseQuestion.ask(on: page, router: env.router, message: hintAboutHiddenText(mustAsk, in: page), close: leave)
        }
    }

    /// The question can come while the text is not on the screen. Then the person must hear what it is about.
    private static func hintAboutHiddenText(_ replies: [Reply], in page: UIViewController) -> String? {
        guard replies.allSatisfy({ $0.webView.window == nil }) else { return nil }
        let written = replies.filter { $0.hasText == true }.map { $0.webView }
        guard !written.isEmpty else { return String(localized: "Anything that you have not sent or saved is lost.", bundle: .core) }
        // It can be an answer, and also a form of Canvas.
        let hint = String(localized: "You have written something that is not sent.", bundle: .core)
        let inHiddenColumn = hiddenColumns(in: page).flatMap { discussions(in: $0) }
        guard written.allSatisfy({ inHiddenColumn.contains($0) }) else { return hint }
        // Only a large phone has two columns, and only on its side.
        return hint + " " + (UIDevice.current.userInterfaceIdiom == .phone
            ? String(localized: "Turn the phone to see it.", bundle: .core)
            : String(localized: "Make the window wider to see it.", bundle: .core))
    }

    private static func hiddenColumns(in page: UIViewController) -> [UIViewController] {
        if let split = page as? UISplitViewController, split.style != .unspecified, split.isCollapsed,
           let right = split.viewController(for: .secondary) { return [right] }
        return pagesInside(page).flatMap(hiddenColumns)
    }

    /// Also for a conversation with a text that the phone can not save. All others save it by themselves, and nobody asks.
    static func hasDiscussion(in page: UIViewController?) -> Bool { !discussions(in: page).isEmpty || !unsavedTalks(in: page).isEmpty }

    /// True from the start, also while the web page of the discussion is not there yet.
    static func canHoldAnAnswer(_ page: UIViewController) -> Bool {
        isDiscussion(page) || isUnsavedTalk(page) || pagesInside(page).contains(where: canHoldAnAnswer)
    }

    private static func isUnsavedTalk(_ page: UIViewController) -> Bool {
        (page as? CoreHostingController<TalkView>)?.rootView.content.isSaveFailing == true
    }

    private static func unsavedTalks(in page: UIViewController?) -> [CoreHostingController<TalkView>] {
        guard let page else { return [] }
        if isUnsavedTalk(page), let talk = page as? CoreHostingController<TalkView> { return [talk] }
        return pagesInside(page).flatMap { unsavedTalks(in: $0) }
    }

    /// The page of a discussion calls it when it appears. The back button then asks first. A swipe asks too, see `CoreNavigationController`.
    static func watchTheWayBack(of page: UIViewController, env: AppEnvironment) {
        var top = page
        while let parent = top.parent, !(parent is UINavigationController) { top = parent }
        guard let navigation = top.navigationController else { return }
        (navigation as? CoreNavigationController)?.updateWaysBack()
        updateBackButton(of: top, in: navigation, env: env)
    }

    /// In a narrow window, the navigation of the right column lies in that of the left one. Its first page then has a back button too. In a wide
    /// window it has none, and an action would make the system show one.
    static func updateBackButton(of page: UIViewController, in navigation: UINavigationController, env: AppEnvironment = .shared) {
        let hasPageBelow = navigation.viewControllers.first !== page || navigation.parent is UINavigationController
        // Each change starts a new layout, and the layout calls this.
        guard hasPageBelow != (page.navigationItem.backAction != nil) else { return }
        guard hasPageBelow else { return page.navigationItem.backAction = nil }
        page.navigationItem.backAction = UIAction { [weak page] _ in
            if let page { goBack(from: page, env: env) }
        }
    }

    static func goBack(from page: UIViewController, env: AppEnvironment = .shared) {
        askBeforeLeaving(page, env: env) { [weak page] in
            // The page can stand in another column by now. After a second tap, it can be gone already.
            guard let page, let navigation = page.navigationController, navigation.topViewController === page else { return }
            if navigation.viewControllers.first !== page {
                navigation.popViewController(animated: true)
            } else if let outer = navigation.parent as? UINavigationController, outer.viewControllers.last === navigation {
                outer.popViewController(animated: true)
            }
        }
    }

    /// For "Done" and for a swipe down.
    /// - parameter page: A page of the sheet, or its navigation.
    static func closeSheet(of page: UIViewController, env: AppEnvironment = .shared) {
        askBeforeLeaving(page, env: env) { [weak page] in
            // After a second tap, the sheet can be on its way out already. The next step would close the page below it.
            guard let page else { return }
            let sheet = page.navigationController ?? page
            if !sheet.isBeingDismissed { sheet.dismiss(animated: true) }
        }
    }

    private static func discussions(in page: UIViewController?) -> [CoreWebView] {
        guard let page else { return [] }
        if isDiscussion(page) {
            return Array(page.viewIfLoaded?.findAllSubviews(ofType: CoreWebView.self) ?? [])
        }
        return pagesInside(page).flatMap { discussions(in: $0) }
    }

    /// In a module, the page before this one stays loaded beside it. The person has given up its text already, so nobody asks for it again.
    private static func pagesInside(_ page: UIViewController) -> [UIViewController] {
        if let pages = page as? PagesViewController { return [pages.currentPage] }
        if let split = page as? UISplitViewController {
            // The columns are children only after the view has loaded.
            var pages = split.viewControllers + split.children
            // In a narrow window, a class shows only its left column. The system keeps the right one, and it closes with the class.
            if split.style != .unspecified, let right = split.viewController(for: .secondary) { pages.append(right) }
            return pages.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        }
        return page.children
    }

    /// The app shows only discussions and announcements with this screen.
    private static func isDiscussion(_ page: UIViewController) -> Bool {
        page is CoreHostingController<EmbeddedWebPageContainerScreen>
    }

    /// A form can hold a title, and the web page does not count that as something written. So a form over the tabs stays unknown.
    private static func isDiscussionToRead(_ page: UIViewController) -> Bool {
        (page as? CoreHostingController<EmbeddedWebPageContainerScreen>)?.rootView.content.isForReading == true
    }

    /// Call it before the pages close for another user, while the account of this one is still open.
    public static func willCloseForAnotherUser(env: AppEnvironment = .shared) {
        // A page in a tab can have a text too, for example the field of a conversation.
        NotificationCenter.default.post(name: willCloseForAnotherUser, object: nil)
        UnsentRecording.all.forEach { $0.discard() }
        pages(env: env).forEach { ($0 as? KeepsUnsentWork)?.willCloseForAnotherUser() }
    }

    static func losesNothing(_ page: UIViewController) -> Bool {
        switch page {
        case let page as KeepsUnsentWork: page.keepsUnsentWork
        // The camera can hold a picture or a film that the person has not used yet, and it does not say so.
        case let picker as UIImagePickerController: picker.sourceType != .camera
        // The files and pictures of the phone stay where they are.
        default: isPickerOfTheSystem(page) || page.viewIfLoaded?.hasLosesNothingMark == true
        }
    }

    private static func isPickerOfTheSystem(_ page: UIViewController) -> Bool {
        page is UIDocumentPickerViewController || page is PHPickerViewController || page is UIImagePickerController
    }

    private static func pages(env: AppEnvironment) -> [UIViewController] {
        var pages: [UIViewController] = []
        var next = env.window?.rootViewController?.presentedViewController
        while let page = next {
            next = page.presentedViewController
            if page is UIAlertController { continue }
            // The camera and the library are navigation controllers too, but the pages in them belong to the system.
            let inside = page is UIImagePickerController ? nil : (page as? UINavigationController)?.viewControllers
            pages += inside ?? [page]
        }
        return pages
    }
}

extension BottomSheetPickerViewController: KeepsUnsentWork {
    /// It only asks what comes next.
    var keepsUnsentWork: Bool { true }
}
