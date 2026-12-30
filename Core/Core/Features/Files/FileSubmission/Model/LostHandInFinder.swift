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
    private let localNotifications: LocalNotificationsInteractor

    /// - parameters:
    ///   - account: The open one.
    ///   - shareDate: Nil if the file is gone.
    init(
        account: LoginSession,
        database: NSPersistentContainer,
        api: API,
        times: Times = .init(),
        shareDate: @escaping (URL) -> Date? = LostSharedCopies.shareDate,
        localNotifications: LocalNotificationsInteractor = .init()
    ) {
        self.account = account
        self.context = database.newBackgroundContext()
        self.api = api
        self.times = times
        self.shareDate = shareDate
        self.localNotifications = localNotifications
    }

    /// - parameters:
    ///   - isOpen: False when the person has left the account.
    ///   - isWorking: True while the app hands in work whose upload has ended.
    ///   - findRunningUploads: Asks iOS for the names of the uploads that it still has.
    ///   - uploadsAreChecked: Called on the main thread. The connection to the uploads is not needed after that.
    func start(
        isOpen: @escaping () -> Bool,
        isWorking: @escaping () -> Bool,
        findRunningUploads: @escaping (_ completion: @escaping (Set<String>) -> Void) -> Void,
        uploadsAreChecked: @escaping () -> Void
    ) {
        let onTheirWay = handInsOnTheirWay()
        let uploaded = onTheirWay.filter(\.isUploaded)
        let uploading = onTheirWay.filter { !$0.isUploaded }

        if !uploaded.isEmpty {
            wait(times.lastRequest, isOpen: isOpen, isWorking: isWorking) { [self] in
                unchanged(uploaded).forEach { askServer(about: $0, isOpen: isOpen) }
            }
        }
        guard !uploading.isEmpty else { return uploadsAreChecked() }
        wait(times.uploads, isOpen: isOpen, isWorking: isWorking, whenLeft: uploadsAreChecked) { [self] in
            findRunningUploads { running in
                DispatchQueue.main.async { [self] in
                    if isOpen() {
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
        isWorking: @escaping () -> Bool,
        whenLeft: @escaping () -> Void = {},
        then check: @escaping () -> Void
    ) {
        DispatchQueue.main.asyncAfter(deadline: .now() + time) { [self] in
            guard isOpen() else { return whenLeft() }
            guard !isWorking() else { return wait(time, isOpen: isOpen, isWorking: isWorking, whenLeft: whenLeft, then: check) }
            check()
        }
    }

    // MARK: - Database

    private func handInsOnTheirWay() -> [HandIn] {
        context.performAndWait {
            context.forceRefreshAllObjects()
            // One that the person has put away is not here.
            let all: [FileSubmission] = context.fetch(NSPredicate(
                format: "%K == NO AND %K == nil AND %K == NO",
                #keyPath(FileSubmission.isSubmitted),
                #keyPath(FileSubmission.submissionError),
                #keyPath(FileSubmission.isHiddenOnDashboard)
            ))
            return all.filter(isOnItsWay).map { handIn in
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

    private func isOnItsWay(_ handIn: FileSubmission) -> Bool {
        guard !handIn.files.isEmpty, handIn.files.allSatisfy({ $0.uploadError == nil }) else { return false }
        let dates = handIn.files.compactMap { shareDate($0.localFileURL) }
        return dates.allSatisfy { Clock.now.timeIntervalSince($0) > times.youngestAge }
    }

    /// Whoever works with a hand-in changes it.
    private func unchanged(_ handIns: [HandIn]) -> [HandIn] {
        let now = handInsOnTheirWay()
        return handIns.filter(now.contains)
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

    /// All files are there, so the server can have taken the work too. The person must not hear that it is not handed in then.
    private func askServer(about handIn: HandIn, isOpen: @escaping () -> Bool) {
        let request = GetAssignmentRequest(courseID: handIn.courseID, assignmentID: handIn.assignmentID, include: [.submission])
        api.makeRequest(request) { [self] assignment, response, _ in
            DispatchQueue.main.async { [self] in
                guard isOpen(), unchanged([handIn]) == [handIn] else { return }
                guard let assignment else {
                    // Without an answer, the next opening asks again.
                    if HandInAnswer(refusal: response) == .isMissing { end(handIn) }
                    return
                }
                let arrived = Set(assignment.submission?.values.first?.attachments?.map(\.id.value) ?? [])
                guard arrived == Set(handIn.files.compactMap(\.apiID)) else { return end(handIn) }
                didArrive(handIn)
            }
        }
    }

    private func didArrive(_ handIn: HandIn) {
        var urls: [URL] = []
        let isSaved = change(handIn) { submission in
            submission.isSubmitted = true
            urls = submission.files.map(\.localFileURL)
        }
        if isSaved { urls.forEach { try? FileManager.default.removeItem(at: $0) } }
    }
}
