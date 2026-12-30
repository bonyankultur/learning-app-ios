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

/// What has come of a try to send a failed hand-in of the share sheet again.
public enum SharedHandInTry: Equatable {
    /// The files are on their way.
    case started
    /// The server had the work already.
    case hasArrived
    /// Nobody knows if the server has the work, for example without a network. So nothing has gone out.
    case noAnswer
    /// A copy is not here any more. Only the other app can share it again. The teacher must not get a part of the work.
    case filesAreGone(fileCount: Int)
    /// The server takes nothing more, or not this file.
    case refused(text: String)

    var text: String? {
        switch self {
        case .started, .hasArrived: nil
        case .noAnswer: String(localized: "Check the network and try again.", bundle: .core)
        case .filesAreGone(fileCount: 1): String(localized: "The file is no longer here. Share it again from the app where you have it.", bundle: .core)
        case .filesAreGone: String(localized: "Not all files are still here. Share them again from the app where you have them.", bundle: .core)
        case .refused(let text): text
        }
    }

    /// False if the next try gives the same answer.
    var canBeTriedAgain: Bool {
        switch self {
        case .started, .hasArrived, .noAnswer: true
        case .filesAreGone, .refused: false
        }
    }
}

/// Finds out if a failed hand-in may go out once more. The server can have it although the phone does not know it, and then the teacher would get it twice.
struct SharedHandInRepeater {
    enum Decision {
        case send
        case end(SharedHandInTry)
    }

    private struct HandIn {
        let courseID: String
        let assignmentID: String
        /// Nil if the app has not got the numbers of all files. Then the work has never gone out.
        let fileIDs: [String]?
        let urls: [URL]
    }

    let id: NSManagedObjectID
    let account: LoginSession
    let context: NSManagedObjectContext
    let api: API
    var localNotifications = LocalNotificationsInteractor()

    /// - parameters:
    ///   - completion: Called on the main thread.
    func decide(completion: @escaping (Decision) -> Void) {
        guard let handIn = read() else { return completion(.end(.hasArrived)) }
        guard let fileIDs = handIn.fileIDs else { return askForAssignment(of: handIn, completion: completion) }

        let request = GetSubmissionRequest(context: .course(handIn.courseID), assignmentID: handIn.assignmentID, userID: account.userID)
        api.makeRequest(request) { submission, response, _ in
            DispatchQueue.main.async {
                guard let submission else {
                    // If the server never shows the work, the assignment decides.
                    guard HandInAnswer(refusal: response) == .isMissing else { return completion(.end(.noAnswer)) }
                    return askForAssignment(of: handIn, completion: completion)
                }
                guard let attempt = submission.attempt(withOneOf: fileIDs) else { return askForAssignment(of: handIn, completion: completion) }
                SharedHandInRecord(id: id, context: context).didArrive(in: attempt, of: account, localNotifications: localNotifications)
                completion(.end(.hasArrived))
            }
        }
    }

    private func read() -> HandIn? {
        context.performAndWait {
            guard let handIn = try? context.existingObject(with: id) as? FileSubmission, !handIn.isSubmitted else { return nil }
            let fileIDs = handIn.files.compactMap(\.apiID)
            return HandIn(
                courseID: handIn.courseID,
                assignmentID: handIn.assignmentID,
                fileIDs: fileIDs.isEmpty || fileIDs.count < handIn.files.count ? nil : fileIDs,
                urls: handIn.files.map(\.localFileURL)
            )
        }
    }

    private func askForAssignment(of handIn: HandIn, completion: @escaping (Decision) -> Void) {
        let request = GetAssignmentRequest(courseID: handIn.courseID, assignmentID: handIn.assignmentID, include: [.submission, .can_submit])
        api.makeRequest(request) { assignment, response, _ in
            DispatchQueue.main.async {
                if let reason = assignment.flatMap({ $0.reasonAgainst(handIn.urls) }) { return completion(.end(.refused(text: reason))) }
                // Without the assignment, but with an answer, the server decides about the hand-in itself.
                guard assignment != nil || HandInAnswer(refusal: response) == .isMissing else { return completion(.end(.noAnswer)) }
                let areAllHere = !handIn.urls.isEmpty && handIn.urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
                completion(areAllHere ? .send : .end(.filesAreGone(fileCount: handIn.urls.count)))
            }
        }
    }
}

private extension APIAssignment {

    /// The same words as for a hand-in from the app itself.
    func reasonAgainst(_ files: [URL]) -> String? {
        let attempt = submission?.values.first?.attempt ?? 0
        let hasUsedAllAttempts = allowed_attempts.map { $0 > 0 && attempt >= $0 } == true
        // A teacher can give one person more attempts than all others, and only the server counts these.
        if can_submit == false || locked_for_user == true {
            return (hasUsedAllAttempts ? KeptReason.noAttemptsLeft : .closedAssignment).text
        }
        let kind = { (name: String) in name.lowercased() == "jpeg" ? "jpg" : name.lowercased() }
        let allowed = allowed_extensions ?? []
        guard !allowed.isEmpty, files.contains(where: { !allowed.map(kind).contains(kind($0.pathExtension)) }) else { return nil }
        return KeptReason.wrongKindOfFile.text(allowedExtensions: allowed)
    }
}
