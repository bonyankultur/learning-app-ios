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

import CoreData
import Foundation
import SwiftUI

public final class FileUploadNotificationCardItemViewModel: ObservableObject, Identifiable {
    public enum State {
        case uploading, success, failure

        var text: String {
            switch self {
            case .uploading: return String(localized: "Uploading Submission", bundle: .core)
            case .success: return String(localized: "Submission Uploaded", bundle: .core)
            case .failure: return String(localized: "Submission Failed", bundle: .core)
            }
        }

        var image: Image {
            switch self {
            case .uploading: return .share
            case .success: return .checkLine
            case .failure: return .warningBorderlessLine
            }
        }

        var color: Color {
            switch self {
            case .uploading: return .brandPrimaryGround
            case .success: return .backgroundSuccess
            case .failure: return .backgroundDanger
            }
        }
    }

    // MARK: - Dependencies

    public let id: NSManagedObjectID
    public let assignmentName: String
    public let courseID: String
    public let assignmentID: String
    public let progress: Float?
    public var state: State
    private let cardDidTap: (
        NSManagedObjectID,
        WeakViewController
    ) -> Void
    private let dismissDidTap: () -> Void
    /// What the person must know before the next tap, or why it cannot go out.
    let messages: [String]
    let tryAgainTitle: String
    /// Nil if there is no use in it.
    let tryAgainDidTap: (() -> Void)?

    // MARK: - Outputs

    @Published public private(set) var isHiddenByUser: Bool

    // MARK: - Init

    public init(
        id: NSManagedObjectID,
        assignmentName: String,
        courseID: String,
        assignmentID: String,
        progress: Float? = nil,
        state: State,
        isHiddenByUser: Bool,
        cardDidTap: @escaping (
            NSManagedObjectID,
            WeakViewController
        ) -> Void,
        dismissDidTap: @escaping () -> Void,
        messages: [String] = [],
        tryAgainTitle: String = String(localized: "Retry", bundle: .core),
        tryAgainDidTap: (() -> Void)? = nil
    ) {
        self.id = id
        self.assignmentName = assignmentName
        self.courseID = courseID
        self.assignmentID = assignmentID
        self.progress = progress
        self.state = state
        self.isHiddenByUser = isHiddenByUser
        self.cardDidTap = cardDidTap
        self.dismissDidTap = dismissDidTap
        self.messages = messages
        self.tryAgainTitle = tryAgainTitle
        self.tryAgainDidTap = tryAgainDidTap
    }

    public func hideDidTap() {
        isHiddenByUser = true
        dismissDidTap()
    }
}
