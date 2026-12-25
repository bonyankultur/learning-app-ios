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

#if DEBUG

import Combine
import CombineExt
import Foundation

public class ComposeMessageInteractorPreview: ComposeMessageInteractor {
    public var attachments = CurrentValueSubject<[File], Never>([])
    public var conversationAttachmentsFolder = CurrentValueSubject<[Folder], Never>([])
    public var didUploadFiles = PassthroughSubject<Result<Void, any Error>, Never>()
    var didAnswer: ((APIConversation, MessageParameters) -> Void)?

    private var addFileWithURLCalled = false
    private var addFileWithFileCalled = false
    private var retryCalled = false
    private var cancelCalled = false
    private var removeFileCalled = false

    public init() {}

    public func addFile(url: URL) -> File? {
        addFileWithURLCalled = true
        return nil
    }

    public func addFile(file: File) {
        addFileWithFileCalled = true
    }

    public func retry(file: File, copy: URL?) {
        retryCalled = true
    }

    public func cancel() {
        cancelCalled = true
    }

    public func removeFile(file: File) {
        removeFileCalled = true
    }

    public func getOnlineFileURL(fileId: String) -> AnyPublisher<URL?, any Error> {
        return Just(nil).setFailureType(to: Error.self).eraseToAnyPublisher()
    }

    public func createConversation(parameters: MessageParameters) -> Future<URLResponse?, Error> {
        Future<URLResponse?, Error> { promise in
            promise(.success(nil))
        }
    }

    public func addConversationMessage(parameters: MessageParameters) -> Future<URLResponse?, Error> {
        Future<URLResponse?, Error> { promise in
            promise(.success(nil))
        }
    }

    func restore(_ attachment: MessageDraft.Attachment, copy: URL?) -> File? { nil }

    func isFromCanvas(_ file: File) -> Bool { false }

    func deletedFiles(among files: [File]) -> AnyPublisher<(files: [File], isComplete: Bool), Never> {
        Just((files: [], isComplete: true)).eraseToAnyPublisher()
    }

    func replaceDeleted(file: File, copy: URL?) -> File? { nil }

    func release() {}

    func outcomes(of attempts: [SendAttempt]) -> AnyPublisher<[SendAttempt.Outcome], Error> {
        Just(attempts.map { _ in .notSent }).setFailureType(to: Error.self).eraseToAnyPublisher()
    }

    public func deleteFile(file: File) -> AnyPublisher<Void, Never> {
        return Just(()).eraseToAnyPublisher()
    }
}

#endif
