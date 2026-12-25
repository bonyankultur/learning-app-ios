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
import UserNotifications

/// Asks once if the person wants notices, at a moment when the answer means something to them.
///
/// A short text of our own comes first, with one button, and then the question of iOS. iOS remembers the answer and never
/// asks again, and only its own question gives the app a row in the phone's settings, where the person can change their mind.
public final class PushPermission {

    public enum Moment: Equatable {
        /// A student has just handed in, and now waits for the teacher.
        case handIn
        /// A teacher or a parent opens the app on a later day than the first one. In the school's test, everybody at the first start.
        case start(AppEnvironment.App)
    }

    public static let shared = PushPermission(notificationCenter: UNUserNotificationCenter.current())

    static let firstDayKey = "PushPermission.firstDay"

    private let notificationCenter: UserNotificationCenterProtocol
    private let defaults: UserDefaults
    private let retryInterval: TimeInterval
    private var nextTry: DispatchWorkItem?
    /// iOS asks now or has asked. Until the person answers it, iOS still says that nobody was asked.
    private var isAnswered = false
    private var handInObserver: NSObjectProtocol?
    private var register: () -> Void = {}

    init(notificationCenter: UserNotificationCenterProtocol, defaults: UserDefaults = .standard, retryInterval: TimeInterval = 2) {
        self.notificationCenter = notificationCenter
        self.defaults = defaults
        self.retryInterval = retryInterval
    }

    /// Call it at the start of the app. An app that is not signed for push stays as it is.
    /// - parameters:
    ///   - register: Gets the phone its address for push. An extension cannot do this, so the app brings it.
    public func start(register: @escaping () -> Void) {
        guard SchoolLogin.current?.hasPush == true else { return }
        self.register = register
        notificationCenter.setNotificationCategories(PushNotice.categories)
        handInObserver = NotificationCenter.default.addObserver(forName: .celebrateSubmission, object: nil, queue: .main) { [weak self] _ in
            // First the app says that the assignment is handed in.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self?.ask(at: .handIn) }
        }
    }

    public func ask(at moment: Moment) {
        let isTest = SchoolLogin.current?.isPushTest == true
        let moment = isTest && moment == .start(.student) ? .handIn : moment
        guard let session = AppEnvironment.shared.currentSession else { return }
        check(moment, for: session)
    }

    /// Runs again before each try, because the person can answer iOS in the meantime, for example for a reminder.
    private func check(_ moment: Moment, for session: LoginSession) {
        shouldAsk(at: moment) { [weak self] shouldAsk in
            guard shouldAsk else { return }
            DispatchQueue.main.async { self?.show(moment, to: session) }
        }
    }

    func shouldAsk(at moment: Moment, completion: @escaping (Bool) -> Void) {
        guard !ProcessInfo.isUITest, SchoolLogin.current?.hasPush == true, moment.text != nil, isLaterDay(moment) else {
            return completion(false)
        }
        // The question has the words for a student, but in a child's view the parent holds the phone.
        guard AppEnvironment.shared.currentSession?.isChildView != true else { return completion(false) }
        // A person who has answered before, also about a reminder, is not asked again.
        notificationCenter.getAuthorizationStatus { completion($0 == .notDetermined) }
    }

    private func isLaterDay(_ moment: Moment) -> Bool {
        guard case .start = moment, SchoolLogin.current?.isPushTest != true else { return true }
        guard let firstDay = defaults.object(forKey: Self.firstDayKey) as? Date else {
            defaults.set(Clock.now, forKey: Self.firstDayKey)
            return false
        }
        return !Cal.currentCalendar.isDate(firstDay, inSameDayAs: Clock.now) && firstDay < Clock.now
    }

    /// The question comes only on a page with nothing over it. It waits until each sheet, menu and message is closed.
    func show(_ moment: Moment, to session: LoginSession) {
        // A question that already waits is replaced, so that the person is not asked twice.
        nextTry?.cancel()
        guard !isAnswered, let text = moment.text, isStillThere(session) else { return }

        // It looks again also when the question is on the screen. iOS can refuse a message without a word, for example while the
        // pages change after a login, and another page can close it. Only the button ends this.
        let nextTry = DispatchWorkItem { [weak self] in self?.check(moment, for: session) }
        self.nextTry = nextTry
        DispatchQueue.main.asyncAfter(deadline: .now() + retryInterval, execute: nextTry)

        guard let page = freePage else { return }
        let alert = UIAlertController(title: text.title, message: text.message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "Continue", bundle: .core), style: .default) { [weak self] _ in
            self?.askSystem()
        })
        page.present(alert, animated: true)
    }

    private var freePage: UIViewController? {
        guard let page = AppEnvironment.shared.window?.rootViewController, !(page is LoadingViewController) else { return nil }
        // A page inside can also be the one that has opened the sheet. While a sheet still closes, it can take the question with it.
        return page.pagesOnScreen.allSatisfy { $0.presentedViewController == nil && $0.transitionCoordinator == nil } ? page : nil
    }

    /// The person can log out or change user while the question waits. The words are for that person only.
    private func isStillThere(_ session: LoginSession) -> Bool {
        let environment = AppEnvironment.shared
        return environment.currentSession == session && !(environment.window?.rootViewController is LoginNavigationController)
    }

    func askSystem() {
        isAnswered = true
        nextTry?.cancel()
        notificationCenter.requestAuthorization(options: [.badge, .sound, .alert]) { [register] granted, _ in
            guard granted else { return }
            DispatchQueue.main.async { register() }
        }
    }
}

extension PushPermission.Moment {

    var text: (title: String, message: String)? {
        switch self {
        case .handIn:
            (
                String(localized: "Would you like to know when your teacher answers?", bundle: .core),
                String(localized: "You get a notice when your teacher has answered. You choose in the phone's settings if the text shows on a locked screen.", bundle: .core)
            )
        case .start(.parent):
            (
                String(localized: "Would you like to follow your child's school work?", bundle: .core),
                String(localized: "You get a notice about new assignments, answers and messages. You choose in the phone's settings if the text shows on a locked screen.", bundle: .core)
            )
        case .start(.teacher):
            (
                String(localized: "Would you like to know when a student hands in?", bundle: .core),
                String(localized: "You get a notice about hand-ins and messages. You choose in the phone's settings if the text shows on a locked screen.", bundle: .core)
            )
        case .start:
            nil
        }
    }
}
