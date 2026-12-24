//
// This file is part of Canvas.
// Copyright (C) 2026-present  Instructure, Inc.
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
import UIKit

/// Handles starting and ending analytics sessions, and handles the actual custom event tracking.
/// Intended to be created at application start and assigned to the singleton `Analytics.shared`.
/// Its `handleEvent()` is not intended to be used directly, but via the singleton's matching method.
public protocol AnalyticsHandler: AnyObject {

    func initializeTracking(
        environment: AppEnvironment,
        sessionStartCompletion: @escaping () -> Void
    ) -> AnyPublisher<Void, Error>

    func endTracking()

    func handleConsentChange(to isAnalyticsEnabled: Bool, sessionStartCompletion: @escaping () -> Void)

    func handleEvent(_ name: String, parameters: [String: Any]?)

    func handleScreenView(_ name: String, attributes: [String: String], duration: TimeInterval)
}

extension AnalyticsHandler {
    public func initializeTracking(environment: AppEnvironment) -> AnyPublisher<Void, Error> {
        initializeTracking(environment: environment, sessionStartCompletion: { })
    }

    public func handleConsentChange(to isAnalyticsEnabled: Bool) {
        handleConsentChange(to: isAnalyticsEnabled, sessionStartCompletion: { })
    }
}

extension AnalyticsHandler where Self == AnalyticsHandlerLive {
    public static func live(environment: AppEnvironment) -> AnalyticsHandlerLive {
        .init(
            analyticsTracker: Analytics.tracker,
            consentInteractorProvider: { .live(environment: $0) }
        )
    }
}

public final class AnalyticsHandlerLive: @MainActor AnalyticsHandler {

    private let analyticsTracker: AnalyticsTracker?

    // Checked here and not in the tracker, so that no receiver can forget the user's choice.
    private var isSessionInProgress = false

    // The interactor is created only when it's actually needed, so it uses
    // the environment after it's already set up for the logged in user.
    // This works around the lazy initialization of the AnalyticsHandler
    // in the AppDelegates, which happens before login.
    private let consentInteractorProvider: (AppEnvironment) -> AnalyticsConsentInteractor
    private var consentInteractor: AnalyticsConsentInteractor?

    public init(
        analyticsTracker: AnalyticsTracker?,
        consentInteractorProvider: @escaping (AppEnvironment) -> AnalyticsConsentInteractor
    ) {
        self.analyticsTracker = analyticsTracker
        self.consentInteractorProvider = consentInteractorProvider
    }

    @MainActor
    public func initializeTracking(
        environment: AppEnvironment,
        sessionStartCompletion: @escaping () -> Void
    ) -> AnyPublisher<Void, Error> {
        // Without a receiver there is nothing to ask the user about.
        guard analyticsTracker != nil else {
            return Publishers.typedJust(()).receive(on: DispatchQueue.main).eraseToAnyPublisher()
        }

        consentInteractor = consentInteractorProvider(environment)

        return isTrackingEnabled()
            .receive(on: DispatchQueue.main)
            .map { [weak self] isEnabled in
                self?.handleConsentChange(to: isEnabled, sessionStartCompletion: sessionStartCompletion)
            }
            .eraseToAnyPublisher()
    }

    private func isTrackingEnabled() -> AnyPublisher<Bool, Error> {
        guard !ProcessInfo.isUITest else {
            return Publishers.typedJust(false)
        }

        guard let consentInteractor else {
            return Publishers.typedJust(false)
        }

        return consentInteractor.getTrackingPolicy(ignoreCache: true)
            .receive(on: DispatchQueue.main)
            .flatMap { [weak self] trackingPolicy -> AnyPublisher<Bool, Error> in
                guard let self else { return Publishers.noInstanceFailure() }

                switch trackingPolicy {
                case .trackingEnabled:
                    return Publishers.typedJust(true)
                case .trackingDisabled:
                    return Publishers.typedJust(false)
                case .askForConsent:
                    return showAndHandleConsentDialog()
                }
            }
            .eraseToAnyPublisher()
    }

    private func showAndHandleConsentDialog() -> AnyPublisher<Bool, Error> {
        Future<Bool, Never> { promise in
            UIAlertController.showAnalyticsConsentDialog { consentFromDialog in
                promise(.success(consentFromDialog))
            }
        }
        .tryMap { [weak self] value in
            try self?.consentInteractor?.setConsent(value)
            return value
        }
        .eraseToAnyPublisher()
    }

    @MainActor
    public func endTracking() {
        isSessionInProgress = false
        analyticsTracker?.endSession()
    }

    @MainActor
    public func handleConsentChange(to isAnalyticsEnabled: Bool, sessionStartCompletion: @escaping () -> Void) {
        isSessionInProgress = isAnalyticsEnabled
        if isAnalyticsEnabled {
            analyticsTracker?.startSession(completion: sessionStartCompletion)
        } else {
            analyticsTracker?.endSession()
        }
    }

    public func handleEvent(_ name: String, parameters: [String: Any]?) {
        guard isSessionInProgress else { return }
        analyticsTracker?.track(name, parameters: parameters)
    }

    public func handleScreenView(_ name: String, attributes: [String: String], duration: TimeInterval) {
        guard isSessionInProgress else { return }
        analyticsTracker?.trackScreen(name, attributes: attributes, duration: duration)
    }
}
