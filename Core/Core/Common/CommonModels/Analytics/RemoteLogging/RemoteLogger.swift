//
// This file is part of Canvas.
// Copyright (C) 2024-present  Instructure, Inc.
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

public protocol RemoteLogHandler: AnyObject {
    func handleError(_ name: String, reason: String)
    func handleBreadcrumb(_ name: String)
}

/// This entity encapsulates methods that log debug data for developers to make crash / error debugging easier.
/// `SchoolTelemetry` is the `handler`, in builds that the school connects to its own crash service.
public struct RemoteLogger {
    public static var shared: RemoteLogger = RemoteLogger()

    public weak var handler: RemoteLogHandler?

    #if DEBUG
    /// If this property is true, then in addition to reporting to the analytics handler, events are also printed to the console.
    public var logToConsole = false
    #endif

    public init() {}

    /// Use this method to collect routing events which will be uploaded when a crash happens
    /// so we'll be better able to locate and reproduce the crash based on the routes log.
    public func logBreadcrumb(
        route: String,
        viewController: UIViewController? = nil
    ) {
        let message = "Routing to: \(route) (\(viewController.loggableName))"

        #if DEBUG
            if logToConsole {
                print(message)
            }
        #endif

        #if TEST_MENU
        // Not each first page of a tab reports itself, so the change of the tab does it.
        if route.hasPrefix("/tabs/"), let tab = viewController?.faultLogTab {
            FaultLog.shared.addPage(tab.route, tabName: tab.name)
        }
        #endif

        handler?.handleBreadcrumb(message)
    }

    /// Use this method to report errors to the connected crash service.
    ///
    /// - parameters:
    ///    - name: The name of the error type. Errors with the same name should be grouped to a single error entry.
    ///    - reason: The arbitrary error reason.
    public func logError(name: String, reason: String? = nil) {
        let reason = reason ?? "Unknown reason."

        #if DEBUG
            if logToConsole {
                print("\(name) - \(reason)")
            }
        #endif

        handler?.handleError(name, reason: reason)
    }
}
