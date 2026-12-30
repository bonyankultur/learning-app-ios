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

import Foundation
import Combine
import CombineExt
import CoreData
import SwiftUI
import WidgetKit
import WebKit

public protocol AppEnvironmentDelegate {
    var environment: AppEnvironment { get }
}

open class AppEnvironment {
    public enum App: String {
        case parent, student, teacher, horizon
    }

    public private(set) lazy var sharedHandInReceiver = SharedHandInReceiver(env: self)
    public internal(set) lazy var uploadManager = UploadManager(
        env: self,
        identifier: "com.instructure.core.file-uploads"
    )

    public var app: App?
    public var experience = CurrentValueRelay<Experience>(.academic)
    public var api: API
    public var database: NSPersistentContainer
    public var globalDatabase: NSPersistentContainer = NSPersistentContainer.shared
    public var logger: LoggerProtocol
    public var router: Router
    public var currentSession: LoginSession? {
        didSet {
            // A renewed login of the same person, and the one after the question to log in again, count from now on.
            if let currentSession, currentSession == sessionOpenedByPerson { sessionOpenedByPerson = currentSession }
            guard currentSession?.uniqueID != oldValue?.uniqueID else { return }
            performUIUpdate { NotificationCenter.default.post(name: AppEnvironment.accountAtWorkDidChange, object: nil) }
            keptForPerson.removeAll()
            #if TEST_MENU
            FaultLog.shared.clear()
            #endif
        }
    }
    /// True while an account works in the background, for example for the nightly download. It is the current one then, but nobody sees it.
    public private(set) var isLoggedInSilently = false
    /// The account that a person has opened. It stays while another one works in the background, and it is nil if nobody has opened one.
    private(set) var sessionOpenedByPerson: LoginSession? {
        didSet {
            guard oldValue?.uniqueID != sessionOpenedByPerson?.uniqueID else { return }
            performUIUpdate {
                // At the start of the app nobody was here before, and the number on the icon stays until there is a new one.
                if oldValue != nil { TabBarBadgeCounts.personDidChange() }
                NotificationCenter.default.post(name: AppEnvironment.personDidChange, object: nil)
            }
        }
    }
    /// `currentSession` is another account now. That can be one that only works in the background.
    static let accountAtWorkDidChange = Notification.Name("AppEnvironment.accountAtWorkDidChange")
    /// Another person has opened the app, or nobody is here any more.
    static let personDidChange = Notification.Name("AppEnvironment.personDidChange")
    /// Whose pages are on the screen. What a person makes there belongs to this account, also while another one works in the background.
    /// Nil if nobody has opened the app.
    public var sessionOnScreen: LoginSession? { sessionOpenedByPerson ?? (isLoggedInSilently ? nil : currentSession) }
    /// Nothing can go out for the person on the screen then, because each request would have the login of the other account.
    public var isBusyForAnotherAccount: Bool {
        guard let sessionOpenedByPerson else { return false }
        return sessionOpenedByPerson != currentSession
    }
    /// Open connections that a screen can use again, by a name that the screen chooses. They belong to the person who is logged in,
    /// so they go when that person changes or leaves, and they are never written to the phone.
    public var keptForPerson: [String: Any] = [:]
    /// True if one of them has something that did not reach the server. It goes with them, and nobody would hear of it.
    var hasUnsentWorkInMemory: Bool {
        root.keptForPerson.values.contains { ($0 as? HoldsUnsentWork)?.hasUnsentWork == true }
    }
    public var userDefaults: SessionDefaults? {
        didSet {
            k5.sessionDefaults = userDefaults
        }
    }
    public var lastLoginAccount: APIAccountResult?
    public private(set) var k5 = K5State()
    public weak var loginDelegate: LoginDelegate?
    public var userDidLogin: (() -> Void)?

    public weak var window: UIWindow?
    open var isTest: Bool { false }
    private var subscriptions = Set<AnyCancellable>()

    public init() {
        self.database = globalDatabase
        self.api = API()
        self.router = Router(routes: []) { _, _, _, _ in }
        self.logger = Logger.shared
    }

    open var root: AppEnvironment { self }
    public var isRoot: Bool { root === self }

    public var sessionShardID: String? { currentSession?.accessToken?.shardID }

    // This can be different from `sessionShardID` for cross-shard setup.
    // See `AppEnvironmentOverride` impl. for it. Only applies to Courses & Groups.
    public var contextShardID: String? { sessionShardID }

    public func transformContentIDsToLocalForm(params: [String: String], url: URLComponents) -> ([String: String], URLComponents) {
        return (params, url)
    }

    /**
     - parameters:
        - isSilent: If this parameter is true then the method won't trigger a widget refresh
     and also won't update the last logged in user data. Useful if we want to do something in
     the background with a user logged into the app while it's not the currently active user.
     */
    public func userDidLogin(session: LoginSession, isSilent: Bool = false) {
        // If the interactor was re-created using the global database
        // we have to reset and re-initialize it to use the session's DB
        OfflineModeAssembly.reset()
        database = NSPersistentContainer.create(session: session)
        OfflineModeAssembly.make()
        api = API(session)
        currentSession = session
        isLoggedInSilently = isSilent
        userDefaults = SessionDefaults(sessionID: session.uniqueID)
        router.courseTabUrlInteractor?.clearEnabledTabs()
        router.courseTabUrlInteractor?.setupTabSubscription()
        router.contextBaseUrlInteractor.setupTabSubscription()

        if isSilent {
            return
        }
        sessionOpenedByPerson = session
        WebStore.open(for: session)

        refreshWidgets()
        saveAccount(for: session)

        if AppEnvironment.shared.app != .horizon {
            Just(())
                .receive(on: RunLoop.main)
                .flatMap { CoreWebView.deleteAllCookies() }
                .sink {
                    CoreWebView.refreshKeepAliveCookies()
                }
                .store(in: &subscriptions)
        }
    }

    public func userDidLogout(session: LoginSession) {
        // Nobody can send it after the logout, and the next person on the phone must not find it. A child's view is not a login: when it
        // ends, its work waits for the next time.
        if !session.isChildView { UnsentWork.remove(of: session, env: self) }
        if session == sessionOpenedByPerson { sessionOpenedByPerson = nil }
        WebStore.remove(of: session)
        // Small pictures of files go through it.
        URLCache.shared.removeAllCachedResponses()

        guard session == currentSession else {
            // An account that is removed on the start page. Its files must go too.
            return deleteUserData(session: session)
        }
        OfflineModeAssembly.reset()
        database = globalDatabase
        api = API()
        k5.userDidLogout()
        currentSession = nil
        userDefaults = nil
        router.courseTabUrlInteractor?.cancelTabSubscription()
        router.contextBaseUrlInteractor.cancelTabSubscription()
        refreshWidgets()
        deleteUserData(session: session)
        if AppEnvironment.shared.app == .horizon {
            // doing cleanup of webviews so that logged in user data is not available
            WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                                    modifiedSince: Date(timeIntervalSince1970: 0),
                                                    completionHandler: {})
        }
    }

    public func switchExperience(_ experience: Experience) {
        self.experience.accept(experience)
    }

    /// A widget calls it too, and not on the main thread. So there must be nothing of WebKit in it.
    public func widgetUserDidLogout() {
        OfflineModeAssembly.reset()
        database = globalDatabase
        api = API()
        k5.userDidLogout()
        currentSession = nil
        sessionOpenedByPerson = nil
        userDefaults = nil
    }

    private func deleteUserData(session: LoginSession) {
        CourseSyncCleanupInteractor(session: session)
            .clean()
            .sink()
            .store(in: &subscriptions)
    }

    public static var shared = AppEnvironment()

    public func subscribe<U>(_ useCase: U, _ callback: @escaping Store<U>.EventHandler = { }) -> Store<U> where U: UseCase {
        return Store(env: self, useCase: useCase.modified(for: self), eventHandler: callback)
    }

    public func subscribe<Model>(scope: Scope, _ callback: @escaping Store<LocalUseCase<Model>>.EventHandler = {}) -> Store<LocalUseCase<Model>> {
        let useCase = LocalUseCase<Model>(scope: scope)
        return subscribe(useCase, callback)
    }

    public var topViewController: UIViewController? {
        let locateTopViewController: () -> UIViewController? = {
            var controller = self.window?.rootViewController
            while controller?.presentedViewController != nil {
                controller = controller?.presentedViewController
            }
            return controller
        }

        if Thread.isMainThread {
            return locateTopViewController()
        } else {
            return DispatchQueue.main.sync { locateTopViewController() }
        }
    }

    private var startupIsCompleted = false
    private var startupTasks: [() -> Void] = []

    public func performAfterStartup(task: @escaping () -> Void) {
        guard !startupIsCompleted else { return task() }
        startupTasks.append(task)
    }

    public func startupDidComplete() {
        guard !startupIsCompleted else { return }
        startupIsCompleted = true
        for task in startupTasks { task() }
        startupTasks.removeAll()
    }

    /// For a person who gets no view. What has waited must not open for them, and not for the next person.
    public func startupDidEndWithoutView() {
        startupTasks.removeAll()
        startupIsCompleted = true
    }

    public var errorHandler: ((Error, UIViewController?) -> Void)?

    public func reportError(_ error: Error?, from controller: UIViewController? = nil) {
        guard let error = error else { return }
        errorHandler?(error, controller ?? topViewController)
    }

    public func refreshWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
    }

    public func saveAccount(for session: LoginSession) {
        guard let lastLoginAccount = lastLoginAccount, session.baseURL.host == lastLoginAccount.domain else { return }
        let data = try? APIJSONEncoder().encode(lastLoginAccount)
        UserDefaults.standard.set(data, forKey: "lastLoginAccount")
    }

    public func tabBar(isVisible: Bool) {
        let currentTabBar = (window?.rootViewController as? UITabBarController)
        if let currentTabBar = currentTabBar as? CoreTabBarController {
            // Inside a class on an iPad the tabs stay away, also when the page does not need their place.
            currentTabBar.pageHidesTabs = !isVisible
        } else {
            currentTabBar?.setTabBarHidden(!isVisible, animated: false)
        }
    }

    public func switchToTab(at index: Int) {
        (window?.rootViewController as? UITabBarController)?.selectedIndex = index
    }

    public func getTabHostingController<T: View>(
        at index: Int,
        of type: T.Type
    ) -> CoreHostingController<T>? {
        guard
            let tabBar = window?.rootViewController as? UITabBarController,
            let nav = tabBar.viewControllers?[index] as? UINavigationController,
            let host = nav.viewControllers.first as? CoreHostingController<T>
        else {
            return nil
        }
        return host
    }

    public func navigationBar(isVisible: Bool) {
        let currentTabBar = (window?.rootViewController as? UITabBarController)
        if let currentNavigation = currentTabBar?.selectedViewController as? UINavigationController {
            currentNavigation.setNavigationBarHidden(!isVisible, animated: false)
        }
    }

    public var apiHost: String? {
        currentSession?.baseURL.host()
    }
}
