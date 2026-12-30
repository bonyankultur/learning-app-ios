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
 This task completes successfully if all files in the given `FileSubmission` have a valid `apiID`, and one time only for the same files.
 */
public class AllFileUploadFinishedCheck {
    private let context: NSManagedObjectContext
    private let fileSubmissionID: NSManagedObjectID
    private let sentHandIns: SentHandIns

    public init(context: NSManagedObjectContext, fileSubmissionID: NSManagedObjectID, sentHandIns: SentHandIns = .init()) {
        self.context = context
        self.sentHandIns = sentHandIns
        self.fileSubmissionID = fileSubmissionID
    }

    public func isAllUploadFinished() -> Future<Void, FileSubmissionErrors.UploadFinishedCheck> {
        Future<Void, FileSubmissionErrors.UploadFinishedCheck> { self.checkFileUploadState(promise: $0) }
    }

    private func checkFileUploadState(promise: @escaping Future<Void, FileSubmissionErrors.UploadFinishedCheck>.Promise) {
        context.performAndWait {
            // Another file can have been saved through another database.
            context.forceRefreshAllObjects()
            guard let submission = try? context.existingObject(with: fileSubmissionID) as? FileSubmission else {
                promise(.failure(.coreData(.submissionNotFound)))
                return
            }

            let isAllFileUploadFinished = submission.files.allSatisfy { $0.apiID != nil || $0.uploadError != nil }
            let isOneUploadFailed = submission.files.contains { $0.uploadError != nil }
            let result: Result<Void, FileSubmissionErrors.UploadFinishedCheck>

            if isAllFileUploadFinished {
                if isOneUploadFailed {
                    result = .failure(.uploadFailed)
                } else if submission.isSubmitted || !sentHandIns.claim(submission) {
                    result = .failure(.notFinished)
                } else {
                    result = .success(())
                }
            } else {
                result = .failure(.notFinished)
            }

            promise(result)
        }
    }
}
