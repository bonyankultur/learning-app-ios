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

import Combine
import Foundation
import UserNotifications

public class PushNotificationsInteractor {
    public static var shared = PushNotificationsInteractor(
        notificationCenter: UNUserNotificationCenter.current(),
        notificationCenterDelegate: UserNotificationCenterDelegate(),
        logger: AppEnvironment.shared.logger
    )

    public let notificationCenter: UserNotificationCenterProtocol
    private let notificationCenterDelegate: UNUserNotificationCenterDelegate

    static let deviceTokenKey = "PushNotificationsInteractor.deviceToken"

    private let logger: LoggerProtocol
    private let defaults: UserDefaults
    private var deviceToken: Data?
    private var loginSession: LoginSession?
    private var api: API?
    /// True when the server knows this phone and its choices for the person who is logged in.
    private var isRegistered = false
    private var lastTry: Date?

    init(
        notificationCenter: UserNotificationCenterProtocol,
        notificationCenterDelegate: UNUserNotificationCenterDelegate,
        logger: LoggerProtocol,
        defaults: UserDefaults = .standard
    ) {
        self.notificationCenter = notificationCenter
        self.notificationCenterDelegate = notificationCenterDelegate
        self.notificationCenter.delegate = notificationCenterDelegate
        self.logger = logger
        self.defaults = defaults
    }

    /**
     - parameters:
        - deviceToken: The token received from Apple after we registered the device for push notifications at APNS.
     */
    public func applicationDidRegisterForPushNotifications(
        deviceToken: Data
    ) {
        if self.deviceToken == deviceToken {
            // The device token is already registered so we either
            // already subscribed for pushes or wait for the session token
            return
        }

        self.deviceToken = deviceToken
        defaults.set(deviceToken, forKey: Self.deviceTokenKey)
        subscribeToCanvasPushNotificationsIfNecessary()
    }

    /// The registration can fail without the person's fault, for example without a network. It is tried again here, at most once a minute.
    /// - parameters:
    ///   - register: Asks the system for the phone's address, if it is not known yet. This also helps a person who has just allowed notices in the settings.
    public func applicationDidComeToFront(register: () -> Void) {
        guard SchoolLogin.current?.hasPush == true, loginSession != nil, !isRegistered else { return }
        if let lastTry, Clock.now.timeIntervalSince(lastTry) < 60 { return }
        if deviceToken == nil {
            lastTry = Clock.now
            register()
        } else {
            subscribeToCanvasPushNotificationsIfNecessary()
        }
    }

    public func userDidLogin(
        api: API
    ) {
        guard
            let loginSession = api.loginSession,
            !loginSession.isFakeStudent,
            // The parent's phone gets no notices of the child whose view is open.
            !loginSession.isChildView
        else {
            return
        }

        if self.loginSession == loginSession {
            // This could happen if switch user was triggered
            // but after that the very same user logged in again.
            // Since we still have the login session saved we know
            // for sure that we haven't unsubscribed from pushes.
            return
        }

        self.loginSession = loginSession
        self.api = api
        subscribeToCanvasPushNotificationsIfNecessary()
    }

    /// For a person who logs out. It can be another one than the last person here, and the app can have started without a person.
    /// - returns: The phone's address, if it ever had one. The server must forget it for this person, see `LogoutInteractor`.
    public func forget(_ session: LoginSession) -> Data? {
        if SchoolLogin.current?.hasPush == true {
            // The next person on this phone must not read the notices of the one who has logged out.
            notificationCenter.removeAllDeliveredNotifications()
        }
        if loginSession == session {
            isRegistered = false
            loginSession = nil
            api = nil
        }
        return deviceToken ?? defaults.data(forKey: Self.deviceTokenKey)
    }

    public func unsubscribeFromCanvasPushNotifications() {
        if SchoolLogin.current?.hasPush == true {
            // The next person on this phone must not read the notices of the one who has logged out.
            notificationCenter.removeAllDeliveredNotifications()
        }
        isRegistered = false
        guard let deviceToken, let api else {
            return
        }
        api.makeRequest(DeletePushChannelRequest(pushToken: deviceToken)) { _, _, error in
            guard let error else { return }
            self.logger.error(error.localizedDescription)
        }
        loginSession = nil
        self.api = nil
    }

    private func subscribeToCanvasPushNotificationsIfNecessary() {
        guard let deviceToken, let api else {
            return
        }

        isRegistered = false
        lastTry = Clock.now
        createPushChannel(deviceToken: deviceToken, api: api)
    }

    /// An answer can come late, when another person has logged in or the phone has a new address. It then says nothing about them.
    private func registrationDidSucceed(deviceToken: Data, api: API) {
        guard self.deviceToken == deviceToken, let loginSession, loginSession == api.loginSession else { return }
        isRegistered = true
    }

    private func createPushChannel(
        deviceToken: Data,
        api: API,
        retriesLeft: Int = 4
    ) {
        api.makeRequest(PostCommunicationChannelRequest(pushToken: deviceToken)) { channel, _, error in
            let retryCodes = [Int(ECONNABORTED), NSURLErrorNetworkConnectionLost]
            if let code = (error as NSError?)?.code, retryCodes.contains(code), retriesLeft > 0 {
                return self.createPushChannel(deviceToken: deviceToken, api: api, retriesLeft: retriesLeft - 1)
            }
            guard let channelID = channel?.id.value, error == nil else {
                // Hide error alert when "Users can edit their communication channels" setting is turned off
                if error?.isForbidden == true {
                    return
                } else if error.isPushNotConfigured {
                    return
                } else {
                    // The person can do nothing about this, so it is not shown. The app tries again when it comes to the front.
                    if (error as NSError?)?.shouldRecordInCrashlytics != false {
                        RemoteLogger.shared.logError(name: "Push registration failed", reason: error?.localizedDescription)
                    }
                    return self.logger.error(error?.localizedDescription ?? "No push channel")
                }
            }
            if let session = api.loginSession {
                PushNoticeOwner.remember(channel: channelID, of: session)
            }
            SchoolTelemetry.pushRegistered()
            api.makeRequest(GetNotificationDefaultsFlagRequest()) { data, _, error in
                guard data == nil || error != nil else { // already set up defaults
                    return self.registrationDidSucceed(deviceToken: deviceToken, api: api)
                }
                self.setPushChannelDefaults(api, channelID: channelID, deviceToken: deviceToken)
            }
        }
    }

    private func setPushChannelDefaults(
        _ api: API,
        channelID: String,
        deviceToken: Data
    ) {
        api.makeRequest(GetNotificationPreferencesRequest(channelID: channelID)) { response, _, error in
            if let error = error {
                return self.logger.error(error.localizedDescription)
            }
            guard let preferences = response?.notification_preferences else { return }
            let ignore = ["registration", "summaries", "other", "migration", "alert", "reminder", "recording_ready"]
            let notifications = preferences.compactMap {
                ignore.contains($0.category ?? "") ? nil : $0.notification
            }
            let req = PutNotificationPreferencesRequest(channelID: channelID, notifications: notifications, frequency: .immediately)
            api.makeRequest(req) { _, _, error in
                if let error = error { return self.logger.error(error.localizedDescription) }
                self.registrationDidSucceed(deviceToken: deviceToken, api: api)
                api.makeRequest(PutNotificationDefaultsFlagRequest()) { _, _, error in
                    if let error = error { self.logger.error(error.localizedDescription) }
                }
            }
        }
    }
}
