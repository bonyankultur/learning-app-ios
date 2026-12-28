//
// This file is part of Canvas.
// Copyright (C) 2016-present  Instructure, Inc.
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

import AVKit
import Combine
import Core
import SafariServices
import UIKit
import UserNotifications
import ParentKit
import WidgetKit

enum LoginError: Error {
    /// The server did not let the parent in as the child.
    case childViewRefused
}

@UIApplicationMain
class StudentAppDelegate: UIResponder, UIApplicationDelegate, AppEnvironmentDelegate {
    lazy var window: UIWindow? = ActAsUserWindow(frame: UIScreen.main.bounds, loginDelegate: self)
    private var subscriptions = Set<AnyCancellable>()

    lazy var environment: AppEnvironment = {
        let env = AppEnvironment.shared
        env.loginDelegate = self
        env.router = academicRouter
        env.app = .student
        env.window = window
        return env
    }()

    private lazy var roleView = RoleView(environment: environment)
    private var shouldSetK5StudentView = false
    /// A tapped push of another account: its page opens when that person's view is there.
    private var openAfterLogin: (session: LoginSession, open: () -> Void)?
    private var pushNoticeAddress: PushNoticeAddress?
    private var backgroundFileSubmissionAssembly: FileSubmissionAssembly?

    private var isSavedDataReady = false
    /// By the name of their session. A message has another name than a hand-in, and both can end while the app is closed.
    private var backgroundUploadManagers: [String: UploadManager] = [:]
    private var isLearnerDashboardEnabledOnInstance: Bool = false

    private lazy var todoWidgetRouter = WidgetRouter.createTodoRouter()
    private lazy var gradeListWidgetRouter = WidgetRouter.createGradeListRouter()
    private lazy var courseGradeWidgetRouter = WidgetRouter.createCourseGradeRouter()

    private lazy var analyticsHandler: AnalyticsHandler = .live(environment: environment)

    private lazy var appExperienceInteractor = ExperienceSummaryInteractorLive(environment: environment)

    func application(_: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        SchoolTelemetry.start()
        BackgroundProcessingAssembly.register(scheduler: CoreTaskSchedulerLive(taskScheduler: .shared))
        BackgroundProcessingAssembly.register(taskID: OfflineSyncBackgroundTaskRequest.ID) {
            CourseSyncBackgroundUpdatesAssembly.makeOfflineSyncBackgroundTask()
        }
        BackgroundProcessingAssembly.resolveInteractor().register(taskID: OfflineSyncBackgroundTaskRequest.ID)
        if testing { setupDebugCrashLogging() }
        Analytics.shared.handler = analyticsHandler
        prepareSavedData()
        SharedFile.removeAll()

        #if DEBUG
        UITestHelpers.setup(self)
        #endif

        setupDefaultErrorHandling()
        PushNotificationsInteractor.shared.notificationCenter.delegate = self
        PushPermission.shared.start { UIApplication.shared.registerForPushNotifications() }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        UITableView.setupDefaultSectionHeaderTopPadding()
        Appearance.update()

        listenForExperienceChanges()

        #if TEST_MENU
        TestMenu.start(env: environment)
        #endif

        if launchOptions?[.sourceApplication] as? String == Bundle.teacherBundleID,
           let url = launchOptions?[.url] as? URL,
           let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
           components.path.contains("student_view"),
           let fakeStudent = LoginSession.mostRecent(in: .shared, forKey: .fakeStudents) {
            shouldSetK5StudentView = components.path.contains("k5")
            LoginSession.add(fakeStudent)
        }

        return true
    }

    /// The system can start the app while the phone is locked, also before the first unlock after a restart. The logins and the settings
    /// look empty then. So this waits until the app comes to the front.
    private func prepareSavedData() {
        guard !isSavedDataReady, UIApplication.shared.isProtectedDataAvailable else { return }
        isSavedDataReady = true
        LoginSession.migrateSessionsToBeAccessibleWhenDeviceIsLocked()
        CacheManager.resetAppIfNecessary()
        LostOfflineFolders().deleteOnce()
        AccountBackup.keepSavedAccountsOut()
        LostSharedCopies().delete()
        if !testing { WebStore.removeUnused() }
    }

    /// Fills the window when the system gives it a place on the screen, see StudentSceneDelegate.
    func showFirstScreen() {
        stopNightlyDownload()
        // After a start while the phone was locked, the cleaning must still come before an account opens.
        prepareSavedData()
        SchoolLogin.current?.forgetOtherServers()
        if let session = LoginSession.openedAtStart {
            window?.rootViewController = LoadingViewController.create()
            window?.makeKeyAndVisible()
            userDidLogin(session: session)
        } else {
            window?.rootViewController = LoginNavigationController.create(loginDelegate: self, fromLaunch: true, app: .student)
            window?.makeKeyAndVisible()
            RemoteLogger.shared.logBreadcrumb(route: "/login", viewController: window?.rootViewController)
        }
    }

    func setup(session: LoginSession) {
        environment.userDidLogin(session: session)
        // This is to handle the case where the app is force closed while a background upload was in progress.
        // In this case the upload is canceled and app is not launched with `handleEventsForBackgroundURLSession`
        // so we manually re-connect to the background url session to check if there are any failed uploads.
        // If a debugger is attached to the app, the upload will fail with a `Could not communicate with background transfer service` error.
        if !testing {
            setupFileSubmissionAssemblyForBackgroundUploads(completion: nil)
            environment.uploadManager.findStoppedUploads()
        }

        unowned let unownedSelf = self

        ReactiveStore(useCase: GetUserProfile())
            .getEntities(ignoreCache: true)
            .tryCatch { unownedSelf.catchViewAsStudentLoginError(error: $0, session: session) }
            .flatMap { list in
                let userProfile = list.first
                return unownedSelf.setupUserEnvironment()
                    .flatMap { unownedSelf.getFeatureFlags() }
                    .map { featureFlags in
                        unownedSelf.isLearnerDashboardEnabledOnInstance = featureFlags.isFeatureEnabled(.widget_dashboard)
                    }
                    .flatMap {
                        unownedSelf.analyticsHandler.initializeTracking(environment: unownedSelf.environment) {
                            unownedSelf.checkForWidgetsPresence()
                        }
                    }
                    .map { unownedSelf.requestNotificationAuthorizationForUITests() }
                    .map { unownedSelf.setK5StudentViewIfNeeded(userProfile: userProfile) }
                    .flatMap { unownedSelf.showLanguageAlertIfNeeded(locale: userProfile?.locale ?? session.locale) }
                    .flatMap { unownedSelf.getAndSetBrandTheme() }
                    .eraseToAnyPublisher()
            }
            .flatMap { unownedSelf.getAppExperienceSummary() }
            .flatMap { experience in
                AppRole.ofCurrentUser(env: unownedSelf.environment).map { (experience, $0) }
            }
            .mapError { unownedSelf.mapSetupError(error: $0, session: session) }
            .sink(
                receiveCompletion: { completion in
                    switch completion {
                    case .finished:
                        break
                    case let .failure(error):
                        unownedSelf.showErrorAlert(error: error, session: session)
                    }
                },
                receiveValue: { experience, role in
                    unownedSelf.showView(for: role, experience: experience, of: session)
                }
            )
            .store(in: &subscriptions)
    }

    func application(_: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        if options[.sourceApplication] as? String == Bundle.teacherBundleID,
           let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
           components.path.contains("student_view"),
           let fakeStudent = LoginSession.mostRecent(in: .shared, forKey: .fakeStudents) {
            shouldSetK5StudentView = components.path.contains("k5")
            userDidLogin(session: fakeStudent)
            return true
        }

        return openURL(url)
    }

    func applicationDidBecomeActive(_: UIApplication) {
        CoreWebView.keepCookieAlive(for: environment)
        updateInterfaceStyle(for: window)
    }

    func applicationDidEnterBackground(_: UIApplication) {
        LocalNotificationsInteractor.isAppInFront = false
        Logger.shared.log()
        CoreWebView.stopCookieKeepAlive()
        BackgroundVideoPlayer.shared.background()
        environment.refreshWidgets()

        OfflineSyncScheduleInteractor().scheduleNextSync()

        if LocalizationManager.needsRestart {
            exit(EXIT_SUCCESS)
        }
    }

    /// The download makes one account after the other the current one, and the open pages would load and send with the wrong login. It is
    /// planned again by itself.
    private func stopNightlyDownload() {
        BackgroundProcessingAssembly.resolveInteractor().stop(taskID: OfflineSyncBackgroundTaskRequest.ID)
    }

    func applicationWillEnterForeground(_: UIApplication) {
        stopNightlyDownload()
        prepareSavedData()
        LocalNotificationsInteractor.isAppInFront = true
        askAgainForAClass()
        BackgroundVideoPlayer.shared.reconnect()
        PushNotificationsInteractor.shared.applicationDidComeToFront {
            UIApplication.shared.registerForPushNotifications()
        }
    }

    func application(_: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        Logger.shared.log()

        if identifier == FileSubmissionAssembly.ShareExtensionSessionID {
            setupFileSubmissionAssemblyForBackgroundUploads(completion: completionHandler)
        } else {
            // The one from before can still wait for the answer to a hand-in, so it must not be replaced.
            let manager = backgroundUploadManagers[identifier] ?? UploadManager(env: environment, identifier: identifier)
            manager.completionHandler = {
                DispatchQueue.main.async {
                    completionHandler()
                }
            }
            manager.createSession()
            // The system lets the session go when it has told all. The hand-in comes after that, and the manager must live until its answer.
            backgroundUploadManagers[identifier] = manager
        }
    }

    // If the application is launched from the background, we pass the completion from the `handleEventsForBackgroundURLSession` function.
    // If the application is launched normally, we don't need to pass system completion, the url session will tear down when it's finished.
    private func setupFileSubmissionAssemblyForBackgroundUploads(completion: (() -> Void)?) {
        let backgroundAssembly = FileSubmissionAssembly.makeShareExtensionAssembly()
        backgroundAssembly.connectToBackgroundURLSession {
            DispatchQueue.main.async { [weak self] in
                completion?()
                self?.backgroundFileSubmissionAssembly = nil
            }
        }
        backgroundFileSubmissionAssembly = backgroundAssembly
    }

    func checkForWidgetsPresence() {
        WidgetCenter.shared.getCurrentConfigurations { result in
            guard result.isSuccess, let widgetInfo = result.value else { return }

            let widgetKinds = widgetInfo.map { $0.kind }

            if widgetKinds.contains("TodoWidget") {
                Analytics.shared.logEvent(TodoWidgetEventNames.active.rawValue)
            }

            if widgetKinds.contains("GradeListWidget") {
                Analytics.shared.logEvent(GradeListWidgetEventNames.active.rawValue)
            }

            if widgetKinds.contains("CourseTotalGradeWidget") {
                Analytics.shared.logEvent(CourseGradeWidgetEventNames.active.rawValue)
            }
        }
    }
}

// MARK: - Setup User Environment

extension StudentAppDelegate {
    private func setupUserEnvironment() -> AnyPublisher<Void, Error> {
        updateInterfaceStyle(for: window)
        CoreWebView.keepCookieAlive(for: environment)
        PushNotificationsInteractor.shared.userDidLogin(api: environment.api)

        return Publishers.typedJust()
    }

    private func getFeatureFlags() -> AnyPublisher<[FeatureFlag], Error> {
        ReactiveStore(
            useCase: GetEnvironmentFeatureFlags(context: Context.currentUser)
        )
        .getEntities(ignoreCache: true)
        .eraseToAnyPublisher()
    }

    private func getAndSetBrandTheme() -> AnyPublisher<Void, Error> {
        ReactiveStore(useCase: GetBrandVariables())
            .getEntities(ignoreCache: true)
            .compactMap { $0.first }
            .map { $0.applyBrandTheme() }
            .eraseToAnyPublisher()
    }

    private func getAppExperienceSummary() -> AnyPublisher<Experience, Error> {
        appExperienceInteractor.getExperienceSummary()
    }

    private func requestNotificationAuthorizationForUITests() {
        // NotificationManager.registerForRemoteNotifications is not called in UITests,
        // so we need to requestAuthorization in order to be able to test notification related logic like
        // AssignmentReminders
        if ProcessInfo.isUITest {
            UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert], completionHandler: { _, _ in })
        }
    }

    private func setK5StudentViewIfNeeded(userProfile: UserProfile?) {
        environment.userDefaults?.isK5StudentView = shouldSetK5StudentView
        let isK5StudentView = environment.userDefaults?.isK5StudentView ?? false
        if isK5StudentView {
            ExperimentalFeature.K5Dashboard.isEnabled = true
            environment.userDefaults?.isElementaryViewEnabled = true
        }
        environment.k5.userDidLogin(profile: userProfile, isK5StudentView: isK5StudentView)
    }

    private func catchViewAsStudentLoginError(error: Error, session: LoginSession) -> AnyPublisher<[UserProfile], Error> {
        let err = error as NSError
        if err.domain == NSError.Constants.domain,
           err.code == HttpError.forbidden, session.isFakeStudent {
            return Just([]).setFailureType(to: Error.self).eraseToAnyPublisher()
        } else {
            return Fail(error: error)
                .eraseToAnyPublisher()
        }
    }

    /// No error here logs a person out. If the server refuses the login, the person is asked to log in again.
    private func mapSetupError(error: Error, session: LoginSession) -> Error {
        guard session.isChildView else { return error }
        let err = error as NSError
        if case .unauthorized? = error as? APIError { return LoginError.childViewRefused }
        if err.domain == NSError.Constants.domain, err.code == HttpError.unauthorized { return LoginError.childViewRefused }
        return error
    }

    private func showErrorAlert(error: Error, session: LoginSession) {
        // The person has left this account since, for example at the question to log in again. The next one must not see its error.
        guard environment.sessionOnScreen == session else { return }
        if case LoginError.childViewRefused = error {
            SchoolTelemetry.loginFailed(.setup, reason: .refused)
            ChildAccessCheck.shared.verify(session, mustLeave: true)
        } else {
            SchoolTelemetry.loginFailed(.setup, error: error)
            UIAlertController.showLoginErrorAlert(
                cancelAction: { [weak self] in
                    LogoutQuestion.ask(
                        for: session,
                        cancel: { self?.showErrorAlert(error: error, session: session) },
                        logout: { self?.userDidLogout(session: session) }
                    )
                },
                retryAction: { [weak self] in
                    // The token can be a newer one since, for example after the renewal that this try has started.
                    self?.setup(session: LoginSession.sessions.first { $0 == session } ?? session)
                }
            )
        }
    }

    private func showIncorrectAppExperienceAlert(session: LoginSession?) {
        let alert = UIAlertController(
            title: String(
                localized: "Oops, something went wrong",
                bundle: .student
            ),
            message: String(
                localized: "It looks like your account isn't set up as a learner role. If you believe this is a mistake, contact your admin or support team.",
                bundle: .student
            ),
            preferredStyle: .alert
        )
        alert.addAction(
            UIAlertAction(
                title: String(localized: "Logout", bundle: .core),
                style: .cancel
            ) { [weak self] _ in
                if let session {
                    self?.userDidLogout(session: session)
                }
            }
        )

        environment.topViewController?.present(alert, animated: true)
    }

    private func showLanguageAlertIfNeeded(locale: String?) -> AnyPublisher<Void, Error> {
        LocalizationManager.localizeForApp(
            UIApplication.shared,
            locale: locale
        )
        .flatMap { [weak self] languageAlert -> AnyPublisher<Void, Error> in
            if let languageAlert, let rootVC = self?.environment.window?.rootViewController {
                if let presented = rootVC.presentedViewController { // QR login alert
                    self?.environment.router.dismiss(presented) {
                        self?.environment.router.show(languageAlert, from: rootVC, options: .modal())
                    }
                } else {
                    self?.environment.router.show(languageAlert, from: rootVC, options: .modal())
                }
                return Empty().setFailureType(to: Error.self).eraseToAnyPublisher()
            } else {
                return Just(()).setFailureType(to: Error.self).eraseToAnyPublisher()
            }
        }
        .eraseToAnyPublisher()
    }

    private func listenForExperienceChanges() {
        AppEnvironment.shared.experience
            .dropFirst()
            .sink { [weak self] in
                self?.setTabBarControllerFor(
                    experience: $0,
                    isStartup: false,
                    session: nil
                )
            }
            .store(in: &subscriptions)
    }

    /// The last step of the start, when the server has said who the person is.
    func showView(for role: AppRole, experience: Experience, of session: LoginSession) {
        // The answer can be late. Another account can be open since, for example after a tap on its notice, or nobody at all.
        guard environment.sessionOnScreen == session, !LoginSession.startsWithStartPage else { return }
        SchoolTelemetry.appStarted(role: role)
        // Before the next line, so that nothing goes out for a person without a view.
        guard role.hasView else { return showNoClassYet() }
        StoppedWorkSender(env: environment).send()
        MessageDraftWatcher.shared.start(env: environment)
        refreshNotificationTab()
        Analytics.shared.logSession(session)
        switch role {
        case .student:
            setTabBarControllerFor(experience: experience, isStartup: true, session: session)
        case .teacher, .parent:
            setRootViewController(for: role)
        }
    }

    /// The school can have added the teacher to a class while the app was in the background. Without an answer the page stays.
    func askAgainForAClass() {
        guard hasNoView, let session = environment.sessionOnScreen else { return }
        AppRole.ofCurrentUser(env: environment)
            .sink(
                receiveCompletion: { _ in },
                receiveValue: { [weak self] role in
                    // The answer can be late, and another person can have the page and its question open since.
                    guard let self, hasNoView, role.hasView, environment.sessionOnScreen == session else { return }
                    // The question before a logout can be open here. It must not stay over the new page.
                    window?.rootViewController?.dismiss(animated: false)
                    showView(for: role, experience: .academic, of: session)
                }
            )
            .store(in: &subscriptions)
    }

    /// No link and no notice opens here, because its page would be one of a pupil.
    private func showNoClassYet() {
        openAfterLogin = nil
        window?.rootViewController?.dismiss(animated: false)
        window?.rootViewController = WrongAppViewController.create(delegate: self, reason: .noClassYet)
        environment.startupDidEndWithoutView()
    }

    var hasNoView: Bool { window?.rootViewController is WrongAppViewController }

    private func setRootViewController(for role: AppRole) {
        guard let window, let controller = roleView.makeRootViewController(for: role) else { return }
        controller.view.layoutIfNeeded()
        UIView.transition(with: window, duration: 0.5, options: .transitionFlipFromRight, animations: {
            window.rootViewController = controller
        }, completion: { [weak self] _ in
            self?.startupDidFinish()
        })
    }

    private func setTabBarControllerFor(experience: Experience, isStartup: Bool, session: LoginSession?) {
        // The upstream app has a second set of screens for its maker's own career product. This app is built without it.
        roleView.apply(.student)
        guard let window else { return }
        let userInterfaceStyle = AppEnvironment.shared.userDefaults?.academicInterfaceStyle ?? AppEnvironment.shared.userDefaults?.interfaceStyle
        window.updateInterfaceStyleWithoutTransition(userInterfaceStyle)
        let appearance = UINavigationBar.appearance(whenContainedInInstancesOf: [CoreNavigationController.self])
        appearance.barTintColor = nil
        appearance.tintColor = nil
        appearance.titleTextAttributes = nil

        let controller = StudentTabBarController(isLearnerDashboardEnabledOnInstance: isLearnerDashboardEnabledOnInstance)
        controller.view.layoutIfNeeded()
        UIView.transition(with: window, duration: 0.5, options: .transitionFlipFromRight, animations: {
            window.rootViewController = controller
        }, completion: { [weak self] _ in
            if isStartup {
                self?.startupDidFinish()
            }
        })
    }

    private func startupDidFinish() {
        environment.startupDidComplete()
        UIApplication.shared.registerForPushNotifications()
        PushPermission.shared.ask(at: .start(environment.app ?? .student))
        #if TEST_MENU
        FaultReport.sendWaiting(env: environment)
        #endif
        // The other account can fail to log in. Then the page must not open for the person who logs in instead.
        if let waiting = openAfterLogin, waiting.session == environment.currentSession {
            waiting.open()
        }
        openAfterLogin = nil
    }
}

// MARK: - Push notifications

extension StudentAppDelegate: UNUserNotificationCenterDelegate {
    func application(
        _: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        PushNotificationsInteractor.shared.applicationDidRegisterForPushNotifications(deviceToken: deviceToken)
    }

    func application(_: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // The person can do nothing about this, so it is not shown.
        RemoteLogger.shared.logError(name: "Push registration failed", reason: error.localizedDescription)
    }

    func userNotificationCenter(
        _: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        guard environment.app != .horizon else {
            return
        }
        // The system asks this only while the app is open in front.
        LocalNotificationsInteractor.showInOpenApp(
            notification.request,
            over: environment.topViewController,
            owner: owner(of: notification.request),
            app: environment.app,
            completion: completionHandler
        )
    }

    func userNotificationCenter(
        _: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        SchoolTelemetry.pushOpened(response.notification.request.routeURL)
        if let url = response.notification.request.routeURL {
            let userInfo: [String: Any] = [
                "forceRefresh": true,
                "pushNotification": response.notification.request.content.userInfo["aps"] ?? [:]
            ]
            let open: () -> Void = { [weak self] in
                self?.openNotice(url, userInfo: userInfo)
            }
            switch owner(of: response.notification.request) {
            case .shownPerson: open()
            case .otherAccount(let session): changeAccount(to: session, then: open)
            case .notOnThisPhone: break
            }
        } else {
            openParentReminder(response.notification.request.content.userInfo)
        }
        completionHandler()
    }

    private func openParentReminder(_ userInfo: [AnyHashable: Any]) {
        environment.performAfterStartup { [weak self] in
            guard let environment = self?.environment, environment.app == .parent, let page = environment.topViewController else { return }
            ParentExperience.openReminder(userInfo, env: environment, from: page)
        }
    }

    private func openNotice(_ url: URL, userInfo: [String: Any]) {
        guard !LoginSession.startsWithStartPage, !hasNoView else { return }
        guard SchoolLogin.current?.hasPush == true else {
            openURL(url, userInfo: userInfo)
            return
        }
        environment.performAfterStartup { [weak self] in
            guard let self else { return }
            let address = PushNoticeAddress(env: environment)
            pushNoticeAddress = address
            address.resolve(url, choose: { [weak self] children in
                self?.askForChild(children, userInfo: userInfo)
            }, completion: { [weak self] page in
                guard let page else { return }
                self?.openURL(page, userInfo: userInfo)
            })
        }
    }

    /// The push names no child, and more than one of the parent's children has this work.
    private func askForChild(_ children: [PushNoticeAddress.Child], userInfo: [String: Any]) {
        let alert = UIAlertController(
            title: String(localized: "Which child do you want to see?", bundle: .core),
            message: nil,
            preferredStyle: .alert
        )
        for child in children {
            alert.addAction(UIAlertAction(title: child.name, style: .default) { [weak self] _ in
                self?.openURL(child.page, userInfo: userInfo)
            })
        }
        alert.addAction(UIAlertAction(title: String(localized: "Cancel", bundle: .core), style: .cancel))
        environment.topViewController?.present(alert, animated: true)
    }

    /// A tap on a push has started the app. It then starts with the account of that push, see StudentSceneDelegate.
    func chooseAccount(for response: UNNotificationResponse) {
        if case .otherAccount(let session) = owner(of: response.notification.request) {
            ParentExperience.removeReminders(of: LoginSession.openedAtStart, whenChangingTo: session)
            session.removeSavedChildViews()
            LoginSession.add(session.bumpLastUsedAt())
            LoginSession.startsWithStartPage = false
        }
    }

    private func owner(of request: UNNotificationRequest) -> PushNoticeOwner {
        let isLoginPage = window?.rootViewController is LoginNavigationController || LoginSession.startsWithStartPage
        return PushNoticeOwner(
            userInfo: request.content.userInfo,
            shown: isLoginPage ? nil : environment.sessionOnScreen ?? .mostRecent
        )
    }

    private func changeAccount(to session: LoginSession, then open: @escaping () -> Void) {
        let change = { [weak self] in
            guard let self, let window else { return }
            openAfterLogin = (session, open)
            UnsentPages.willCloseForAnotherUser(env: environment)
            ParentExperience.removeReminders(of: environment.sessionOnScreen, whenChangingTo: session)
            if let shown = environment.sessionOnScreen, shown.isChildView, shown.original() == session {
                // A notice of the parent opens as the parent, and the child's view is closed for good.
                return stopActing(as: shown)
            }
            analyticsHandler.endTracking()
            prepareForNextPerson()
            window.rootViewController?.dismiss(animated: false)
            window.rootViewController = LoadingViewController.create()
            userDidLogin(session: session.bumpLastUsedAt())
        }
        if window?.rootViewController is LoginNavigationController { return change() }

        environment.performAfterStartup { [weak self] in
            let shown = self?.environment.sessionOnScreen
            UnsentPages.addDiscussions(to: UnsentPages.loss()) { [weak self] loss in
                // The person can have changed the account since.
                guard let self, environment.sessionOnScreen == shown else { return }
                askToChangeAccount(to: session, losing: loss, change: change)
            }
        }
    }

    private func askToChangeAccount(to session: LoginSession, losing loss: UnsentPages.Loss, change: @escaping () -> Void) {
        guard window?.rootViewController?.presentedViewController != nil || loss != .nothing else { return change() }
        let question = Self.questionToChangeAccount(to: session, losing: loss, change: change)
        environment.topViewController?.present(question, animated: true)
    }

    static func questionToChangeAccount(to session: LoginSession, losing loss: UnsentPages.Loss, change: @escaping () -> Void) -> UIAlertController {
        let message = switch loss {
        case .nothing: String(localized: "Do you want to change to \(session.userName)?", bundle: .core)
        case .discussion: String(localized: "Do you want to change to \(session.userName)? Your answer in the discussion is not sent and can be lost if you change.", bundle: .core)
        case .recording: String(localized: "Do you want to change to \(session.userName)? The recording is not saved.", bundle: .core)
        case .unknown: String(localized: "Do you want to change to \(session.userName)? Anything that you have not sent or saved is lost.", bundle: .core)
        }
        let alert = UIAlertController(
            title: String(localized: "This notice belongs to another account", bundle: .core),
            message: message,
            preferredStyle: .alert
        )
        alert.addAction(AlertAction(String(localized: "Cancel", bundle: .core), style: .cancel))
        let title = loss == .discussion ? String(localized: "Change Anyway", bundle: .core) : String(localized: "Change account", bundle: .core)
        alert.addAction(AlertAction(title, style: .default) { _ in change() })
        return alert
    }
}

// MARK: - Error Handling

extension StudentAppDelegate {
    func setupDefaultErrorHandling() {
        environment.errorHandler = { error, controller in
            if OfflineModeAssembly.make().isOfflineModeEnabled() {
                return
            }

            performUIUpdate {
                (error as NSError).showAlert(from: controller)
            }
        }
    }
}

// MARK: - Crashes in tests

extension StudentAppDelegate {
    func setupDebugCrashLogging() {
        NSSetUncaughtExceptionHandler { exception in
            print("CRASH: \(exception)")
            print("Stack Trace:")
            for symbol in exception.callStackSymbols {
                print("  \(symbol)")
            }
        }
    }
}

// MARK: - Launching URLS

extension StudentAppDelegate {
    @objc @discardableResult func openURL(_ url: URL, userInfo: [String: Any]? = nil) -> Bool {
        // The start page does not know whose link it is. If the link waited, it would open for the next person who logs in.
        guard !LoginSession.startsWithStartPage, !hasNoView else { return false }
        if LoginSession.mostRecent == nil, url.host != nil {
            let loginNav = LoginNavigationController.create(loginDelegate: self, app: .student)
            window?.rootViewController = loginNav
            RemoteLogger.shared.logBreadcrumb(route: "/login", viewController: window?.rootViewController)
        }
        environment.performAfterStartup {
            if UITabBarController.isTab(path: url.path), self.window?.rootViewController?.hasTab(for: url.path) != true {
                // This person has no such tab. Only the messages can be a page instead, for a parent. For all others the router would open the
                // browser, and nothing opens instead. The groups never stop here, because everybody has the overview: the router decides.
                guard url.path == "/conversations" else { return }
            }
            if let from = self.environment.topViewController {
                var components = URLComponents(url: url, resolvingAgainstBaseURL: true)
                // An address without a path is the first page.
                if components?.path.isEmpty == true { components?.path = "/" }
                if let url = components,
                   let viewProxy = StudentAppViewProxy(window: self.window, env: self.environment) {
                    if self.todoWidgetRouter.handling(url, using: viewProxy) { return }
                    if self.courseGradeWidgetRouter.handling(url, using: viewProxy) { return }
                    if self.gradeListWidgetRouter.handling(url, using: viewProxy) { return }
                }

                components?.originIsNotification = true
                AppEnvironment.shared.router.route(
                    to: components?.url ?? url,
                    userInfo: userInfo,
                    from: from,
                    options: .modal(embedInNav: true, addDoneButton: true)
                )
            }
        }
        return true
    }
}

// MARK: - Login Delegate

extension StudentAppDelegate: LoginDelegate {
    func changeUser() {
        // The question to log in again can stand over an open page. It closes while its own account is still there.
        if window?.isShowingLoginStartViewController == false {
            UnsentPages.willCloseForAnotherUser(env: environment)
            window?.rootViewController?.dismiss(animated: false)
        }
        LoginSession.startsWithStartPage = true
        ParentExperience.removeReminders(of: environment.sessionOnScreen)
        // Nobody stays open behind the start page. The login is still saved, but a child's view is not a login.
        if let session = environment.sessionOnScreen, session.isChildView {
            userDidStopActing(as: session)
        } else if environment.currentSession != nil {
            CoreWebView.stopCookieKeepAlive()
            environment.widgetUserDidLogout()
            WebStore.close()
            URLCache.shared.removeAllCachedResponses()
        }
        prepareForNextPerson()
        guard let window, window.isShowingLoginStartViewController == false else { return }
        analyticsHandler.endTracking()
        LoginViewModel().showLoginView(on: window, loginDelegate: self, app: .student)
    }

    private func prepareForNextPerson() {
        shouldSetK5StudentView = false
        roleView.reset()
        // Pages in the app's own browser keep their logins apart from the rest of the app.
        SFSafariViewController.DataStore.default.clearWebsiteData {}
        SharedFile.removeAll(openedBy: LoginSession.sessions)
    }

    func stopActing() {
        if let session = environment.sessionOnScreen {
            stopActing(as: session)
        }
    }

    func logout() {
        if let session = environment.sessionOnScreen {
            userDidLogout(session: session)
        }
    }

    func openExternalURL(_ url: URL) {
        if environment.app == .parent, let page = environment.topViewController,
           ParentExperience.openLimitedWebPage(url, env: environment, from: page) { return }
        openExternalURLinSafari(url)
    }

    func openExternalURLinSafari(_ url: URL) {
        UIApplication.shared.open(url)
    }

    func userDidLogin(session: LoginSession) {
        LoginSession.startsWithStartPage = false
        LoginSession.add(session)
        setup(session: session)
    }

    func userDidStartActing(as session: LoginSession) {
        analyticsHandler.endTracking()
        showLoadingPage()
        prepareForNextPerson()
        userDidLogin(session: session)
    }

    func childViewDidEnd(_ session: LoginSession, isRefused: Bool) {
        if isRefused, let parent = session.original() {
            openAfterLogin = (parent, { [weak self] in self?.tellThatChildViewEnded(firstName: session.firstName) })
        }
        stopActing(as: session)
    }

    private func tellThatChildViewEnded(firstName: String) {
        let alert = UIAlertController(
            title: String(localized: "You are back in your account", bundle: .core),
            message: String.localizedStringWithFormat(String(localized: "You can no longer open the app as %@.", bundle: .core), firstName.withoutFullStop),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: String(localized: "OK", bundle: .core), style: .default))
        environment.topViewController?.present(alert, animated: true)
    }

    private func showLoadingPage() {
        window?.rootViewController?.dismiss(animated: false)
        window?.rootViewController = LoadingViewController.create()
    }

    func userDidStopActing(as session: LoginSession) {
        analyticsHandler.endTracking()
        LoginSession.remove(session)
        UNUserNotificationCenter.current().setBadgeCount(0)
        deleteAssignmentRemindersAsync(userId: session.userID)
        guard environment.sessionOnScreen == session else {
            // An account that is removed on the start page.
            return environment.userDidLogout(session: session)
        }
        if session.isChildView {
            // The parent comes next, and the push registration on this phone is the parent's own.
            showLoadingPage()
            prepareForNextPerson()
            // It is not among the saved ones any more.
            SharedFile.removeAll(openedBy: [session])
        }
        environment.userDidLogout(session: session)
        CoreWebView.stopCookieKeepAlive()
    }

    func userDidLogout(session knownLogin: LoginSession) {
        // Only the newest login can end itself on the server, together with the notices for this phone.
        let session = LoginSession.sessions.first { $0 == knownLogin } ?? knownLogin
        // The child's view uses the parent's key. A logout would delete it on the server, and the parent with it.
        if session.isChildView, session.original() != nil {
            return stopActing(as: session)
        }
        analyticsHandler.endTracking()
        shouldSetK5StudentView = false
        ParentExperience.removeReminders(of: session)
        // The nightly download can have another account open. The pages on the screen still belong to this one.
        let wasOnScreen = environment.sessionOnScreen == session
        // A child's view that is still saved here has the same key, and it ends with it.
        session.removeSavedChildViews()
        let pushToken = session.masquerader == nil ? PushNotificationsInteractor.shared.forget(session) : nil
        LogoutInteractor(session: session).logout(pushToken: pushToken)
        userDidStopActing(as: session)
        if wasOnScreen { changeUser() }
        // It is not among the saved ones any more.
        SharedFile.removeAll(openedBy: [session])
    }

    func actAsFakeStudent(withID _: String) {}

    private func deleteAssignmentRemindersAsync(userId: String) {
        var reminderDeleteSubscription: AnyCancellable?
        reminderDeleteSubscription = AssignmentRemindersInteractorLive(notificationCenter: UNUserNotificationCenter.current())
            .deleteAllReminders(userId: userId)
            .sink { _ in
                reminderDeleteSubscription?.cancel()
                reminderDeleteSubscription = nil
            } receiveValue: { _ in }
    }
}

// MARK: - Handle siri notifications

extension StudentAppDelegate {
    func application(_: UIApplication, continue userActivity: NSUserActivity, restorationHandler _: @escaping ([UIUserActivityRestoring]?) -> Void) -> Bool {
        if let path = userActivity.userInfo?["url"] as? String, let url = URL(string: path) {
            return openURL(url)
        }
        return false
    }
}

// MARK: - Tabs

extension StudentAppDelegate {
    func refreshNotificationTab() {
        if let tabs = window?.rootViewController as? UITabBarController,
           tabs.viewControllers?.count ?? 0 > 3,
           let nav = tabs.viewControllers?[3] as? UINavigationController,
           let activities = nav.viewControllers.first as? ActivityStreamViewController {
            activities.refreshData(force: true)
        }
    }
}
