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

import SwiftUI

extension UnsentComment {

    /// The phone can have the only copy of the file, so this asks first.
    public func askToRemove(env: AppEnvironment, from controller: UIViewController) {
        askToRemove(env: env, from: controller) { env.uploadManager.removeUnsentComment(self) }
    }

    /// - parameters:
    ///   - remove: For the files of a message, which wait in another place.
    func askToRemove(env: AppEnvironment, from controller: UIViewController, remove: @escaping () -> Void) {
        let alert = UIAlertController(
            title: String(localized: "Remove File", bundle: .core),
            message: String(localized: "Are you sure you want to remove this file?", bundle: .core),
            preferredStyle: .alert
        )
        alert.addAction(AlertAction(String(localized: "Cancel", bundle: .core), style: .cancel))
        alert.addAction(AlertAction(String(localized: "Remove", bundle: .core), style: .destructive) { _ in
            remove()
        })
        env.router.show(alert, from: controller, options: .modal())
    }
}

/// The comments that did not arrive, or not with all their files. A message uses it for its files too. Only the sender sees them, on this phone.
public struct UnsentCommentsView: View {
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let comments: [UnsentComment]
    private let buttonColor: Color
    private let send: (UnsentComment) -> Void
    private let remove: (UnsentComment) -> Void

    public init(
        comments: [UnsentComment],
        buttonColor: Color,
        send: @escaping (UnsentComment) -> Void,
        remove: @escaping (UnsentComment) -> Void
    ) {
        self.comments = comments
        self.buttonColor = buttonColor
        self.send = send
        self.remove = remove
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(comments, id: \.batchID) { comment in
                row(comment)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ comment: UnsentComment) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 16) {
                Text(comment.text)
                    .font(.regular14)
                    .foregroundStyle(Color.textDanger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // Also for a comment that the server never takes. Else each logout would ask about it.
                Button { remove(comment) } label: {
                    Image.xLine
                        .scaledIcon(size: 16)
                        .foregroundStyle(Color.textDark)
                }
                .accessibilityLabel(Text("Remove", bundle: .core))
                .accessibilityIdentifier("SubmissionComments.removeButton")
            }
            Button { send(comment) } label: {
                Text(comment.buttonTitle)
                    .font(.semibold16)
                    .foregroundStyle(buttonColor)
            }
            .accessibilityIdentifier("SubmissionComments.retryButton")
        }
    }
}
