//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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
import Combine
import UIKit

/// Errors most likely caused by our code.
enum FileUploaderError: Error {
    case urlNotFound
    case invalidTarget
    case fileNotFound
}

open class UploadManager: NSObject, URLSessionDelegate, URLSessionTaskDelegate, URLSessionDataDelegate {
    public static let AssignmentSubmittedNotification = NSNotification.Name(rawValue: "com.instructure.core.assignment-submitted")

    public static var shared: UploadManager {
        return AppEnvironment.shared.uploadManager
    }

    public let identifier: String
    public let sharedContainerIdentifier: String?
    var localNotifications: LocalNotificationsInteractor = LocalNotificationsInteractor()
    var process: ProcessManager = ProcessInfo.processInfo
    unowned let environment: AppEnvironment

    private var validSession: URLSession?
    /// One for all: if the system starts the app for an upload, a second manager takes the answers.
    private static let submissionsStatus = FileSubmissionsStatus()
    /// The batches of the comments that an `UploadFileComment` sends now. It lives only as long as the app.
    static let commentsInProgress = FileSubmissionsStatus()
    /// The `taskID` of a hand-in that is on its way while the system uploads no file of it: before the server has given the address, and
    /// after the last file, until the server has answered. The page shows the work as on its way then, and nobody can send it a second time.
    static let handInTaskID = "hand-in"
    private let submissionRetrialState = SubmissionRetrialState()

    /// Only for the queue of `context`
    private let uploadAnswers = UploadAnswers()
    public let didUploadFile = PassthroughSubject<Result<Void, Error>, Never>()
    var backgroundSession: URLSession {
        if let validSession = validSession {
            return validSession
        }
        let session = createSession()
        validSession = session
        return session
    }
    public var completionHandler: (() -> Void)?
    /// Asks the system which uploads it still has, also those of an app that was closed since. Tests give their own answer.
    lazy var findRunningUploads: (_ completion: @escaping (Set<String>) -> Void) -> Void = { [unowned self] completion in
        backgroundSession.getAllTasks { tasks in completion(Set(tasks.compactMap { $0.taskID })) }
    }

    open var database: NSPersistentContainer {
        return AppEnvironment.shared.globalDatabase
    }
    public var viewContext: NSManagedObjectContext {
        return database.viewContext
    }
    private lazy var context: NSManagedObjectContext = {
        let context = database.newBackgroundContext()
        context.mergePolicy = NSMergePolicy.overwrite
        return context
    }()
    private lazy var decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    private var subscriptions = Set<AnyCancellable>()

    public init(env: AppEnvironment, identifier: String, sharedContainerIdentifier: String? = nil) {
        self.identifier = identifier
        self.sharedContainerIdentifier = sharedContainerIdentifier
        self.environment = env
        super.init()
    }

    @discardableResult
    public func createSession() -> URLSession {
        let configuration = URLSessionConfiguration.background(withIdentifier: identifier)
        configuration.sharedContainerIdentifier = sharedContainerIdentifier
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    public func isUploading(completionHandler: @escaping (Bool) -> Void) {
        if let validSession = validSession {
            validSession.getAllTasks { tasks in
                let runningTaskCount = tasks
                    .filter { $0.state == .running }
                    .count
                completionHandler(runningTaskCount > 0)
            }
        } else {
            completionHandler(false)
        }
    }

    /// - parameters:
    ///   - uploadContext: The new one, if the person sends the work again.
    public func retry(batchID: String, to uploadContext: FileUploadContext? = nil) {
        context.performAndWait {
            // Another context can have taken the numbers away.
            context.refreshAllObjects()
            let files: [File] = context.fetch(filesPredicate(batchID: batchID))
            guard !isHandInOnItsWay(files) else { return }
            if let uploadContext { files.forEach { $0.context = uploadContext } }
            let nonCompletedFiles = files.filter { $0.id == nil }
            files.forEach { UnsentWorkFolder.shared.setStoppedByLogin(false, for: $0) }

            if nonCompletedFiles.isEmpty {
                // File upload was successful but submission failed, only submission should be retried.
                if let file = files.first, case let .submission(courseID, assignmentID, comment, attempt)? = file.context {
                    submit(file: file, courseID: courseID, assignmentID: assignmentID, comment: comment, attempt: attempt)
                }
            } else {
                if uploadContext != nil {
                    // `upload` clears only the files that it sends. An old error of another one would make the whole work look failed.
                    files.filter { $0.isUploaded }.forEach { $0.uploadError = nil }
                    try? context.save()
                }
                if case .submission? = uploadContext, let file = files.first {
                    SchoolTelemetry.handInStarted(file.handInKind, bytes: nonCompletedFiles.totalBytes)
                }
                for file in nonCompletedFiles {
                    guard let uploadContext = file.context else { continue }
                    upload(file: file, to: uploadContext)
                }
            }
        }
    }

    open func upload(batch batchID: String, to uploadContext: FileUploadContext, callback: (() -> Void)? = nil) {
        context.performAndWait {
            let files: [File] = context.fetch(filesPredicate(batchID: batchID))
            guard !isHandInOnItsWay(files) else {
                callback?()
                return
            }
            if case .submission = uploadContext, let file = files.first {
                SchoolTelemetry.handInStarted(file.handInKind, bytes: files.totalBytes)
            }
            for file in files {
                upload(file: file, to: uploadContext, callback: callback)
            }
        }
    }

    /// Each upload gives a file a new number, so the numbers can not tell that the server gets the same work twice.
    private func isHandInOnItsWay(_ files: [File]) -> Bool {
        files.contains { file in
            guard case .submission? = file.context else { return false }
            return file.isUploading
        }
    }

    open func upload(url: URL, batchID: String, to uploadContext: FileUploadContext, folderPath: String? = nil, callback: (() -> Void)? = nil) {
        context.performAndWait {
            guard let file = try? add(url: url, batchID: batchID) else { return }
            upload(file: file, to: uploadContext, folderPath: folderPath, callback: callback)
        }
    }

    /**
     - parameters:
        - baseURL: If we upload to a context that is on a different domain we should use that domain instead of the one the user is logged in to. This property overrides the baseURL used in the shared API instance.
     */
    open func upload(file: File,
                     to uploadContext: FileUploadContext,
                     folderPath: String? = nil,
                     baseURL: URL? = nil,
                     callback: (() -> Void)? = nil) {
        Logger.shared.log()
        let objectID = file.objectID
        context.performAndWait {
            guard let file = savedFile(objectID), let url = file.localFileURL else {
                callback?()
                return
            }
            do {
                file.context = uploadContext
                if let session = environment.currentSession {
                    file.user = File.User(session: session)
                }
                file.uploadError = nil
                UnsentWorkFolder.shared.setStoppedByLogin(false, for: file)
                file.id = nil
                file.bytesSent = 0
                if case .submission = uploadContext { file.taskID = Self.handInTaskID }
                try context.save()
                Analytics.shared.logEvent("submit_fileupload_info", parameters: ["size": file.size])
                requestFileUpload(fileURL: url,
                                  uploadContext: uploadContext,
                                  fileSize: file.size,
                                  fileObjectID: objectID,
                                  folderPath: folderPath,
                                  baseURL: baseURL,
                                  callback: callback)
            } catch {
                didUploadFile.send(.failure(error))
                complete(file: file, error: error)
                callback?()
            }
        }
    }

    private func requestFileUpload(fileURL url: URL,
                                   uploadContext: FileUploadContext,
                                   fileSize: Int,
                                   fileObjectID: NSManagedObjectID,
                                   folderPath: String? = nil,
                                   baseURL: URL? = nil,
                                   callback: (() -> Void)? = nil) {
        let body = PostFileUploadTargetRequest.Body(name: url.lastPathComponent, on_duplicate: .rename, parent_folder_path: folderPath, size: fileSize)
        let request = PostFileUploadTargetRequest(context: uploadContext, body: body)

        let api: API = {
            if let baseURL {
                return API(environment.currentSession,
                           baseURL: baseURL)
            } else {
                return environment.api
            }
        }()
        let shouldAddNoVerifierQuery = environment.app != .horizon
        api.makeRequest(request) { [didUploadFile] response, urlResponse, error in
            self.context.performAndWait {
                defer { callback?() }
                guard let file = self.savedFile(fileObjectID) else { return }
                // The person can have stopped the hand-in before the server gave the address.
                if case .submission = uploadContext, file.taskID != Self.handInTaskID { return }
                guard let target = response, error == nil else {
                    UnsentWorkFolder.shared.setStoppedByLogin(api.refreshTokenInteractor.isStoppedByLogin(urlResponse), for: file)
                    return self.complete(file: file, error: error, step: .uploadAddress)
                }
                do {
                    file.size = url.lookupFileSize()
                    let request = PostFileUploadRequest(fileURL: url, target: target, shouldAddNoVerifierQuery: shouldAddNoVerifierQuery)
                    let api = API(baseURL: target.upload_url, urlSession: self.backgroundSession)
                    var task = try api.uploadTask(request)
                    file.taskID = UUID.string
                    task.taskID = file.taskID
                    try self.context.save()
                    task.resume()
                } catch let error {
                    didUploadFile.send(.failure(error))
                    self.complete(file: file, error: error)
                }
            }
        }
    }

    // MARK: - URLSession Delegates For Binary Upload

    public func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        Logger.shared.log()
        context.performAndWait {
            guard let file = self.file(taskID: task.taskID) else { return }
            file.bytesSent = Int(totalBytesSent)
            file.size = Int(totalBytesExpectedToSend)
            try? context.save()
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        Logger.shared.log()
        didComplete(task, response: task.response, error: error)
    }

    func didComplete(_ task: URLSessionTask, response: URLResponse?, error: Error?) {
        self.context.performAndWait {
            // Before all else, so that nothing stays of an upload that the person has stopped.
            let answers = self.uploadAnswers.take(taskID: task.taskID)
            guard let file = self.file(taskID: task.taskID) else { return }
            // The answer comes first. With the number of the file, the server has it, also if the connection broke after that.
            let fault = answers.isEmpty ? nil : self.save(answers, to: file)
            let hasArrived = !answers.isEmpty && fault == nil
            var error: Error? = hasArrived ? nil : error ?? NSError.refusedUpload(response) ?? fault
            // Without the number of the file, nobody can hand it in or send it.
            if error == nil, file.id == nil, response is HTTPURLResponse {
                error = NSError.internalError()
            }
            if let error { SchoolTelemetry.requestFailed(task, error: error) }
            if error == nil, case let .submission(courseID, assignmentID, comment, attempt)? = file.context {
                self.submit(file: file, courseID: courseID, assignmentID: assignmentID, comment: comment, attempt: attempt)
                return
            }
            self.complete(file: file, error: error)
        }
    }

    /// - parameters:
    ///   - answers: The same answer, put together in different ways. The first one that can be read counts.
    /// - returns: The fault if none can be read.
    private func save(_ answers: [Data], to file: File) -> Error? {
        var fault: Error?
        for answer in answers {
            do {
                let response = try decoder.decode(APIFile.self, from: answer)
                File.save(response, to: file, in: context)
                try context.save()
                return nil
            } catch {
                fault = error
            }
        }
        return fault
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        Logger.shared.log()
        didReceive(data, from: dataTask, response: dataTask.response)
    }

    func didReceive(_ data: Data, from dataTask: URLSessionDataTask, response: URLResponse?) {
        self.context.performAndWait {
            guard self.file(taskID: dataTask.taskID) != nil, NSError.refusedUpload(response) == nil else { return }
            self.uploadAnswers.add(data, taskID: dataTask.taskID)
        }
    }

    public func urlSession(_ session: URLSession, didBecomeInvalidWithError error: Error?) {
        Logger.shared.log()
        if validSession === session { validSession = nil }
    }

    // MARK: -

    open func cancel(file: File) {
        Logger.shared.log()
        let objectID = file.objectID
        context.performAndWait {
            guard let file = try? context.existingObject(with: objectID) as? File else { return }
            guard !isServerTakingHandIn(of: [file]) else { return }
            let taskID = file.taskID
            let user = file.user
            backgroundSession.getAllTasks { tasks in
                tasks.first { $0.taskID == taskID }?.cancel()
            }
            if let url = file.localFileURL { try? UnsentWorkFolder.shared.remove(url) }
            context.delete(file)
            try? context.save()
            if let user { removeNoticeIfAllHasArrived(of: user) }
        }
    }

    open func cancel(batchID: String) {
        guard let session = environment.currentSession else { return }
        cancel(batchID: batchID, of: File.User(session: session))
    }

    /// Cancels the work that this file is a part of. The person of the file counts: the nightly download changes the account for some time,
    /// and a page can be open then.
    public func cancel(workOf file: File) {
        guard let batchID = file.batchID, let user = file.user else { return }
        cancel(batchID: batchID, of: user)
    }

    /// Stops the upload of the work that this file is a part of, and keeps all its files, so that the person can send it later. It does
    /// nothing if the server gets the hand-in already, as the work arrives then.
    public func stop(workOf file: File) {
        guard let batchID = file.batchID, let user = file.user else { return }
        Logger.shared.log()
        context.performAndWait {
            let files: [File] = context.fetch(predicate(user: user, batchID: batchID))
            guard files.containsUploading, !isServerTakingHandIn(of: files) else { return }
            let taskIDs = Set(files.compactMap { $0.taskID })
            for file in files {
                // Without its task, no late answer finds the file any more.
                file.taskID = nil
                file.uploadError = KeptReason.stoppedByPerson.text
                UnsentWorkFolder.shared.setStoppedByLogin(false, for: file)
            }
            try? context.save()
            backgroundSession.getAllTasks { tasks in
                tasks.filter { $0.taskID.map(taskIDs.contains) == true }.forEach { $0.cancel() }
            }
        }
    }

    /// False while the nightly download works for another account.
    public func isOfOpenAccount(_ file: File) -> Bool {
        guard let session = environment.currentSession, let user = file.user else { return false }
        return user == session
    }

    /// Deletes the files that no new try can hand in. The others wait then like files that the person has just chosen, so another one can
    /// come to them. They keep their numbers, so that the next try does not upload them again.
    func deleteFilesToReplace(in files: [File]) {
        let filesToReplace = files.filter { $0.mustBeReplaced }
        guard !filesToReplace.isEmpty else { return }
        viewContext.performAndWait {
            for file in files where !file.mustBeReplaced {
                file.uploadError = nil
                if file.isUploaded { file.context = nil }
            }
            try? viewContext.save()
        }
        filesToReplace.forEach { cancel(file: $0) }
    }

    /// Deletes one file of a failed hand-in. If it was the last fault, the others wait for another file. If not, the page still shows what
    /// is wrong with them.
    func delete(_ file: File, fromFailedHandIn files: [File]) {
        let others = files.filter { $0 != file }
        viewContext.performAndWait {
            if file.mustBeReplaced, others.allSatisfy(\.canBeSentAgain) { others.forEach { $0.uploadError = nil } }
            if !others.containsError {
                for file in others where file.isUploaded { file.context = nil }
            }
            if viewContext.hasChanges { try? viewContext.save() }
        }
        cancel(file: file)
    }

    private func cancel(batchID: String, of user: File.User) {
        Logger.shared.log()
        context.performAndWait {
            let files: [File] = context.fetch(predicate(user: user, batchID: batchID))
            guard !isServerTakingHandIn(of: files) else { return }
            let taskIDs = files.map { $0.taskID }
            backgroundSession.getAllTasks { tasks in
                for task in tasks where taskIDs.contains(task.taskID) {
                    task.cancel()
                }
            }
            files.compactMap { $0.localFileURL }.forEach { try? UnsentWorkFolder.shared.remove($0) }
            context.delete(files)
            try? context.save()
        }
        removeNoticeIfAllHasArrived(of: user)
    }

    /// The work arrives then, also if its files are gone from the phone. So it can not be deleted any more.
    private func isServerTakingHandIn(of files: [File]) -> Bool {
        Self.submissionsStatus.isUploadInProgress(fileIDs: files.compactMap { $0.id })
    }

    /**
     File submissions happen in two phases. The first one is that the app uploads the file binary to a file server and receives a file id in exchange. The second step is that the app uploads this file id as a submission to the assignment.
     If the app is killed before the result of the second step is received then we'll have dangling file references in the DB. This method searches for such files and compares their ids to the ones we received from the API in the assignment. In case of a mismatch we communicate an error but in case the ids are identical we just delete our dangling files.
     */
    public func cleanupDanglingFiles(assignment: Assignment) {
        let assignmentFiles: [File] = viewContext.fetch(filesPredicate(batchID: "assignment-\(assignment.id)"), sortDescriptors: nil)
        if Self.submissionsStatus.isUploadInProgress(fileIDs: assignmentFiles.compactMap { $0.id }) { return }

        let submittedFileIDsOnAPI = Set(assignment.submission?.attachments?.compactMap { $0.id } ?? [])

        // Also after an error: the server can have taken the work, and only its answer did not come.
        if !assignmentFiles.isEmpty, assignmentFiles.isAllUploaded, Set(assignmentFiles.compactMap { $0.id }) == submittedFileIDsOnAPI {
            let user = assignmentFiles.first?.user
            for localFileURL in assignmentFiles.compactMap({ $0.localFileURL }) {
                try? UnsentWorkFolder.shared.remove(localFileURL)
            }
            viewContext.delete(assignmentFiles)
            try? viewContext.save()
            if let user { removeNoticeIfAllHasArrived(of: user) }
            return
        }

        // One file can be ready while another one is still on its way.
        guard !assignmentFiles.containsUploading, !assignmentFiles.contains(where: { $0.waitsForAnotherFile }) else { return }
        removeOldReasons(from: assignmentFiles, of: assignment)
        // The hand-in only goes out with all files. If one of them has failed, the others are ready, and they are not a fault.
        guard assignmentFiles.isAllUploaded else { return }
        let successfullyUploadedFiles = assignmentFiles.filter { $0.uploadError == nil }
        guard !successfullyUploadedFiles.isEmpty else { return }

        viewContext.performAndWait {
            if let file = successfullyUploadedFiles.first {
                SchoolTelemetry.handInFailed(file.handInKind, step: .confirmation, error: nil, bytes: successfullyUploadedFiles.totalBytes)
            }
            // They keep their numbers. The next try asks the server if it still has them.
            for file in successfullyUploadedFiles {
                file.uploadError = file.handInFailureText
            }
        }
        try? viewContext.save()
    }

    /// The teacher can give more time or more attempts later, or take more kinds of files. Then the person must be able to send the same work again, and not have to
    /// delete it first.
    private func removeOldReasons(from files: [File], of assignment: Assignment) {
        var oldReasons: [KeptReason] = []
        if assignment.isOpenForSubmissions() { oldReasons.append(.closedAssignment) }
        if assignment.hasAttemptsLeft { oldReasons.append(.noAttemptsLeft) }
        for file in files {
            guard let reason = KeptReason(uploadError: file.uploadError) else { continue }
            if oldReasons.contains(reason) {
                file.uploadError = file.isUploaded ? file.handInFailureText : file.failureText(at: .fileUpload)
            } else if reason == .wrongKindOfFile, assignment.takesKind(of: file) {
                // The server has never got this file.
                file.uploadError = file.failureText(at: .fileUpload)
            }
        }
        if viewContext.hasChanges { try? viewContext.save() }
    }

    /// If a person closes the app by force, the system stops its uploads. Without this, such a work would look like it is on its way for
    /// ever. Call it at the start.
    ///
    /// The system can still have news about an upload that has ended, and tells it soon after the session is there. So only a file that has
    /// not moved after the delay counts as stopped.
    public func findStoppedUploads(delay: TimeInterval = 10) {
        let waiting = workInUpload()
        guard !waiting.isEmpty else { return }

        findRunningUploads { [weak self] running in
            let candidates = waiting.subtracting(running)
            guard !candidates.isEmpty else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                self?.endUploads(taskIDs: candidates)
            }
        }
    }

    /// The files of messages are not here: a draft has its own copies and uploads them again when it opens.
    private func workInUpload() -> Set<String> {
        context.performAndWait {
            let files: [File] = context.fetch(NSPredicate(
                format: "%K != nil AND %K != %@",
                #keyPath(File.taskID),
                #keyPath(File.taskID), Self.handInTaskID
            ))
            return Set(files.filter { isHandInOnItsWay([$0]) || $0.isPartOfComment }.compactMap { $0.taskID })
        }
    }

    private func endUploads(taskIDs: Set<String>) {
        context.performAndWait {
            for taskID in taskIDs {
                guard let file = self.file(taskID: taskID) else { continue }
                let message = String(localized: "There was an unexpected error. Please try again.", bundle: .core)
                complete(file: file, error: NSError.instructureError(message))
            }
        }
    }

    /**
     If `file` received in parameter has any `batchID` associated, then this method also submits all files sharing the same `batchID`.
     */
    private func submit(file: File, courseID: String, assignmentID: String, comment: String?, attempt: Int?) {
        Logger.shared.log()
        guard let user = file.user else { return }
        var files = [file]
        if let batchID = file.batchID {
            files = context.fetch(predicate(user: user, batchID: batchID))
        }
        guard files.allSatisfy({ $0.isUploaded }) else {
            // This upload is over. If another file fails, the work must not look like it is on its way because of this one.
            file.taskID = nil
            try? context.save()
            return
        }

        let fileIDs = files.compactMap { $0.id }
        let objectIDs = files.map { $0.objectID }
        for file in files {
            file.taskID = Self.handInTaskID
            file.uploadError = nil
        }
        try? context.save()
        Self.submissionsStatus.addTasks(fileIDs: fileIDs)

        announceFileUploadStatus(files: files) { [weak self] in
            guard let self else { return }

            // Another person can have logged in since the start, and the work must not go out in their name.
            guard let api = self.api(of: user) else {
                Self.submissionsStatus.removeTasks(fileIDs: fileIDs)
                return self.failAfterLogout(files: files, submittedFile: file)
            }

            let kind = file.handInKind
            let bytes = files.totalBytes
            let submission = CreateSubmissionRequest.Body.Submission(text_comment: comment, group_comment: nil, submission_type: .online_upload, file_ids: fileIDs)
            let requestable = CreateSubmissionRequest(context: .course(courseID), assignmentID: assignmentID, body: .init(submission: submission))
            var task: APITask?
            // This is to make the background task wait until we receive the submission response from the API.
            let semaphore = DispatchSemaphore(value: 0)
            let objectID = file.objectID
            process.performExpiringActivity(reason: "submit assignment") { [weak self] expired in
                guard let self else { return }

                // The system calls this a second time when the time is over. The cancelled request then releases the first call.
                if expired, let task {
                    return task.cancel()
                }
                self.submissionRetrialState.validate(for: requestable)
                task = api.makeRequest(requestable) { [weak self] response, urlResponse, error in
                    guard let self else {
                        semaphore.signal()
                        return
                    }

                    UIAccessibility
                        .announceSubmission(
                            isSuccessful: response != nil && error == nil,
                            maxAttempts: 5
                        )
                        .sink { [weak self] in
                            guard let self else {
                                semaphore.signal()
                                return
                            }

                            self.context.performAndWait {
                                defer {
                                    Self.submissionsStatus.removeTasks(fileIDs: fileIDs)
                                    semaphore.signal()
                                }
                                guard let file = self.savedFile(objectID) else { return }
                                guard let submission = response, error == nil else {
                                    let isStopped = api.refreshTokenInteractor.isStoppedByLogin(urlResponse)
                                    UnsentWorkFolder.shared.setStoppedByLogin(isStopped, for: file)
                                    Analytics.shared.logSubmission(
                                        .phase(.failed, .fileUpload, attempt),
                                        additionalParams: self.submissionRetrialState.params()
                                            .merging([.error: error?.localizedDescription ?? "unknown"], uniquingKeysWith: { $1 })
                                    )
                                    // This saves the other files too.
                                    objectIDs.compactMap { self.savedFile($0) }.forEach { $0.taskID = nil }
                                    self.complete(file: file, error: error, step: .submission)
                                    self.submissionRetrialState.report(.failed)
                                    return
                                }
                                if self.keepIfFilesAreMissing(objectIDs, in: submission) { return }
                                self.didUploadFile.send(.success)
                                SchoolTelemetry.handInDone(kind, bytes: bytes)
                                self.tellOpenPages(about: submission, assignmentID: assignmentID, of: user)
                                if let batchID = file.batchID {
                                    self.delete(user: user, batchID: batchID, in: self.context)
                                }
                                self.removeNoticeIfAllHasArrived(of: user)

                                Analytics.shared.logSubmission(
                                    .phase(.succeeded, .fileUpload, attempt),
                                    additionalParams: self.submissionRetrialState.params()
                                )

                                self.submissionRetrialState.report(.succeeded)
                                self.localNotifications.sendCompletedNotification(
                                    courseID: courseID,
                                    assignmentID: assignmentID,
                                    assignmentName: self.assignmentName(id: assignmentID),
                                    of: self.account(of: user)
                                )
                            }
                        }
                        .store(in: &subscriptions)
                }
                // An `API` that nobody holds does not renew an old login.
                withExtendedLifetime(api) { semaphore.wait() }
            }
        }
    }

    /// The pages belong to the person on the screen, so they hear only about this person's own work.
    func tellOpenPages(about submission: APISubmission, assignmentID: String, of user: File.User) {
        guard let session = environment.currentSession, user == session else { return }
        NotificationCenter.default.post(
            name: UploadManager.AssignmentSubmittedNotification,
            object: nil,
            userInfo: ["assignmentID": assignmentID, "submission": submission]
        )
        NotificationCenter.default.post(name: .moduleItemRequirementCompleted, object: nil)
        if submission.late != true {
            NotificationCenter.default.post(name: .celebrateSubmission, object: nil, userInfo: [
                "assignmentID": assignmentID
            ])
        }
    }

    /// - returns: True if the server has left out a file. The next try must hand in all files as a new attempt, or the teacher sees two
    ///   halves. Without their numbers, all go out again.
    private func keepIfFilesAreMissing(_ fileIDs: [NSManagedObjectID], in answer: APISubmission) -> Bool {
        let files = fileIDs.compactMap(savedFile)
        guard let missingFiles = MissingFiles(answer: answer, files: files), let user = files.first?.user,
              case let .submission(courseID, assignmentID, _, attempt)? = files.first?.context
        else { return false }

        Logger.shared.error("The server has taken \(missingFiles.arrived) of \(missingFiles.sent) files.")
        if let file = files.first { SchoolTelemetry.handInFailed(file.handInKind, step: .confirmation, error: nil, bytes: files.totalBytes) }
        Analytics.shared.logSubmission(.phase(.failed, .fileUpload, attempt), additionalParams: submissionRetrialState.params())
        submissionRetrialState.report(.failed)
        for file in files {
            file.id = nil
            file.taskID = nil
            file.uploadError = missingFiles.uploadError
        }
        try? context.save()
        if let session = environment.currentSession, user == session {
            NotificationCenter.default.post(name: .moduleItemRequirementCompleted, object: nil)
        }
        removeNoticeIfAllHasArrived(of: user)
        localNotifications.sendCompletedNotification(
            courseID: courseID,
            assignmentID: assignmentID,
            assignmentName: assignmentName(id: assignmentID),
            missingFiles: missingFiles,
            of: account(of: user)
        )
        return true
    }

    /// The person finds the fault at the assignment after the next login, and can hand in the same files again.
    private func failAfterLogout(files: [File], submittedFile: File) {
        let error = NSError.instructureError(KeptReason.loggedOut.text)
        let isSaved = context.performAndWait {
            let files = files.filter { savedFile($0.objectID) != nil }
            for file in files {
                file.uploadError = error.localizedDescription
                file.taskID = nil
            }
            return files.contains(submittedFile)
        }
        guard isSaved else { return }
        // This saves the other files too, and sends one notice for all of them.
        complete(file: submittedFile, error: error, step: .submission)
    }

    /// The server has this work already.
    func forgetHandIn(_ work: StoppedWork, of session: LoginSession) {
        delete(user: File.User(session: session), batchID: work.batchID, in: context)
        removeNoticeIfAllHasArrived(of: File.User(session: session))
    }

    // MARK: - Notice of a failed hand-in

    /// The name is only known if the account is still on the phone.
    private func account(of user: File.User) -> LoginSession {
        LoginSession.sessions.first { user == $0 }
            ?? environment.currentSession.flatMap { user == $0 ? $0 : nil }
            // A child's view that is closed is not saved any more. Its work belongs to the parent, who can open the view again.
            ?? LoginSession.sessions.first { user.belongs(to: $0) }
            ?? LoginSession(baseURL: user.baseURL, masquerader: user.masquerader, userID: user.id, userName: "")
    }

    func removeNoticeIfAllHasArrived(of user: File.User) {
        let owner = account(of: user)
        let hasFailedHandIn = context.performAndWait {
            let files: [File] = context.fetch(NSPredicate(format: "%K != nil", #keyPath(File.uploadError)))
            return files.contains { file in
                // Work with a missing file is handed in all the same.
                guard let fileUser = file.user, case .submission? = file.context, file.missingFiles == nil else { return false }
                return account(of: fileUser) == owner
            }
        }
        if !hasFailedHandIn { localNotifications.removeFailedNotification(of: owner) }
    }

    private func announceFileUploadStatus(
        files: [File],
        completion: @escaping () -> Void
    ) {
        Just(files)
            .map { $0.uploadCompletionAnnouncement }
            .flatMap { announcement in
               UIAccessibility.announcePersistently(announcement)
            }
            .sink(
                receiveCompletion: { _ in completion() },
                receiveValue: {}
            )
            .store(in: &subscriptions)
    }

    public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Logger.shared.log()
        session.finishTasksAndInvalidate()
        // Such a session takes no new task, so the next upload needs another one.
        if validSession === session { validSession = nil }
        completionHandler?()
    }

    /// Asks the database. This context still knows a file that a logout has deleted since, and would write it again.
    private func savedFile(_ id: NSManagedObjectID) -> File? {
        let files: [File] = context.fetch(NSPredicate(format: "SELF == %@", id))
        return files.first
    }

    func file(taskID: String?) -> File? {
        guard let taskID = taskID else { return nil }
        var file: File?
        context.performAndWait {
            let predicate = NSPredicate(format: "%K == %@", #keyPath(File.taskID), taskID)
            let files: [File] = context.fetch(predicate)
            file = files.first
        }
        return file
    }

    /// Files are in the database of all accounts, and assignments in the one of this account. Nil if the system has started the app only for the upload.
    private func assignmentName(id: String) -> String? {
        let context = environment.database.newBackgroundContext()
        return context.performAndWait {
            let assignment: Assignment? = context.first(where: (\Assignment.id).string, equals: id)
            return assignment?.name
        }
    }

    public func complete(file: File, error: Error?, step: TelemetryScrubber.Step = .fileUpload) {
        Logger.shared.log()
        if let error = error {
            Logger.shared.error(error)
            Analytics.shared.logEvent("fileupload_failed", parameters: [
                "error": error.localizedDescription
            ])
        }
        context.performAndWait {
            if let error {
                if case .submission? = file.context {
                    SchoolTelemetry.handInFailed(file.handInKind, step: step, error: error, bytes: file.size)
                } else {
                    SchoolTelemetry.uploadFailed(step: step, error: error)
                }
            }
            file.uploadError = error.map { reason(for: $0, step: step, of: file)?.text ?? $0.textForPerson ?? file.failureText(at: step) }
            file.taskID = nil
            // The copy of a comment's file stays until the server has named the file in the comment.
            if error == nil, !file.isPartOfComment, let url = file.localFileURL, (try? UnsentWorkFolder.shared.remove(url)) == nil {
                // Without the address, nobody finds the record beside the file any more, and a new database would show the work as failed.
                UnsentWorkFolder.shared.removeRecord(of: file)
                file.localFileURL = nil
            }
            try? context.save()
            if let error, KeptReason(uploadError: file.uploadError) == nil {
                let text = file.uploadError
                let fileID = file.objectID
                askForAssignment(of: file, refusedWith: error, at: step) { [weak self] in
                    self?.context.performAndWait {
                        // The person can have started another try in the meantime, or taken the file away.
                        guard let self, let file = self.savedFile(fileID), file.uploadError == text,
                              let reason = self.reason(for: error, step: step, of: file)
                        else { return }
                        file.uploadError = reason.text
                        try? self.context.save()
                    }
                }
            }
            if let error {
                didUploadFile.send(.failure(error))
                if case let .submission(courseID, assignmentID, _, _)? = file.context {
                    localNotifications.sendFailedNotification(
                        courseID: courseID,
                        assignmentID: assignmentID,
                        of: file.user.map(account)
                    )
                } else {
                    localNotifications.sendFailedNotification()
                }
            }
            if file.isPartOfComment, let batchID = file.batchID { keepCommentWithoutSender(batchID: batchID) }
        }
    }

    /// The system goes on with the upload after the app was closed, but then nobody sends the comment. So its page must show it.
    private func keepCommentWithoutSender(batchID: String) {
        guard !Self.commentsInProgress.isUploadInProgress(fileIDs: [batchID]) else { return }
        let files: [File] = context.fetch(predicate(userPredicate: .all, batchID: batchID))
        guard !files.containsUploading else { return }
        markCommentAsUnsent(
            batchID: batchID,
            error: files.compactMap(\.uploadError).first.map { NSError.instructureError($0) },
            isStoppedByLogin: isStoppedByLogin(batchID: batchID)
        )
        // Another context has changed them.
        context.refreshAllObjects()
        // From now on, the page shows the row with the button to try again, and no longer that the comment is being sent.
        SubmissionComment.removeLeftOver(env: environment)
    }
}

extension [File] {

    internal var uploadCompletionAnnouncement: String {
        let uploadedFilesCount = uploadedFilesCount
        let failedFilesCount = failedFilesCount

        var message = ""

        if uploadedFilesCount > 0 {
            let format = String(localized: "d_files_uploaded_successfully", bundle: .core)
            message += String(format: format, uploadedFilesCount)
        }
        if failedFilesCount > 0 {
            if message.isNotEmpty {
                message += " "
            }
            let format = String(localized: "d_files_failed_to_upload", bundle: .core)
            message += String(format: format, failedFilesCount)
        }
        return message
    }
}

extension File {

    var handInKind: TelemetryScrubber.HandInKind {
        .init(fileExtension: localFileURL?.pathExtension ?? (filename as NSString).pathExtension)
    }
}

private extension [File] {

    var totalBytes: Int {
        reduce(0) { $0 + $1.size }
    }
}
