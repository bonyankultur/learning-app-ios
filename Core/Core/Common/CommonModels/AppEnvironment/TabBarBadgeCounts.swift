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

import UserNotifications
import Combine
import UIKit

public class TabBarBadgeCounts: NSObject {
    public static var notificationCenter: UserNotificationCenterProtocol = UNUserNotificationCenter.current() {
        didSet { updateApplicationIconBadgeNumber() }
    }
    public static weak var messageItem: UITabBarItem? {
        didSet { updateUnreadMessageCount() }
    }
    public static weak var todoItem: UITabBarItem? {
        didSet { updateTodoListCount() }
    }

    /// For a page that shows the number in another place than on a tab.
    public static let unreadMessages = CurrentValueSubject<UInt, Never>(0)
    @objc public static var unreadMessageCount: UInt = 0 {
        didSet {
            unreadMessages.send(unreadMessageCount)
            updateUnreadMessageCount()
            updateApplicationIconBadgeNumber()
        }
    }
    @objc public static var todoListCount: UInt = 0 {
        didSet {
            updateTodoListCount()
            updateApplicationIconBadgeNumber()
        }
    }

    @objc public static var unreadActivityStreamCount: UInt = 0 {
        didSet {
            updateApplicationIconBadgeNumber()
        }
    }

    /// The next person on this phone must not see the numbers of the one before, also not on the icon of the app.
    static func personDidChange() {
        unreadMessageCount = 0
        todoListCount = 0
        unreadActivityStreamCount = 0
        UnreadMessageCount.shared.personDidChange()
    }

    private static func updateApplicationIconBadgeNumber() {
        let count = Int(unreadMessageCount + todoListCount + unreadActivityStreamCount)
        notificationCenter.setBadgeCount(count) { error in
            guard let error else { return }
            RemoteLogger.shared.logError(name: "Failed to update app badge count", reason: error.localizedDescription)
            Logger.shared.error(error)
        }
    }

    private static func updateUnreadMessageCount() {
        messageItem?.badgeValue = unreadMessageCount <= 0 ? nil :
            NumberFormatter.localizedString(from: NSNumber(value: unreadMessageCount), number: .none)

        messageItem?.accessibilityValue = unreadMessageCount <= 0 ? nil : .format(numberOfItems: Int(unreadMessageCount))
    }

    private static func updateTodoListCount() {
        todoItem?.badgeValue = todoListCount <= 0 ? nil :
            NumberFormatter.localizedString(from: NSNumber(value: todoListCount), number: .none)

        todoItem?.accessibilityValue = todoListCount <= 0 ? nil : .format(numberOfItems: Int(todoListCount))
    }
}
