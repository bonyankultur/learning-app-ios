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

/// A hand-in or a comment that stopped because the login of the person had ended. All its files have the same `batchID`.
struct StoppedWork: Equatable {
    let batchID: String
    let context: FileUploadContext
    let createdAt: Date?
    /// The numbers of the files on the server, or nil if some of them are not there yet.
    let fileIDs: Set<String>?
}

/// Why a hand-in did not arrive, if the app knows it. The page of the hand-in shows it, and what the person can do about it.
enum KeptReason: CaseIterable {
    /// The assignment takes more, so the person can send this one too.
    case newerSubmission
    case closedAssignment
    /// The person has stopped the upload. The app does not start it again by itself.
    case stoppedByPerson
    case loggedOut
    case noAttemptsLeft
    case tooLarge
    case wrongKindOfFile

    var text: String {
        switch self {
        case .newerSubmission: String(localized: "There is a newer submission for this assignment.", bundle: .core)
        case .closedAssignment: String(localized: "This assignment takes no more submissions.", bundle: .core)
        case .stoppedByPerson: String(localized: "You canceled the submission.", bundle: .core)
        case .loggedOut: String(localized: "You logged out before your work was handed in. Hand it in again.", bundle: .core)
        case .noAttemptsLeft: String(localized: "You have no attempts left.", bundle: .core)
        case .tooLarge: String(localized: "The file is too large.", bundle: .core)
        case .wrongKindOfFile: String(localized: "The assignment does not take this kind of file.", bundle: .core)
        }
    }

    /// The database keeps only `text`, so the page adds the kinds of files that it knows of the assignment.
    func text(allowedExtensions: [String]) -> String {
        guard self == .wrongKindOfFile, !allowedExtensions.isEmpty else { return text }
        let list = ListFormatter.localizedString(from: allowedExtensions, conjunction: .or)
        return String.localizedStringWithFormat(String(localized: "The assignment takes %@.", bundle: .core), list)
    }

    /// False if it is about the whole work.
    var isAboutTheFile: Bool { self == .tooLarge || self == .wrongKindOfFile }

    /// False if a new try gives the same answer.
    var canBeSentAgain: Bool {
        switch self {
        case .closedAssignment, .tooLarge, .wrongKindOfFile: false
        case .newerSubmission, .stoppedByPerson, .loggedOut, .noAttemptsLeft: true
        }
    }

    /// The database keeps only the text.
    init?(uploadError: String?) {
        guard let reason = Self.allCases.first(where: { $0.text == uploadError }) else { return nil }
        self = reason
    }
}

/// The word for the files of one work that wait on the phone. The page of the failed work and the card of the assignment use the same.
public enum KeptFiles {
    /// Sound or film
    case recording
    case file
    case files

    public init(_ files: [File]) {
        if files.count > 1 {
            self = .files
        } else {
            self = files.first?.handInKind == .recording ? .recording : .file
        }
    }

    public var stillHereText: String {
        switch self {
        case .recording: String(localized: "The recording is still here.", bundle: .core)
        case .file: String(localized: "The file is still here.", bundle: .core)
        case .files: String(localized: "The files are still here.", bundle: .core)
        }
    }

    /// The server has the files, but not the hand-in.
    var handInFailureText: String {
        switch self {
        case .recording: String(localized: "The submission did not arrive. The recording is still here.", bundle: .core)
        case .file: String(localized: "The submission did not arrive. The file is still here.", bundle: .core)
        case .files: String(localized: "The submission did not arrive. The files are still here.", bundle: .core)
        }
    }
}

extension File {

    /// What a page says about a file that did not arrive. `uploadError` can be the text of the server, in any language and with words that
    /// help nobody, so it never shows as it is.
    /// - parameters:
    ///   - files: All files of the same work.
    ///   - allowedExtensions: What the assignment takes. Empty if the page does not know it.
    func failureText(in files: [File], allowedExtensions: [String] = []) -> String? {
        guard let uploadError else { return nil }
        if let reason = KeptReason(uploadError: uploadError) { return reason.text(allowedExtensions: allowedExtensions) }
        // The name stands only beside the file that is missing.
        if let missingFiles { return missingFiles.name == nameOnPhone ? missingFiles.text : missingFiles.countText }
        // Without its number, the file goes out again at the next try. Then only the text knows that the hand-in is missing.
        if uploadError == handInFailureText { return KeptFiles(files).handInFailureText }
        if isUploaded, case .submission? = context { return KeptFiles(files).handInFailureText }
        return uploadFailureText
    }

    var uploadFailureText: String {
        handInKind == .recording
            ? String(localized: "The recording could not be uploaded. It is still here.", bundle: .core)
            : String(localized: "The file could not be uploaded. It is still here.", bundle: .core)
    }

    /// The words of the app for a fault that has no words for a person, see `textForPerson`.
    /// - parameters:
    ///   - step: What has failed.
    func failureText(at step: TelemetryScrubber.Step) -> String {
        switch context {
        case .submission: step == .submission ? handInFailureText : uploadFailureText
        case .submissionComment: uploadFailureText
        // Only work for a teacher waits on the phone.
        default: String(localized: "Failed to upload", bundle: .core)
        }
    }

    /// False if the assignment takes nothing more, or not this file. The page of the failed work has no button to try again then.
    public var canBeSentAgain: Bool { KeptReason(uploadError: uploadError)?.canBeSentAgain != false }

    /// True if the hand-in can only go out with another file in the place of this one.
    var mustBeReplaced: Bool { unusableFileText(allowedExtensions: []) != nil }

    /// The server has got it in a try that failed because of another file. It waits for the next one, as a file that was only chosen.
    public var waitsForAnotherFile: Bool { isUploaded && context == nil && uploadError == nil && !isUploading }

    /// The words for a file that was only chosen, if the assignment does not take its kind. Nil if it can go out.
    /// - parameters:
    ///   - allowedExtensions: What the assignment takes. Empty if it takes all.
    func wrongKindText(allowedExtensions: [String]) -> String? {
        guard uploadError == nil, !isUploaded, !isUploading, !allowedExtensions.isEmpty, let localFileURL else { return nil }
        // Two names for one kind. The server decides if it takes both.
        let kind = { (name: String) in name.lowercased() == "jpeg" ? "jpg" : name.lowercased() }
        guard !allowedExtensions.map(kind).contains(kind(localFileURL.pathExtension)) else { return nil }
        return KeptReason.wrongKindOfFile.text(allowedExtensions: allowedExtensions)
    }

    /// Why no server takes this file. Nil if the fault is not in the file.
    public func unusableFileText(allowedExtensions: [String]) -> String? {
        guard let reason = KeptReason(uploadError: uploadError), reason.isAboutTheFile else { return nil }
        return reason.text(allowedExtensions: allowedExtensions)
    }

    /// The database keeps this one, also if there are several files.
    var handInFailureText: String { KeptFiles([self]).handInFailureText }
}

extension Assignment {

    func takesKind(of file: File) -> Bool {
        let allowed = allowedExtensions.map { $0.lowercased() }
        return allowed.isEmpty || allowed.contains(file.localFileURL?.pathExtension.lowercased() ?? "")
    }
}

extension UploadManager {

    /// The server says only in its own words why it takes no hand-in, and a closed assignment only leads to another page. So after each
    /// answer that is no success, the app looks at what it knows about the assignment. Without a clear answer there is no reason.
    func reason(for error: Error, step: TelemetryScrubber.Step, of file: File) -> KeptReason? {
        let nsError = error as NSError
        let code = nsError.domain == NSError.Constants.domain ? nsError.code : nil
        // It counts for every file, also in a comment.
        if code == HttpError.tooLarge { return .tooLarge }
        guard case let .submission(_, assignmentID, _, _)? = file.context else { return nil }

        // Without an answer of the server, for example without a network, there is no number.
        guard code.map({ $0 != 0 }) == true || error is APIError else { return nil }
        // The database with the assignment is the one of the open account.
        guard let session = environment.currentSession, let user = file.user, user == session else { return nil }

        let context = environment.database.newBackgroundContext()
        return context.performAndWait { () -> KeptReason? in
            let assignment: Assignment? = context.first(where: (\Assignment.id).string, equals: assignmentID)
            guard let assignment else { return nil }
            if code == HttpError.badRequest, step != .submission, !assignment.takesKind(of: file) {
                return .wrongKindOfFile
            }
            if !assignment.hasAttemptsLeft { return .noAttemptsLeft }
            return assignment.lockAt.map { $0 <= Clock.now } == true ? .closedAssignment : nil
        }
    }

    /// The teacher can have changed the assignment since the page loaded it. So after a refused file that has no reason here, the app asks
    /// the server for the assignment one time, and then it can compare again.
    /// - parameters:
    ///   - completion: Called only if the assignment has come and is saved.
    func askForAssignment(of file: File, refusedWith error: Error, at step: TelemetryScrubber.Step, completion: @escaping () -> Void) {
        let nsError = error as NSError
        guard nsError.domain == NSError.Constants.domain, nsError.code == HttpError.badRequest, step != .submission,
              case let .submission(courseID, assignmentID, _, _)? = file.context,
              let user = file.user, let session = environment.currentSession, user == session
        else { return }
        GetAssignment(courseID: courseID, assignmentID: assignmentID, include: [.submission])
            .fetch(environment: environment, force: true) { assignment, _, failure in
                if assignment != nil, failure == nil { completion() }
            }
    }
}

extension StoppedWork {

    enum Decision: Equatable {
        case send
        case hasArrived
        case keep(KeptReason)
    }

    /// The person can have handed in something else since, for example on a computer. So the app asks the server before it sends.
    func decision(for assignment: APIAssignment) -> Decision {
        guard case let .submission(_, _, _, attempt) = context else { return .send }
        let submission = assignment.submission?.values.first

        if let fileIDs, !fileIDs.isEmpty, fileIDs == Set(submission?.attachments?.map(\.id.value) ?? []) {
            return .hasArrived
        }

        // After the due date the server still takes the work and calls it late. This is no only if it takes nothing more.
        if assignment.can_submit == false || assignment.locked_for_user == true { return .keep(.closedAssignment) }

        let isNewer: Bool
        if let attempt, let lastAttempt = submission?.attempt {
            isNewer = lastAttempt >= attempt
        } else if let createdAt, let submittedAt = submission?.submitted_at {
            isNewer = submittedAt > createdAt
        } else {
            isNewer = false
        }
        return isNewer ? .keep(.newerSubmission) : .send
    }
}

extension UploadManager {

    func isStoppedByLogin(batchID: String) -> Bool {
        let context = database.newBackgroundContext()
        return context.performAndWait {
            let files: [File] = context.fetch(predicate(userPredicate: .all, batchID: batchID))
            return files.contains(where: UnsentWorkFolder.shared.isStoppedByLogin)
        }
    }

    func stoppedWork(of session: LoginSession) -> [StoppedWork] {
        let context = database.newBackgroundContext()
        return context.performAndWait {
            let files: [File] = context.fetch(NSPredicate(
                format: "%K == %@ AND %K != nil",
                #keyPath(File.userID), session.userID,
                #keyPath(File.batchID)
            ))
            let batches = Dictionary(grouping: files.filter { file in file.user.map { $0 == session } == true }) { $0.batchID ?? "" }
            return batches.compactMap { batchID, files in
                guard files.contains(where: UnsentWorkFolder.shared.isStoppedByLogin),
                      let context = files.compactMap({ $0.context }).first
                else { return nil }
                let fileIDs = files.compactMap { $0.id }
                return StoppedWork(
                    batchID: batchID,
                    context: context,
                    createdAt: files.compactMap { $0.createdAt }.min(),
                    fileIDs: fileIDs.count == files.count ? Set(fileIDs) : nil
                )
            }
        }
    }

    /// Takes the mark away before the work goes out. So it goes out by itself one time only, also if the app ends in the middle.
    /// - returns: False if someone else was first.
    func claim(_ work: StoppedWork, of session: LoginSession) -> Bool {
        let context = database.newBackgroundContext()
        return context.performAndWait {
            let files: [File] = context.fetch(predicate(user: File.User(session: session), batchID: work.batchID))
            guard files.contains(where: UnsentWorkFolder.shared.isStoppedByLogin) else { return false }
            files.forEach { UnsentWorkFolder.shared.setStoppedByLogin(false, for: $0) }
            return true
        }
    }

    func keep(_ work: StoppedWork, of session: LoginSession, reason: KeptReason) {
        let context = database.newBackgroundContext()
        context.performAndWait {
            let files: [File] = context.fetch(predicate(user: File.User(session: session), batchID: work.batchID))
            files.forEach { $0.uploadError = reason.text }
            try? context.save()
        }
    }
}

// MARK: - Before the button to try again

public enum HandInAnswer {
    /// The server has the work. The phone has forgotten it.
    case hasArrived
    case isMissing
    /// Nobody knows it, for example without a network.
    case noAnswer

    /// If the server never lets the person see the task or its work, the question has no better answer later. The button must not stay
    /// without an effect then, and the server decides about the new try.
    init(refusal: URLResponse?) {
        let status = (refusal as? HTTPURLResponse)?.statusCode
        self = status == 403 || status == 404 ? .isMissing : .noAnswer
    }
}

extension UploadManager {

    /// The server can have taken a hand-in whose answer never came, for example because the app was closed. A new upload gives the files new
    /// numbers, and then the server would take the same work a second time. So ask first.
    /// - parameters:
    ///   - file: One of the files of the open account.
    public func askServer(aboutHandInOf file: File, completion: @escaping (HandInAnswer) -> Void) {
        guard case let .submission(courseID, assignmentID, _, _)? = file.context, let batchID = file.batchID, let user = file.user else {
            return completion(.isMissing)
        }
        let files: [File] = viewContext.fetch(predicate(user: user, batchID: batchID))
        // Before all files are there, the app has not handed them in.
        guard !files.isEmpty, files.isAllUploaded else { return completion(.isMissing) }
        let fileIDs = Set(files.compactMap { $0.id })

        let request = GetAssignmentRequest(courseID: courseID, assignmentID: assignmentID, include: [.submission])
        environment.api.makeRequest(request) { [weak self] assignment, response, _ in
            performUIUpdate {
                guard let self, let assignment else { return completion(HandInAnswer(refusal: response)) }
                guard let submission = assignment.submission?.values.first,
                      Set(submission.attachments?.map(\.id.value) ?? []) == fileIDs
                else { return completion(.isMissing) }

                self.delete(user: user, batchID: batchID, in: self.database.newBackgroundContext())
                self.removeNoticeIfAllHasArrived(of: user)
                self.tellOpenPages(about: submission, assignmentID: assignmentID, of: user)
                completion(.hasArrived)
            }
        }
    }
}

extension UploadManager {

    /// The server can still have files of a hand-in that did not go out. A second upload would give them another name there, and the
    /// teacher would see it. But a hand-in without one of them would not be complete. So this takes the number away only from the files
    /// that the server does not have, and the next try uploads only these.
    public func forgetNumbersOfLostFiles(inWorkOf file: File, completion: @escaping () -> Void) {
        guard let batchID = file.batchID, let user = file.user else { return completion() }
        let files: [File] = viewContext.fetch(predicate(user: user, batchID: batchID))

        let group = DispatchGroup()
        for file in files {
            guard let fileID = file.id else { continue }
            group.enter()
            environment.api.makeRequest(GetFileRequest(context: nil, fileID: fileID, include: [])) { [viewContext] answer, _, error in
                performUIUpdate {
                    if file.managedObjectContext != nil { viewContext.refresh(file, mergeChanges: true) }
                    // The server can also answer with a file that has taken the place of this one. And it leaves a hidden file out of the
                    // hand-in without a word.
                    let isThere = answer?.id.value == fileID && answer?.hidden != true && error == nil
                    // After a second press, this answer can come when the hand-in is already on its way with this number.
                    if !isThere, file.managedObjectContext != nil, file.id == fileID, !file.isUploading { file.id = nil }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { [viewContext] in
            if viewContext.hasChanges { try? viewContext.save() }
            completion()
        }
    }
}

/// Sends the work that stopped because the login had ended, when the person has logged in again.
public final class StoppedWorkSender {
    private let env: AppEnvironment

    public init(env: AppEnvironment) {
        self.env = env
    }

    /// Only for the account that is open now. Its work goes out with its own login.
    public func send() {
        guard let session = env.currentSession else { return }
        env.uploadManager.stoppedWork(of: session).forEach { send($0, of: session) }
    }

    private func send(_ work: StoppedWork, of session: LoginSession) {
        let request: GetAssignmentRequest
        switch work.context {
        case let .submission(courseID, assignmentID, _, _):
            request = .init(courseID: courseID, assignmentID: assignmentID, include: [.submission])
        case let .submissionComment(courseID, assignmentID, _, _):
            request = .init(courseID: courseID, assignmentID: assignmentID, include: [.submission])
        case .context:
            return
        }

        env.api.makeRequest(request) { [env] assignment, _, _ in
            // Without an answer the mark stays, and the next start of the account asks again.
            guard let assignment else { return }
            performUIUpdate {
                guard env.currentSession == session, env.uploadManager.claim(work, of: session) else { return }
                switch work.decision(for: assignment) {
                case .send: Self.send(work, assignment: assignment, env: env)
                case .hasArrived: env.uploadManager.forgetHandIn(work, of: session)
                case .keep(let reason): env.uploadManager.keep(work, of: session, reason: reason)
                }
            }
        }
    }

    private static func send(_ work: StoppedWork, assignment: APIAssignment, env: AppEnvironment) {
        guard case let .submissionComment(courseID, assignmentID, userID, attempt) = work.context else {
            return env.uploadManager.retry(batchID: work.batchID)
        }
        UploadFileComment(
            env: env,
            courseID: courseID,
            assignmentID: assignmentID,
            userID: userID,
            isGroup: assignment.grade_group_students_individually == false,
            batchID: work.batchID,
            attempt: attempt
        ).fetch { _, _ in }
    }
}
