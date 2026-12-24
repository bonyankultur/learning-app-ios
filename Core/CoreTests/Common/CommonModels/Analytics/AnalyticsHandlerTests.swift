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
import XCTest
@testable import Core
import TestsFoundation

final class AnalyticsHandlerLiveTests: CoreTestCase {

    private var tracker: AnalyticsTrackerMock!
    private var consentInteractor: AnalyticsConsentInteractorMock!
    private var testee: AnalyticsHandlerLive!

    override func setUp() {
        super.setUp()
        tracker = .init()
        consentInteractor = .init()
        MainActor.assumeIsolated {
            testee = makeHandler(tracker: tracker)
        }
    }

    override func tearDown() {
        testee = nil
        consentInteractor = nil
        tracker = nil
        super.tearDown()
    }

    // MARK: - initializeTracking

    @MainActor
    func test_initializeTracking_whenTrackingIsEnabled_shouldStartSession() {
        consentInteractor.getTrackingPolicyResult = .trackingEnabled

        let sessionStarted = expectation(description: "session start completion called")
        XCTAssertFinish(testee.initializeTracking(environment: environment) {
            sessionStarted.fulfill()
        })

        wait(for: [sessionStarted], timeout: 2)
        XCTAssertEqual(tracker.startSessionCallsCount, 1)
        XCTAssertEqual(tracker.endSessionCallsCount, 0)
    }

    @MainActor
    func test_initializeTracking_whenTrackingIsDisabled_shouldEndSession() {
        consentInteractor.getTrackingPolicyResult = .trackingDisabled

        XCTAssertFinish(testee.initializeTracking(environment: environment))

        XCTAssertEqual(tracker.endSessionCallsCount, 1)
        XCTAssertEqual(tracker.startSessionCallsCount, 0)
    }

    @MainActor
    func test_initializeTracking_whenConsentNeeded_shouldShowConsentDialogAndNotFinish() {
        consentInteractor.getTrackingPolicyResult = .askForConsent

        XCTAssertNoOutput(testee.initializeTracking(environment: environment))

        XCTAssertEqual(tracker.endSessionCallsCount, 0)
        XCTAssertEqual(tracker.startSessionCallsCount, 0)
    }

    @MainActor
    func test_initializeTracking_whenNoTrackerIsConnected_shouldFinishWithoutAskingForConsent() {
        consentInteractor.getTrackingPolicyResult = .askForConsent
        testee = makeHandler(tracker: nil)

        XCTAssertFinish(testee.initializeTracking(environment: environment))
    }

    // MARK: - handleConsentChange

    @MainActor
    func test_handleConsentChange_whenEnabled_shouldStartSession() {
        let sessionStarted = expectation(description: "session start completion called")

        testee.handleConsentChange(to: true) { sessionStarted.fulfill() }

        wait(for: [sessionStarted], timeout: 2)
        XCTAssertEqual(tracker.startSessionCallsCount, 1)
        XCTAssertEqual(tracker.endSessionCallsCount, 0)
    }

    @MainActor
    func test_handleConsentChange_whenDisabled_shouldEndSession() {
        testee.handleConsentChange(to: false, sessionStartCompletion: { })

        XCTAssertEqual(tracker.endSessionCallsCount, 1)
        XCTAssertEqual(tracker.startSessionCallsCount, 0)
    }

    // MARK: - endTracking

    @MainActor
    func test_endTracking_shouldCallEndSessionOnTracker() {
        testee.endTracking()

        XCTAssertEqual(tracker.endSessionCallsCount, 1)
    }

    // MARK: - handleEvent

    @MainActor
    func test_handleEvent_whenSessionIsInProgress_shouldTrackEvent() {
        startTrackerSession()

        testee.handleEvent("some event", parameters: ["key": "value"])

        XCTAssertEqual(tracker.trackCallsCount, 1)
        XCTAssertEqual(tracker.trackInput?.name, "some event")
        XCTAssertEqual(tracker.trackInput?.parameters?["key"] as? String, "value")
    }

    @MainActor
    func test_handleEvent_whenNoSessionIsInProgress_shouldNotTrackEvent() {
        testee.handleEvent("some event", parameters: nil)

        XCTAssertEqual(tracker.trackCallsCount, 0)
    }

    // MARK: - handleScreenView

    @MainActor
    func test_handleScreenView_shouldTrackOnlyDuringSession() {
        // WHEN no session is in progress
        testee.handleScreenView("some screen", attributes: [:], duration: 42)
        // THEN
        XCTAssertEqual(tracker.trackScreenInput?.name, nil)

        // WHEN a session is in progress
        startTrackerSession()
        testee.handleScreenView("some screen", attributes: [:], duration: 42)
        // THEN
        XCTAssertEqual(tracker.trackScreenInput?.name, "some screen")
        XCTAssertEqual(tracker.trackScreenInput?.duration, 42)
    }

    // MARK: - Private helpers

    @MainActor
    private func makeHandler(tracker: AnalyticsTracker?) -> AnalyticsHandlerLive {
        AnalyticsHandlerLive(
            analyticsTracker: tracker,
            consentInteractorProvider: { [consentInteractor] _ in consentInteractor }
        )
    }

    @MainActor
    private func startTrackerSession() {
        consentInteractor.getTrackingPolicyResult = .trackingEnabled
        let sessionStarted = expectation(description: "session started")
        XCTAssertFinish(testee.initializeTracking(environment: environment) { sessionStarted.fulfill() })
        wait(for: [sessionStarted], timeout: 2)
    }
}
