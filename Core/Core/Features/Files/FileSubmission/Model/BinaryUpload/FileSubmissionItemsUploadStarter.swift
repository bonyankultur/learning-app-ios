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
 This class iterates through a `FileSubmission`'s `FileUploadItem`s and starts their binary upload.
 The created `URLSessionTask`'s `taskDescription` field will contain the `FileUploadItem`s
 `objectID` so when we receive progress updates we know which `URLSessionTask` is for which `FileUploadItem`.
 */
public class FileSubmissionItemsUploadStarter {
    private let api: API
    private let context: NSManagedObjectContext
    private let backgroundSessionProvider: BackgroundURLSessionProvider

    public init(api: API, context: NSManagedObjectContext, backgroundSessionProvider: BackgroundURLSessionProvider) {
        self.api = api
        self.context = context
        self.backgroundSessionProvider = backgroundSessionProvider
    }

    /**
     - parameters:
        - connection: The app has one connection for all its accounts, and it stays open. Without it, the own one is used and closes after the uploads.
     - returns: A `Future` that finishes when all available files for upload have started their uploading. Fails if the submission doesn't exist.
     */
    public func startUploads(fileSubmissionID: NSManagedObjectID, through connection: BackgroundURLSessionProvider? = nil) -> Future<Void, Error> {
        Future<Void, Error> { promise in
            Self.queue.async { [self] in
                guard let uploads = prepareUploads(fileSubmissionID: fileSubmissionID) else {
                    return promise(.failure(FileSubmissionErrors.CoreData.submissionNotFound))
                }
                let provider = connection ?? backgroundSessionProvider
                // The files are ready, so nothing here lasts long. iOS can end a session at any time, and the app would end with a task for such a one.
                provider.withOpenSession { session in
                    for upload in uploads {
                        var task = upload.api.uploadTask(upload.prepared, in: session)
                        task.taskID = upload.taskID
                        task.resume()
                    }
                }
                // The next work of the app needs the connection. The share sheet does not, and closes its own after the uploads.
                if connection == nil { provider.closeAfterStart() }
                promise(.success(()))
            }
        }
    }

    /// A large film is written once more for its upload. Two hand-ins do that one after the other.
    private static let queue = DispatchQueue(label: "FileSubmissionItemsUploadStarter", qos: .userInitiated)

    private struct Upload {
        let taskID: String
        let api: API
        let prepared: API.PreparedUpload
    }

    /// - returns: Those that can start. The other files have an error. Nil if the hand-in is gone.
    private func prepareUploads(fileSubmissionID: NSManagedObjectID) -> [Upload]? {
        let files = context.performAndWait { () -> [(id: NSManagedObjectID, url: URL, target: FileUploadTarget?)]? in
            guard let submission = try? context.existingObject(with: fileSubmissionID) as? FileSubmission else { return nil }
            return submission.files.map { ($0.objectID, $0.localFileURL, $0.uploadTarget) }
        }
        guard let files else { return nil }

        let uploads = files.reduce(into: [NSManagedObjectID: Upload]()) { uploads, file in
            guard let target = file.target else { return }
            let api = API(baseURL: target.upload_url, urlSession: .ephemeral)
            guard let prepared = try? api.prepareUpload(PostFileUploadRequest(fileURL: file.url, target: target)) else { return }
            uploads[file.id] = Upload(taskID: file.id.uriRepresentation().absoluteString, api: api, prepared: prepared)
        }

        context.performAndWait {
            for file in files {
                guard let item = try? context.existingObject(with: file.id) as? FileUploadItem else { continue }
                guard uploads[file.id] != nil else {
                    item.uploadError = String(localized: "Failed to start upload.", bundle: .core)
                    continue
                }
                item.apiID = nil
                item.uploadError = nil
                item.bytesUploaded = 0
            }
            try? context.saveAndNotify()
        }
        return files.compactMap { uploads[$0.id] }
    }
}
