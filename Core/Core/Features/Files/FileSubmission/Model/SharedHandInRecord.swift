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
import Foundation

/// A hand-in of the share sheet in the database, for those who ask the server about it and write down what it says.
struct SharedHandInRecord {
    let id: NSManagedObjectID
    let context: NSManagedObjectContext

    /// - returns: False if it is gone or cannot be saved.
    func change(_ change: (FileSubmission) -> Void) -> Bool {
        context.performAndWait {
            guard let handIn = try? context.existingObject(with: id) as? FileSubmission else { return false }
            change(handIn)
            do {
                try context.saveAndNotify()
                return true
            } catch {
                context.rollback()
                return false
            }
        }
    }

    /// The server has the work, so the copies of its files go. The person hears it if the server has left out a file.
    func didArrive(in attempt: APISubmission, of account: LoginSession, localNotifications: LocalNotificationsInteractor) {
        var files: [(url: URL, id: String?)] = []
        var place = (courseID: "", assignmentID: "", assignmentName: "")
        let isSaved = change { handIn in
            handIn.isSubmitted = true
            handIn.submissionError = nil
            files = handIn.files.map { ($0.localFileURL, $0.apiID) }
            place = (handIn.courseID, handIn.assignmentID, handIn.assignmentName)
        }
        guard isSaved else { return }
        files.forEach { try? FileManager.default.removeItem(at: $0.url) }
        guard let missingFiles = MissingFiles(answer: attempt, fileIDs: files.compactMap(\.id)) else { return }
        localNotifications.sendCompletedNotification(
            courseID: place.courseID,
            assignmentID: place.assignmentID,
            assignmentName: place.assignmentName,
            missingFiles: missingFiles,
            areFilesHere: false,
            of: account
        )
    }
}

extension APISubmission {

    /// The server leaves out a file that it does not find, and the person can have handed in something else since. So one file in any attempt is enough. The
    /// numbers belong to one upload only, and an older hand-in never has them.
    /// - parameters:
    ///   - fileIDs: The numbers of the files of a hand-in.
    func attempt(withOneOf fileIDs: [String]) -> APISubmission? {
        ([self] + (submission_history ?? [])).first { attempt in
            attempt.attachments?.contains { fileIDs.contains($0.id.value) } == true
        }
    }
}
