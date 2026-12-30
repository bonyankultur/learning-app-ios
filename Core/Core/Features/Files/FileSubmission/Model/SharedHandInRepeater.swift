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
    /// The person has handed in something else since. The old work goes over it only after a clear yes.
    case newerSubmission
    /// The server takes nothing more, or not this file.
    case refused(text: String)

    var text: String? {
        switch self {
        case .started, .hasArrived: nil
        case .noAnswer: String(localized: "Check the network and try again.", bundle: .core)
        case .filesAreGone(fileCount: 1): String(localized: "The file is no longer here. Share it again from the app where you have it.", bundle: .core)
        case .filesAreGone: String(localized: "Not all files are still here. Share them again from the app where you have them.", bundle: .core)
        case .newerSubmission: KeptReason.newerSubmission.text
        case .refused(let text): text
        }
    }

    /// False if the next try gives the same answer.
    var canBeTriedAgain: Bool {
        switch self {
        case .started, .hasArrived, .noAnswer, .newerSubmission: true
        case .filesAreGone, .refused: false
        }
    }
}

/// Finds out if a failed hand-in may go out once more. The server can have it although the phone does not know it, and then the teacher would get it twice.
struct SharedHandInRepeater {
    enum Decision {
        /// With the names that the uploads of its files have.
        case send(taskIDs: Set<String>)
        case end(SharedHandInTry)
    }

    private struct HandIn {
        let courseID: String
        let assignmentID: String
        /// Nil if the app has not got the numbers of all files. Then the work has never gone out.
        let fileIDs: [String]?
        let urls: [URL]
        let taskIDs: Set<String>
        /// Nil if the app does not know it.
        let sharedAt: Date?
    }

    private enum State {
        case failed(HandIn)
        case isDone
        /// This says nothing about the server.
        case isUnknown
    }

    let id: NSManagedObjectID
    let account: LoginSession
    let context: NSManagedObjectContext
    let api: API
    var shareDate: (URL) -> Date? = LostSharedCopies.shareDate
    var localNotifications = LocalNotificationsInteractor()

    /// - parameters:
    ///   - overNewer: See `SharedHandInReceiver.tryAgain`.
    ///   - completion: Called on the main thread.
    func decide(overNewer: Bool = false, completion: @escaping (Decision) -> Void) {
        let handIn: HandIn
        switch read() {
        case .failed(let failed): handIn = failed
        case .isDone: return completion(.end(.hasArrived))
        case .isUnknown: return completion(.end(.noAnswer))
        }
        guard let fileIDs = handIn.fileIDs else { return askForAssignment(of: handIn, overNewer: overNewer, completion: completion) }

        let request = GetSubmissionRequest(context: .course(handIn.courseID), assignmentID: handIn.assignmentID, userID: account.userID)
        api.makeRequest(request) { submission, response, _ in
            DispatchQueue.main.async {
                guard let submission else {
                    // If the server never shows the work, the assignment decides.
                    guard HandInAnswer(refusal: response) == .isMissing else { return completion(.end(.noAnswer)) }
                    return askForAssignment(of: handIn, overNewer: overNewer, completion: completion)
                }
                guard let attempt = submission.attempt(withOneOf: fileIDs) else {
                    return askForAssignment(of: handIn, overNewer: overNewer, completion: completion)
                }
                SharedHandInRecord(id: id, context: context).didArrive(in: attempt, of: account, localNotifications: localNotifications)
                completion(.end(.hasArrived))
            }
        }
    }

    private func read() -> State {
        context.performAndWait {
            guard let handIn = try? context.existingObject(with: id) as? FileSubmission else { return .isUnknown }
            guard !handIn.isSubmitted else { return .isDone }
            let fileIDs = handIn.files.compactMap(\.apiID)
            return .failed(HandIn(
                courseID: handIn.courseID,
                assignmentID: handIn.assignmentID,
                fileIDs: fileIDs.isEmpty || fileIDs.count < handIn.files.count ? nil : fileIDs,
                urls: handIn.files.map(\.localFileURL),
                taskIDs: Set(handIn.files.map { $0.objectID.uriRepresentation().absoluteString }),
                sharedAt: handIn.files.compactMap { shareDate($0.localFileURL) }.min()
            ))
        }
    }

    private func askForAssignment(of handIn: HandIn, overNewer: Bool, completion: @escaping (Decision) -> Void) {
        let request = GetAssignmentRequest(courseID: handIn.courseID, assignmentID: handIn.assignmentID, include: [.submission, .can_submit])
        api.makeRequest(request) { assignment, response, _ in
            DispatchQueue.main.async {
                guard let assignment else {
                    // The assignment is gone, or the person has left the course.
                    let isGone = HandInAnswer(refusal: response) == .isMissing
                    return completion(.end(isGone ? .refused(text: KeptReason.closedAssignment.text) : .noAnswer))
                }
                if let reason = assignment.reasonAgainst(handIn.urls) { return completion(.end(.refused(text: reason))) }
                let areAllHere = !handIn.urls.isEmpty && handIn.urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
                guard areAllHere else { return completion(.end(.filesAreGone(fileCount: handIn.urls.count))) }
                guard overNewer || !assignment.hasSubmission(after: handIn.sharedAt) else { return completion(.end(.newerSubmission)) }
                completion(.send(taskIDs: handIn.taskIDs))
            }
        }
    }
}

private extension APIAssignment {

    /// - parameters:
    ///   - date: Nil if nobody knows it. Then each hand-in can be a newer one.
    func hasSubmission(after date: Date?) -> Bool {
        guard let submittedAt = submission?.values.first?.submitted_at else { return false }
        return date.map { submittedAt > $0 } ?? true
    }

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
