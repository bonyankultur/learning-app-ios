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

import Foundation

/// The comment that a person types about the work of one student. It stays on the phone until it has arrived, see `TextDraftStore`.
public struct CommentDraft {
    private let store: TextDraftStore
    private let place: TextDraftStore.Place
    private let owner: LoginSession
    private let env: AppEnvironment

    /// - returns: Nil if nobody is logged in.
    /// - parameter criterionID: For the note to one criterion of the matrix.
    public init?(assignmentID: String, userID: String, criterionID: String? = nil, env: AppEnvironment) {
        self.init(assignmentID: assignmentID, userID: userID, criterionID: criterionID, env: env, store: TextDraftStore())
    }

    init?(assignmentID: String, userID: String, criterionID: String? = nil, env: AppEnvironment, store: TextDraftStore) {
        guard let owner = env.root.sessionOnScreen else { return nil }
        self.store = store
        self.place = .init(kind: criterionID == nil ? .comment : .matrixNote, assignmentID: assignmentID, userID: userID, part: criterionID)
        self.owner = owner
        self.env = env
    }

    public var text: String? { store.text(at: place, of: owner) }

    /// Call it after each change. An empty text is no draft.
    public func keep(_ text: String) {
        guard !trimmed(text).isEmpty else { return store.remove(at: place, of: owner) }
        // After a logout nothing of this person may come back to the phone.
        guard owner == env.root.sessionOnScreen || LoginSession.sessions.contains(owner) else { return }
        store.save(text, at: place, of: owner)
    }

    /// The person can have typed the next comment since, and that one stays.
    public func didArrive(_ text: String) {
        guard let saved = self.text, trimmed(saved) == trimmed(text) else { return }
        store.remove(at: place, of: owner)
    }

    /// The next comment can have taken the place of this one, and the page can be closed. So both are kept.
    public func didNotArrive(_ text: String) {
        let next = self.text ?? ""
        guard trimmed(next) != trimmed(text) else { return }
        keep(Self.text(text, before: next))
    }

    /// The comment that did not arrive, and after an empty line the one that the person has started since.
    public static func text(_ refused: String, before next: String) -> String {
        trimmed(next).isEmpty ? refused : refused + "\n\n" + next
    }

    private func trimmed(_ text: String) -> String {
        Self.trimmed(text)
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
