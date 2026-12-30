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

/// Finds the hand-ins of the share sheet whose answer never came, and says so. Without this they look for ever as if they were on their way.
///
/// iOS gives an answer one time only. It is lost if the app ends in that moment, or if the database of the account does not open then. The app looks
/// when the account opens. The uploads of the app itself have the same in `UploadManager.findStoppedUploads`.
final class LostHandInFinder {

    struct Times {
        /// The share sheet can still work with a new hand-in, and nothing of that shows here. Late news is better than a wrong one.
        var youngestAge: TimeInterval = 60 * 60
        /// iOS can still have the answer, and gives it soon after the app has connected. And while the share sheet has the connection, iOS perhaps
        /// does not show the upload here. The share sheet saves the progress then, so the file changes in this time.
        var uploads: TimeInterval = 60
        /// The last request, with which the work is handed in, can take a minute.
        var lastRequest: TimeInterval = 70
        /// If a wait lasts so much longer, the app has slept. iOS wakes it with an answer then, and the timer can end before that one is saved.
        var longestDelay: TimeInterval = 5
    }

    private struct HandIn: Equatable {
        struct File: Equatable {
            let taskID: String
            let apiID: String?
            let bytesUploaded: Int
            let hasTarget: Bool
        }

        let id: NSManagedObjectID
        let courseID: String
        let assignmentID: String
        let files: [File]

        var isUploaded: Bool { files.allSatisfy { $0.apiID != nil } }
    }

    private let account: LoginSession
    private let context: NSManagedObjectContext
    private let api: API
    private let times: Times
    private let shareDate: (URL) -> Date?
    private let now: () -> Date
    private let localNotifications: LocalNotificationsInteractor

    /// - parameters:
    ///   - account: The open one.
    ///   - shareDate: Nil if the file is gone.
    ///   - now: The clock that goes on while the app sleeps.
    init(
        account: LoginSession,
        database: NSPersistentContainer,
        api: API,
        times: Times = .init(),
        shareDate: @escaping (URL) -> Date? = LostSharedCopies.shareDate,
        now: @escaping () -> Date = { Date() },
        localNotifications: LocalNotificationsInteractor = .init()
    ) {
        self.account = account
        self.context = database.newBackgroundContext()
        self.api = api
        self.times = times
        self.shareDate = shareDate
        self.now = now
        self.localNotifications = localNotifications
    }

    /// Also one that is too young for this class.
    var isAnythingOnItsWay: Bool { !handInsOnTheirWay(youngestAge: nil).isEmpty }

    /// - parameters:
    ///   - isOpen: False when the person has left the account.
    ///   - isBusy: True while the app hands in work whose upload has ended, or while iOS has more answers.
    ///   - findRunningUploads: Asks iOS for the names of the uploads that it still has. Nil if the app cannot know it.
    ///   - uploadsAreChecked: Called on the main thread. The connection to the uploads is not needed after that.
    func start(
        isOpen: @escaping () -> Bool,
        isBusy: @escaping () -> Bool,
        findRunningUploads: @escaping (_ completion: @escaping (Set<String>?) -> Void) -> Void,
        uploadsAreChecked: @escaping () -> Void
    ) {
        let onTheirWay = handInsOnTheirWay(youngestAge: times.youngestAge)
        let uploaded = onTheirWay.filter(\.isUploaded)
        let uploading = onTheirWay.filter { !$0.isUploaded }

        checkLastRequest(of: uploaded, isOpen: isOpen, isBusy: isBusy)
        guard !uploading.isEmpty else { return uploadsAreChecked() }
        wait(times.uploads, isOpen: isOpen, isBusy: isBusy, whenLeft: uploadsAreChecked) { [self] in
            findRunningUploads { running in
                DispatchQueue.main.async { [self] in
                    // Without an answer of iOS, the next opening asks again.
                    if let running, isOpen(), !isBusy() {
                        unchanged(uploading)
                            .filter { handIn in !handIn.files.contains { $0.apiID == nil && running.contains($0.taskID) } }
                            .forEach { end($0) }
                    }
                    uploadsAreChecked()
                }
            }
        }
    }

    private func wait(
        _ time: TimeInterval,
        isOpen: @escaping () -> Bool,
        isBusy: @escaping () -> Bool,
        whenLeft: @escaping () -> Void = {},
        then check: @escaping () -> Void
    ) {
        let start = now()
        DispatchQueue.main.asyncAfter(deadline: .now() + time) { [self] in
            guard isOpen() else { return whenLeft() }
            let hasSlept = now().timeIntervalSince(start) > time + times.longestDelay
            guard !isBusy(), !hasSlept else { return wait(time, isOpen: isOpen, isBusy: isBusy, whenLeft: whenLeft, then: check) }
            check()
        }
    }

    // MARK: - Database

    /// - parameters:
    ///   - youngestAge: Nil for all.
    private func handInsOnTheirWay(youngestAge: TimeInterval?) -> [HandIn] {
        context.performAndWait {
            context.forceRefreshAllObjects()
            // One that the person has put away is not here.
            let all: [FileSubmission] = context.fetch(NSPredicate(
                format: "%K == NO AND %K == nil AND %K == NO",
                #keyPath(FileSubmission.isSubmitted),
                #keyPath(FileSubmission.submissionError),
                #keyPath(FileSubmission.isHiddenOnDashboard)
            ))
            return all.filter { isOnItsWay($0, youngestAge: youngestAge) }.map { handIn in
                HandIn(
                    id: handIn.objectID,
                    courseID: handIn.courseID,
                    assignmentID: handIn.assignmentID,
                    files: handIn.files
                        .map { file in
                            HandIn.File(
                                taskID: file.objectID.uriRepresentation().absoluteString,
                                apiID: file.apiID,
                                bytesUploaded: file.bytesUploaded,
                                hasTarget: file.uploadTarget != nil
                            )
                        }
                        .sorted { $0.taskID < $1.taskID }
                )
            }
        }
    }

    private func isOnItsWay(_ handIn: FileSubmission, youngestAge: TimeInterval?) -> Bool {
        guard !handIn.files.isEmpty, handIn.files.allSatisfy({ $0.uploadError == nil }) else { return false }
        guard let youngestAge else { return true }
        let dates = handIn.files.compactMap { shareDate($0.localFileURL) }
        return dates.allSatisfy { Clock.now.timeIntervalSince($0) > youngestAge }
    }

    /// Whoever works with a hand-in changes it.
    private func unchanged(_ handIns: [HandIn]) -> [HandIn] {
        let onTheirWay = handInsOnTheirWay(youngestAge: times.youngestAge)
        return handIns.filter(onTheirWay.contains)
    }

    private func end(_ handIn: HandIn) {
        let error = String(localized: "There was an unexpected error. Please try again.", bundle: .core)
        let isSaved = change(handIn) { submission in
            if handIn.isUploaded {
                submission.submissionError = error
            } else {
                submission.files.filter { $0.apiID == nil }.forEach { $0.uploadError = error }
            }
        }
        guard isSaved else { return }
        localNotifications.sendFailedNotification(courseID: handIn.courseID, assignmentID: handIn.assignmentID, of: account)
    }

    private func change(_ handIn: HandIn, _ change: (FileSubmission) -> Void) -> Bool {
        context.performAndWait {
            guard let submission = try? context.existingObject(with: handIn.id) as? FileSubmission else { return false }
            change(submission)
            do {
                try context.saveAndNotify()
                return true
            } catch {
                context.rollback()
                return false
            }
        }
    }

    // MARK: - Server

    private func checkLastRequest(of handIns: [HandIn], isOpen: @escaping () -> Bool, isBusy: @escaping () -> Bool) {
        guard !handIns.isEmpty else { return }
        wait(times.lastRequest, isOpen: isOpen, isBusy: isBusy) { [self] in
            unchanged(handIns).forEach { askServer(about: $0, isOpen: isOpen, isBusy: isBusy) }
        }
    }

    /// All files are there, so the server can have taken the work too. The person must not hear that it is not handed in then: they would send it again.
    private func askServer(about handIn: HandIn, isOpen: @escaping () -> Bool, isBusy: @escaping () -> Bool) {
        let request = GetSubmissionRequest(context: .course(handIn.courseID), assignmentID: handIn.assignmentID, userID: account.userID)
        api.makeRequest(request) { [self] submission, response, _ in
            DispatchQueue.main.async { [self] in
                guard isOpen() else { return }
                // The app can have begun to hand it in during the question. The answer of the server is too old then.
                guard !isBusy() else { return checkLastRequest(of: [handIn], isOpen: isOpen, isBusy: isBusy) }
                guard unchanged([handIn]) == [handIn] else { return }
                guard let submission else {
                    // Without an answer, the next opening asks again.
                    if HandInAnswer(refusal: response) == .isMissing { end(handIn) }
                    return
                }
                guard let attempt = submission.attempt(withOneOf: handIn.files.compactMap(\.apiID)) else { return end(handIn) }
                didArrive(handIn, in: attempt)
            }
        }
    }

    private func didArrive(_ handIn: HandIn, in attempt: APISubmission) {
        var urls: [URL] = []
        var assignmentName: String?
        let isSaved = change(handIn) { submission in
            submission.isSubmitted = true
            urls = submission.files.map(\.localFileURL)
            assignmentName = submission.assignmentName
        }
        guard isSaved else { return }
        urls.forEach { try? FileManager.default.removeItem(at: $0) }
        guard let missingFiles = MissingFiles(answer: attempt, fileIDs: handIn.files.compactMap(\.apiID)) else { return }
        localNotifications.sendCompletedNotification(
            courseID: handIn.courseID,
            assignmentID: handIn.assignmentID,
            assignmentName: assignmentName,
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
