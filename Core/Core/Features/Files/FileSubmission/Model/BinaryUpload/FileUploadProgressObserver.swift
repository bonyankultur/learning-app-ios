//
// This file is part of Canvas.
// Copyright (C) 2022-present  Instructure, Inc.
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
import CoreData

/**
 This class listens to `URLSessionTask` state updates and writes the upload state to a `FileUploadItem`.
 */
public class FileUploadProgressObserver: NSObject {
    /** This publisher is signalled when the upload finishes. At this point either the file's `apiID` or `error` property is non-nil. */
    public private(set) lazy var uploadCompleted: AnyPublisher<Void, FileSubmissionErrors.UploadProgress> = completionSubject.eraseToAnyPublisher()
    public let fileUploadItemID: NSManagedObjectID

    private let context: NSManagedObjectContext
    private let decoder: JSONDecoder
    private let completionSubject = PassthroughSubject<Void, FileSubmissionErrors.UploadProgress>()
    /// It can come in several pieces, and a piece alone cannot be read.
    private var answer = Data()
    private var receivedFileID: String?

    public init(context: NSManagedObjectContext, fileUploadItemID: NSManagedObjectID) {
        self.context = context
        self.fileUploadItemID = fileUploadItemID
        self.decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
    }
}

extension FileUploadProgressObserver: URLSessionTaskDelegate {

    public func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        context.performAndWait {
            guard let item = try? context.existingObject(with: fileUploadItemID) as? FileUploadItem else { return }
            item.bytesUploaded = Int(totalBytesSent)
            item.bytesToUpload = Int(totalBytesExpectedToSend)
            try? context.saveAndNotify()
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if error?.isBackgroundSessionDisconnected == true {
            completionSubject.send(completion: .failure(.uploadContinuedInApp))
            return
        }
        // The app has done that itself, because the file goes up again under the same name.
        if error?.isCanceledByApp == true {
            completionSubject.send(completion: .failure(.canceled))
            return
        }

        context.performAndWait {
            // The account can have opened after the number came. Then it was saved through another database.
            if receivedFileID == nil { context.forceRefreshAllObjects() }
            guard let item = try? context.existingObject(with: fileUploadItemID) as? FileUploadItem else {
                completionSubject.send(completion: .failure(.coreData(.uploadItemNotFound)))
                return
            }

            if let receivedFileID = receivedFileID {
                item.apiID = receivedFileID
                item.uploadError = nil
            } else if item.apiID == nil {
                item.uploadError = error?.textForPerson ?? String(localized: "Upload failed due to unknown reason.", bundle: .core)
            }

            try? context.saveAndNotify()
            completionSubject.send()
            completionSubject.send(completion: .finished)
        }
    }
}

extension FileUploadProgressObserver: URLSessionDataDelegate {

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        answer.append(data)
        guard let response = try? decoder.decode(APIFile.self, from: answer) else { return }
        receivedFileID = response.id.value
        // The end of the upload is told apart from the answer. The number must not be lost in between.
        context.performAndWait {
            guard let item = try? context.existingObject(with: fileUploadItemID) as? FileUploadItem else { return }
            item.apiID = response.id.value
            item.uploadError = nil
            try? context.saveAndNotify()
        }
    }
}

extension Error {
    /// False if iOS has ended the upload, for example because the person has closed the app by hand. Then the work is not handed in.
    var isCanceledByApp: Bool {
        guard let error = self as? URLError else { return false }
        return error.code == .cancelled && error.backgroundTaskCancelledReason == nil
    }

    var isBackgroundSessionDisconnected: Bool {
        guard let error = self as? URLError,
              error.code == .backgroundSessionWasDisconnected
        else { return false }

        return true
    }
}
