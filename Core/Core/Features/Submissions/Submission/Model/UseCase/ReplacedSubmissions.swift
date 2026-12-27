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

import CoreData

/// Saves a list of hand-ins that takes the place of the one on the phone. A hand-in that comes again keeps its object. A page can be open on
/// it, and with a new object that page would be empty, and what the teacher chooses there would have no hand-in.
final class ReplacedSubmissions {

    /// Nil if nothing is to be replaced.
    private var saved: Set<String>?

    /// Before the first page of the answer.
    func begin() {
        saved = []
    }

    /// - parameters:
    ///   - moment: See `SavedMatrices`.
    ///   - old: What this list takes the place of. It goes after the last page of the answer, so a failed page takes nothing away.
    func save(_ items: [APISubmission], askedAt moment: Int?, replacing old: NSPredicate, isLastPage: Bool, in context: NSManagedObjectContext) {
        Submission.saveWithMatrix(items, askedAt: moment, in: context)
        saved?.formUnion(items.flatMap(\.namesOfAttempts))

        guard isLastPage, let saved else { return }
        self.saved = nil
        let stale = (context.fetch(old) as [Submission]).filter { !saved.contains($0.nameOfAttempt) }
        // The hand-in of another student can have taken its task away, see `Assignment.submission`. Only the task says which course it is.
        for submission in stale where submission.assignment == nil {
            submission.assignment = context.first(where: (\Assignment.id).string, equals: submission.assignmentID)
        }
        context.delete(stale.filter { old.evaluate(with: $0) })
    }
}

private extension APISubmission {

    var namesOfAttempts: [String] {
        let earlier = (submission_history ?? []).filter { $0.attempt != nil }
        return ([self] + earlier).map { Submission.nameOfAttempt($0.assignment_id.value, $0.user_id.value, $0.attempt ?? 0) }
    }
}

private extension Submission {

    var nameOfAttempt: String { Self.nameOfAttempt(assignmentID, userID, attempt) }

    static func nameOfAttempt(_ assignmentID: String, _ userID: String, _ attempt: Int) -> String {
        "\(assignmentID)/\(userID)/\(attempt)"
    }
}
