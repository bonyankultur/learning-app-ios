//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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

import Combine
import CombineSchedulers
import Foundation

public class ComposeMessageInteractorLive: ComposeMessageInteractor {
    // MARK: - Outputs
    public let attachments = CurrentValueSubject<[File], Never>([])
    public let didUploadFiles = PassthroughSubject<Result<Void, Error>, Never>()

    // MARK: - Private
    private let context: Context = .currentUser
    private var subscriptions = Set<AnyCancellable>()

    private let env: AppEnvironment
    private var uploadManager: UploadManager
    private let batchId: String
    private let uploadFolderPath: String?
    private let restrictForFolderPath: Bool

    private let publisherProvider: URLSessionDataTaskPublisherProvider
    private let scheduler: AnySchedulerOf<DispatchQueue>

    private let alreadyUploadedFiles = CurrentValueSubject<[File], Never>([])
    private lazy var fileStore = uploadManager.subscribe(batchID: batchId, eventHandler: {})

    public init(
        env: AppEnvironment,
        batchId: String,
        uploadFolderPath: String? = nil,
        restrictForFolderPath: Bool = false,
        uploadManager: UploadManager,
        scheduler: AnySchedulerOf<DispatchQueue> = .main,
        publisherProvider: URLSessionDataTaskPublisherProvider = URLSessionDataTaskPublisherProviderLive(isErrorPageRefused: true)
    ) {
        self.env = env
        self.uploadManager = uploadManager
        self.batchId = batchId
        self.uploadFolderPath = uploadFolderPath
        self.restrictForFolderPath = restrictForFolderPath
        self.scheduler = scheduler
        self.publisherProvider = publisherProvider
        uploadManager
            .didUploadFile
            .subscribe(didUploadFiles)
            .store(in: &subscriptions)
        fileStore.refresh()

        setupAttachmentListBinding()
    }

    @discardableResult
    public func addFile(url: URL) -> File? {
        do {
            let file = try uploadManager.add(url: url, batchID: batchId)
            fileStore.refresh()
            uploadFiles()
            return file
        } catch {
            // On any error, the file object will contaion the error message.
            // Use retry() function to retry.
        }
        return nil
    }

    /// The person sees the file at once, and the message waits for it. The server must first name the folder, and it can need a copy.
    public func addFile(file: File) {
        guard !isFromCanvas(file) else { return }
        alreadyUploadedFiles.send(alreadyUploadedFiles.value + [file])
        copyToMessageFolder(file)
    }

    public func retry(file: File) {
        guard file.uploadError != nil else { return }
        if isFromCanvas(file) { return copyToMessageFolder(file) }
        uploadManager.upload(file: file, to: .myFiles, folderPath: uploadFolderPath)
    }

    public func cancel() {
        attachments.value.forEach { file in
            removeFile(file: file)
            if !file.isUploaded {
                uploadManager.cancel(file: file)
            }
        }
    }

    public func removeFile(file: File) {
        if isFromCanvas(file) {
            forgetCopying(file)
            let newValues = alreadyUploadedFiles.value.filter { $0 != file }
            alreadyUploadedFiles.send(newValues)
        } else {
            file.taskID = "localProcess"
            deleteFile(file: file)
                .sink { [weak self] in
                    guard let self else { return }

                    uploadManager.viewContext.delete(file)
                    fileStore.refresh()
                }
                .store(in: &subscriptions)
        }
    }

    // MARK: - Inputs

    public func createConversation(parameters: MessageParameters) -> Future<URLResponse?, Error> {
        CreateConversation(
            subject: parameters.subject,
            body: parameters.body,
            recipientIDs: parameters.recipientIDs,
            canvasContextID: parameters.context?.canvasContextID,
            attachmentIDs: parameters.attachmentIDs,
            bulkMessage: parameters.bulkMessage,
            forwardedMessageIDs: parameters.includedMessages
        )
        .fetchWithFuture(environment: env)
    }

    public func addConversationMessage(parameters: MessageParameters) -> Future<URLResponse?, Error> {
        if let conversationID = parameters.conversationID {
            return AddMessage(
                conversationID: conversationID,
                attachmentIDs: parameters.attachmentIDs,
                body: parameters.body,
                recipientIDs: parameters.recipientIDs,
                includedMessages: parameters.includedMessages
            )
            .fetchWithFuture(environment: env)
        } else {
            return Future<URLResponse?, Error> { promise in
                promise(.failure(NSError.instructureError(String(localized: "Invalid conversation ID", bundle: .core))))
            }
        }
    }

    func outcomes(of attempts: [SendAttempt]) -> AnyPublisher<[SendAttempt.Outcome], Error> {
        attempts.publisher
            .setFailureType(to: Error.self)
            // One after the other, so that the outcomes have the order of the attempts.
            .flatMap(maxPublishers: .max(1)) { [weak self] attempt in
                self?.outcome(of: attempt) ?? Fail(error: NSError.internalError() as Error).eraseToAnyPublisher()
            }
            .collect()
            .eraseToAnyPublisher()
    }

    // MARK: Private helpers

    private func outcome(of attempt: SendAttempt) -> AnyPublisher<SendAttempt.Outcome, Error> {
        let userID = env.currentSession?.userID ?? ""

        if attempt.isAnswer, let conversationID = attempt.parameters.conversationID {
            return answer(to: GetConversationRequest(id: conversationID, include: []))
                .map { attempt.outcome(inAnswered: $0, userID: userID, serverClock: $1) }
                .eraseToAnyPublisher()
        }
        let limit = 100
        return answer(to: GetConversationsRequest(include: [], perPage: limit, scope: .sent, filter: nil))
            .flatMap { [weak self] conversations, serverClock -> AnyPublisher<SendAttempt.Outcome, Error> in
                guard let self else { return Fail(error: NSError.internalError() as Error).eraseToAnyPublisher() }
                let isComplete = attempt.isComplete(conversations, limit: limit, serverClock: serverClock)
                return attempt.candidates(in: conversations, userID: userID, serverClock: serverClock).publisher
                    .setFailureType(to: Error.self)
                    .flatMap(maxPublishers: .max(6)) { self.answer(to: GetConversationRequest(id: $0.id.value, include: [])) }
                    .map { conversation, _ in conversation }
                    .collect()
                    .map { attempt.outcome(inNew: $0, isComplete: isComplete, userID: userID, serverClock: serverClock) }
                    .eraseToAnyPublisher()
            }
            .eraseToAnyPublisher()
    }

    /// Not from the saved data, because the question is what the server has now.
    private func answer<Request: APIRequestable>(to request: Request) -> AnyPublisher<(Request.Response, serverClock: TimeInterval), Error> {
        let api = env.api
        return Deferred {
            Future<(Request.Response, serverClock: TimeInterval), Error> { promise in
                let start = Clock.now
                api.makeRequest(request) { value, response, error in
                    // The server has written its time somewhere between the question and now. After a slow answer that says too little.
                    let duration = Clock.now.timeIntervalSince(start)
                    guard let value, error == nil, let serverTime = response?.serverTime, duration < 8 else {
                        return promise(.failure(error ?? NSError.internalError()))
                    }
                    let middle = start.addingTimeInterval(duration / 2)
                    promise(.success((value, serverClock: serverTime.timeIntervalSince(middle))))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    private func setupAttachmentListBinding() {
        alreadyUploadedFiles
            .setFailureType(to: Error.self)
            .combineLatest(with: fileStore.allObjects.setFailureType(to: Error.self))
            .receive(on: scheduler)
            .sink(receiveCompletion: { _ in }, receiveValue: { [weak self] combinedFiles in
                self?.attachments.send(combinedFiles[0] + combinedFiles[1])
            })
            .store(in: &subscriptions)
    }

    private func uploadFiles() {
        fileStore.all.forEach { file in
            if !file.isUploaded {
                uploadManager.upload(file: file, to: .myFiles, folderPath: uploadFolderPath)
            }
        }
    }

    private func deleteFile(file: File) -> AnyPublisher<Void, Never> {
        guard let fileId = file.id else { return Just(()).eraseToAnyPublisher() }

        return ReactiveStore(useCase: DeleteFile(fileID: fileId), environment: env)
            .getEntities()
            .mapToVoid()
            .replaceError(with: ())
            .eraseToAnyPublisher()
    }

    // MARK: Files that the person already has in Canvas

    func isFromCanvas(_ file: File) -> Bool {
        alreadyUploadedFiles.value.contains(file)
    }

    /// A message can only have files of one folder in Canvas. Until the server has the copy there, the file is not ready to be sent.
    private func copyToMessageFolder(_ file: File) {
        guard let fileID = file.id else { return }
        let folderID = file.folderID
        let name = file.nameForCopy
        file.taskID = "localProcess"
        file.uploadError = nil
        showChange()

        getFolderByPath()
            .flatMap { [weak self] folder -> AnyPublisher<URL?, Error> in
                guard let self, restrictForFolderPath, folder == nil || folderID != folder?.id else {
                    return Just<URL?>(nil).setFailureType(to: Error.self).eraseToAnyPublisher()
                }
                return download(fileID: fileID, name: name).map { Optional($0) }.eraseToAnyPublisher()
            }
            .receive(on: scheduler)
            .sink(
                receiveCompletion: { [weak self] completion in
                    if case .failure = completion { self?.didFailToCopy(file) }
                },
                receiveValue: { [weak self] url in
                    // The upload has a copy of its own.
                    defer { if let url { Self.removeDownload(url) } }
                    // The person can have taken the file away in the meantime.
                    guard let self, isFromCanvas(file) else { return }
                    guard let url else {
                        forgetCopying(file)
                        return showChange()
                    }
                    guard addFile(url: url) != nil else { return didFailToCopy(file) }
                    removeFile(file: file)
                }
            )
            .store(in: &subscriptions)
    }

    private func didFailToCopy(_ file: File) {
        guard isFromCanvas(file) else { return }
        file.taskID = nil
        file.uploadError = String(localized: "Failed to upload", bundle: .core)
        showChange()
    }

    /// The file is the one of the person's own list, and that list must not show the state of this page.
    private func forgetCopying(_ file: File) {
        file.taskID = nil
        file.uploadError = nil
    }

    private func showChange() {
        alreadyUploadedFiles.send(alreadyUploadedFiles.value)
    }

    /// - returns: The file under its own name, in a folder that only this download has. See `removeDownload`.
    private func download(fileID: String, name: String) -> AnyPublisher<URL, Error> {
        ReactiveStore(useCase: GetFile(context: .currentUser, fileID: fileID), environment: env)
            .getEntities()
            .map { files in
                return (files.first?.url, files.first?.size ?? 0)
            }
            .receive(on: DispatchQueue.global())
            .flatMap { [weak self] (url: URL?, size: Int) -> AnyPublisher<(tempURL: URL, size: Int), Error> in
                if let url,
                   let self,
                   let session = self.env.currentSession,
                   let request = try? url.urlRequest(relativeTo: session.baseURL, accessToken: session.accessToken, actAsUserID: session.actAsUserID) {
                    return self.publisherProvider
                        .getPublisher(for: request)
                        .map { (tempURL: $0.tempURL, size: size) }
                        .eraseToAnyPublisher()
                } else {
                    return Fail(error: NSError.instructureError("Failed to duplicate file")).eraseToAnyPublisher()
                }
            }
            .tryMap { tempURL, size in
                // Without the right to the file, the answer can be the login page, and that one is no error. A size of 1 means that Canvas
                // has not given one.
                guard size <= 1 || tempURL.lookupFileSize() == size else {
                    try? FileManager.default.removeItem(at: tempURL)
                    throw NSError.internalError()
                }
                return try Self.moveToOwnFolder(tempURL, name: name)
            }
            .eraseToAnyPublisher()
    }

    /// Two files can have the same name, also those of two people on one phone. In one folder for all, the message got the older file.
    private static func moveToOwnFolder(_ tempURL: URL, name: String) throws -> URL {
        let url = URL.Directories.temporary
            .appendingPathComponent("message-file-" + UUID.string, isDirectory: true)
            .appendingPathComponent(name, isDirectory: false)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: tempURL, to: url)
            return url
        } catch {
            removeDownload(url)
            try? FileManager.default.removeItem(at: tempURL)
            throw error
        }
    }

    private static func removeDownload(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    /// - returns: Nil if the person has never had a file in a message. Canvas makes the folder at the first upload.
    private func getFolderByPath() -> AnyPublisher<Folder?, Error> {
        return ReactiveStore(
            useCase: GetFolderByPath(context: .currentUser, path: uploadFolderPath ?? ""),
            environment: env
        )
        .getEntities()
        .map { $0.first }
        .tryCatch { error -> AnyPublisher<Folder?, Error> in
            guard error.isNotFound else { throw error }
            return Just<Folder?>(nil).setFailureType(to: Error.self).eraseToAnyPublisher()
        }
        .eraseToAnyPublisher()
    }
}

private extension File {

    /// The name that the person knows. A name in Canvas can have no ending, and it can have a sign that is not possible in a path.
    var nameForCopy: String {
        let name = shownName.replacingOccurrences(of: "/", with: "_")
        let ending = (filename as NSString).pathExtension
        // "Report 1.5" has a point, but no ending.
        let hasEnding = ending.isEmpty || (name as NSString).pathExtension.lowercased() == ending.lowercased()
        return hasEnding ? name : "\(name).\(ending)"
    }
}
