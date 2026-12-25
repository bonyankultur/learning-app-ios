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

#if TEST_MENU

import Foundation
import Sentry

/// The only place that knows where a fault report goes. The page and the facts know nothing about the service.
///
/// It is apart because the owner can still decide that no picture goes to Sentry. Then the report goes to the school's own
/// server, and only this type changes. Now it goes to the school's project at Sentry: the app already sends there, and the
/// package keeps a report on the phone until it can be sent, also after a restart.
///
/// The package does not show feedback to `beforeSend`, so the last check in `SchoolTelemetry` does not see this report. What it may
/// hold is decided in FaultLog.swift, and scripts/telemetry-check makes sure that no other code sends feedback or a picture.
enum FaultReportSender {

    /// - returns: False if this is no version for testers, or if it has no address to send to. Then nothing is kept.
    static func send(_ report: FaultReport, bundle: Bundle = .main) -> Bool {
        let environment = bundle.object(forInfoDictionaryKey: "SentryEnvironment") as? String
        guard SchoolTelemetry.isStarted, TelemetryScrubber.isForTesters(environment: environment) else { return false }
        let picture = report.picture.map { Attachment(data: $0, filename: "report.jpg", contentType: "image/jpeg") }
        SentrySDK.capture(feedback: SentryFeedback(
            message: report.message,
            name: report.loginName,
            email: nil,
            source: .custom,
            attachments: picture.map { [$0] }
        ))
        return true
    }
}

#endif
