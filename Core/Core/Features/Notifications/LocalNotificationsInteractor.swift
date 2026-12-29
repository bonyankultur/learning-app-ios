//
// This file is part of Canvas.
// Copyright (C) 2022-present  Instructure, Inc.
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
import UserNotifications

public class LocalNotificationsInteractor {
    public let notificationCenter: UserNotificationCenterProtocol

    public init(
        notificationCenter: UserNotificationCenterProtocol = UNUserNotificationCenter.current()
    ) {
        self.notificationCenter = notificationCenter
    }

    // MARK: - Hand-in

    private static let handedInPrefix = "completed-submission-"
    private static let notHandedInPrefix = "failed-submission-"
    /// Not the prefix of a complete one: the open app shows this notice, because the person must do something.
    private static let incompletePrefix = "incomplete-submission-"

    /// The app sets this, because an extension cannot ask the system for it. An open app must not say "Open the app".
    public static var isAppInFront = false

    /// Decides how a notice shows while the app is open in front. It is silent only if the open page shows the same news.
    /// - parameters:
    ///   - page: The page on top.
    ///   - owner: Whose notice it is. In a child's view, a notice of the parent belongs to another page.
    public static func showInOpenApp(
        _ request: UNNotificationRequest,
        over page: UIViewController?,
        owner: PushNoticeOwner,
        app: AppEnvironment.App?,
        completion: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if request.identifier.hasPrefix(handedInPrefix) { return completion([]) }

        let answer = { (isOnPage: Bool) in
            // Without `.list` it is gone after some seconds, and the person never finds it again.
            completion(isOnPage ? [.list] : [.banner, .list, .sound])
        }
        guard let url = request.routeURL else { return answer(false) }

        if request.identifier.hasPrefix(notHandedInPrefix) {
            // The same task can be open for another person.
            return answer(owner == .shownPerson && page?.isShowingFault(ofHandInTo: url.lastPathComponent) == true)
        }
        guard owner == .shownPerson, let notice = PushNotice(rawValue: request.content.categoryIdentifier) else { return answer(false) }
        let refresh = page?.noticeRefresh(where: { notice.isShown(at: $0, url: url, app: app) })
        if notice == .message {
            MessageNews.shared.didGetNotice.send()
            // Also on a page that has nothing to do with it. The tab stands under each of them. An open talk asks after its own load.
            if refresh?.isNewsInView != true { UnreadMessageCount.shared.ask() }
        }
        guard let refresh else { return answer(false) }

        refresh.showNews(completion: answer)
    }

    private var tryAgain: String {
        Self.isAppInFront
            ? String(localized: "Try again.", bundle: .core)
            : String(localized: "Open the app and try again.", bundle: .core)
    }

    // The texts come from this framework and not through `localizedUserNotificationString`. That one looks only in the app's
    // own bundle, and in the bundle of the extension that hands in, so our words were never found and the text stayed English.

    /// One notice for each account, also if more than one task waits.
    ///
    /// It has the name of the person and not of the task. A whole family can use the phone, and the notice stays on the locked screen
    /// when another person takes it.
    func sendFailedNotification(courseID: String, assignmentID: String, of account: LoginSession?) {
        let name = account?.userName.nilIfEmpty
        notify(
            identifier: Self.notHandedInPrefix + (account?.uniqueID ?? ""),
            title: String(localized: "Not handed in", bundle: .core),
            body: name.map {
                String.localizedStringWithFormat(String(localized: "%@ has an assignment that is not handed in.", bundle: .core), $0)
            } ?? tryAgain,
            route: "/courses/\(courseID)/assignments/\(assignmentID)",
            account: account
        )
    }

    /// The work has arrived, or the person does not want to hand it in any more.
    func removeFailedNotification(of account: LoginSession) {
        let identifiers = [Self.notHandedInPrefix + account.uniqueID]
        notificationCenter.removePendingNotificationRequests(withIdentifiers: identifiers)
        notificationCenter.removeDeliveredNotifications(withIdentifiers: identifiers)
    }

    /// With several accounts on the phone, the notice says whose work it is. Two children can have the same task, and each one gets a notice.
    /// - parameters:
    ///   - missingFiles: The notice says how many files arrived, and no name of a file. It can stay on the locked screen.
    ///   - areFilesHere: False if the app has not kept the files.
    func sendCompletedNotification(
        courseID: String,
        assignmentID: String,
        assignmentName: String?,
        missingFiles: MissingFiles? = nil,
        areFilesHere: Bool = true,
        of account: LoginSession?
    ) {
        var body = assignmentName?.nilIfEmpty ?? String(localized: "Your assignment is handed in.", bundle: .core)
        if let missingFiles {
            let count = areFilesHere ? missingFiles.countText : missingFiles.shortCountText
            body = assignmentName?.nilIfEmpty.map {
                String.localizedStringWithFormat(String(localized: "%1$@: %2$@", bundle: .core), $0, count)
            } ?? count
        }
        if let name = account?.userName.nilIfEmpty, LoginSession.savedAccounts().count > 1 {
            body = String.localizedStringWithFormat(String(localized: "%1$@: %2$@", bundle: .core), name, body)
        }
        let key = "\(account?.uniqueID ?? "")-\(courseID)-\(assignmentID)"
        if missingFiles == nil {
            notificationCenter.removePendingNotificationRequests(withIdentifiers: [Self.incompletePrefix + key])
            notificationCenter.removeDeliveredNotifications(withIdentifiers: [Self.incompletePrefix + key])
        }
        notify(
            identifier: (missingFiles == nil ? Self.handedInPrefix : Self.incompletePrefix) + key,
            title: missingFiles?.noticeTitle ?? String(localized: "Handed in", bundle: .core),
            body: body,
            route: "/courses/\(courseID)/assignments/\(assignmentID)",
            account: account
        )
    }

    /// For a file that belongs to no assignment, for example in a message.
    func sendFailedNotification() {
        notify(
            identifier: "upload-manager",
            title: String(localized: "The file was not sent", bundle: .core),
            body: tryAgain,
            route: nil
        )
    }

    // MARK: - Offline

    func sendOfflineSyncCompletedSuccessfullyNotification(syncedItemsCount: Int) -> Future<Void, Error> {
        let title = String(localized: "Offline Content Sync Success", bundle: .core)
        let bodyFormat = String(localized: "offline_sync_finished", bundle: .core)
        let body = String.localizedStringWithFormat(bodyFormat, syncedItemsCount, syncedItemsCount)

        return notify(identifier: "OfflineSyncCompletedSuccessfully", title: title, body: body, route: nil)
    }

    /**
     - returns: True is the notification was scheduled successfully.
     */
    @discardableResult
    func sendOfflineSyncFailedNotificationAndWait() -> Bool {
        let title = String(localized: "Offline Content Sync Failed", bundle: .core)
        let body = String(localized: "One or more items failed to sync. Please check your internet connection and retry syncing.", bundle: .core)
        let semaphore = DispatchSemaphore(value: 0)
        var isScheduled = false
        notify(identifier: "OfflineSyncFailed", title: title, body: body, route: nil) { error in
            semaphore.signal()
            isScheduled = (error == nil)
        }
        semaphore.wait()
        return isScheduled
    }

    func sendOfflineSyncEmbeddedContentWarningNotification() -> Future<Void, Error> {
        let title = String(localized: "Offline Content Sync Incomplete", bundle: .core)
        let body = String(localized: "Some embedded media failed to download. Core content is still available offline.", bundle: .core)
        return notify(identifier: "OfflineSyncEmbeddedContentWarning", title: title, body: body, route: nil)
    }

    func sendOfflineSyncFailedNotification() -> Future<Void, Error> {
        Future<Void, Error> { [self] promise in
            let isScheduled = sendOfflineSyncFailedNotificationAndWait()
            promise(isScheduled ? .success(()) : .failure(NSError.internalError()))
        }
    }

    // MARK: - Private Helpers

    public func notify(
        identifier: String,
        title: String,
        body: String,
        route: String?,
        account: LoginSession? = nil,
        completion: ((Error?) -> Void)? = nil
    ) {
        let request = UNNotificationRequest(
            identifier: identifier,
            title: title,
            body: body,
            route: route,
            account: account
        )
        notificationCenter.add(request) { error in
            if let error = error {
                RemoteLogger.shared.logError(name: "Failed to schedule local notification",
                                          reason: error.localizedDescription)
            }
            completion?(error)
        }
    }

    private func notify(
        identifier: String,
        title: String,
        body: String,
        route: String?
    ) -> Future<Void, Error> {
        Future<Void, Error> { [self] promise in
            notify(identifier: identifier, title: title, body: body, route: route) { error in
                if let error {
                    promise(.failure(error))
                } else {
                    promise(.success(()))
                }
            }
        }
    }
}

/// A page that shows by itself that a hand-in has failed.
public protocol HandInFaultPage {
    func showsFault(ofHandInTo assignmentID: String) -> Bool
}

extension UIViewController {

    /// Looks also in the pages inside this one, but only in those that are on the screen.
    func isShowingFault(ofHandInTo assignmentID: String) -> Bool {
        guard viewIfLoaded?.window != nil else { return false }
        if let page = self as? HandInFaultPage, page.showsFault(ofHandInTo: assignmentID) { return true }
        return children.contains { $0.isShowingFault(ofHandInTo: assignmentID) }
    }
}

public extension UNNotificationRequest {

    /// - parameters:
    ///   - account: Whose notice it is, so that a tap opens this account. Nil for the person on the screen.
    convenience init(
        identifier: String,
        title: String,
        body: String,
        route: String?,
        account: LoginSession? = nil
    ) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if let route {
            content.userInfo[UNNotificationContent.RouteURLKey] = route
        }
        if let account {
            content.userInfo[PushNoticeOwner.accountKey] = account.uniqueID
        }

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)

        self.init(
            identifier: identifier,
            content: content,
            trigger: trigger
        )
    }
}
