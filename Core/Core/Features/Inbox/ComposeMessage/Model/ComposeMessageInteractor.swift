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
import Foundation

protocol ComposeMessageInteractor: AnyObject {
    // MARK: - Outputs
    var attachments: CurrentValueSubject<[File], Never> { get }
    var didUploadFiles: PassthroughSubject<Result<Void, Error>, Never> { get }

    /// Called on the main thread with the new message as the server has it, before the send ends. It also works after the page has closed.
    var didAnswer: ((APIConversation, MessageParameters) -> Void)? { get set }

    // MARK: - Inputs
    func createConversation(parameters: MessageParameters) -> Future<URLResponse?, Error>

    func addConversationMessage(parameters: MessageParameters) -> Future<URLResponse?, Error>

    /// Asks the server whether it has these messages already.
    /// - returns: One outcome for each attempt. An error if there is no answer.
    func outcomes(of attempts: [SendAttempt]) -> AnyPublisher<[SendAttempt.Outcome], Error>

    @discardableResult func addFile(url: URL) -> File?

    func addFile(file: File)

    /// Puts a file of a draft back. A file that is not uploaded yet starts its upload. If that is not possible, for example on a full
    /// phone, the file shows that it failed.
    /// - parameters:
    ///   - copy: The one of the draft. It stays where it is.
    func restore(_ attachment: MessageDraft.Attachment, copy: URL?) -> File?

    /// Whether the person already had this file in Canvas.
    func isFromCanvas(_ file: File) -> Bool

    /// Stops the uploads. What the server has already got stays there.
    func release()

    /// Uploads a file again that Canvas did not get.
    func retry(file: File, copy: URL?)

    /// Asks the server which of these are deleted there. Canvas takes a message with such a file and names it as if it was good, but the
    /// receiver cannot open it.
    /// - returns: Not complete if there is no clear answer about one of them, for example without a network.
    func deletedFiles(among files: [File]) -> AnyPublisher<(files: [File], isComplete: Bool), Never>

    /// - parameters:
    ///   - copy: The one of the draft. Without it, the new row shows that the file is gone.
    /// - returns: The file that takes the place of the deleted one.
    func replaceDeleted(file: File, copy: URL?) -> File?

    func cancel()

    func removeFile(file: File)
}

extension File {
    /// A file from Canvas is on the server at once, but the message can need a copy of it, and that takes a moment.
    var isReadyToSend: Bool { isUploaded && !isUploading && uploadError == nil }
}

extension AppEnvironment {
    /// Whose page opens now. The nightly download can have another account open, and that is not the person who looks at the phone.
    var sessionOfNewPage: LoginSession? {
        root.isBusyForAnotherAccount ? root.sessionOnScreen : currentSession
    }
}
