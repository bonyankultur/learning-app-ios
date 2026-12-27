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

/// A file that a student handed in, for the teacher who opens it. It is a child's data, and a copy that has left the app cannot come back.
/// So sharing is possible, but not by accident: it is not beside the file, there is no link to copy, and a question comes first.
public struct StudentFile: Equatable {

    public enum Kind {
        case recording
        case file
    }

    /// For the `userInfo` of a route to the page of a file.
    public static let routeKey = "studentFile"

    public let kind: Kind
    /// Nil if the teacher must not know the name, or if the file belongs to a group.
    public let studentName: String?
    /// False for a file behind a link. It can also be a file of the teacher, for example in the question of a quiz. The page of the file asks
    /// the server then, and it counts as the file of a student until the server says something else.
    let isOwnerKnown: Bool

    public init(kind: Kind, studentName: String?) {
        self.init(kind: kind, studentName: studentName, isOwnerKnown: true)
    }

    private init(kind: Kind, studentName: String?, isOwnerKnown: Bool) {
        self.kind = kind
        self.studentName = studentName
        self.isOwnerKnown = isOwnerKnown
    }

    /// For the links in what a student has written or handed in.
    public static let userInfoOfLinks: [String: Any] = [
        routeKey: StudentFile(kind: .file, studentName: nil, isOwnerKnown: false)
    ]

    /// For the row that begins with it.
    var shareTitle: String {
        switch kind {
        case .recording: String(localized: "Share Recording", bundle: .core)
        case .file: String(localized: "Share File", bundle: .core)
        }
    }

    var question: String {
        guard let firstName = studentName?.split(separator: " ").first.map(String.init) else {
            return switch kind {
            case .recording: String(localized: "Share the student’s recording?", bundle: .core)
            case .file: String(localized: "Share the student’s file?", bundle: .core)
            }
        }
        let template = switch (kind, firstName.endsWithSoundOfS) {
        case (.recording, false): String(localized: "Share %@’s recording?", bundle: .core)
        case (.recording, true): String(localized: "Share %@’ recording?", bundle: .core)
        case (.file, false): String(localized: "Share %@’s file?", bundle: .core)
        case (.file, true): String(localized: "Share %@’ file?", bundle: .core)
        }
        return String.localizedStringWithFormat(template, firstName)
    }

    /// - returns: The question.
    @discardableResult
    func askBeforeSharing(from page: UIViewController, env: AppEnvironment, share: @escaping () -> Void) -> UIViewController {
        let alert = UIAlertController(
            title: question,
            message: String(localized: "A copy leaves the app. The school can not take it back.", bundle: .core),
            preferredStyle: .alert
        )
        alert.addAction(AlertAction(String(localized: "Cancel", bundle: .core), style: .cancel))
        alert.addAction(AlertAction(String(localized: "Share", bundle: .core), style: .default) { _ in share() })
        env.router.show(alert, from: page, options: .modal())
        return alert
    }
}
