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

import Foundation

struct DocViewerAnnotationDeleteResponseHandler: DocViewerAnnotationUploadResponseHandler {
    private let task: DocViewerAnnotationUploaderQueue.Task
    private let queue: DocViewerAnnotationUploaderQueue
    private weak var docViewerDelegate: DocViewerAnnotationProviderDelegate?

    public init(task: DocViewerAnnotationUploaderQueue.Task, queue: DocViewerAnnotationUploaderQueue, docViewerDelegate: DocViewerAnnotationProviderDelegate?) {
        self.task = task
        self.queue = queue
        self.docViewerDelegate = docViewerDelegate
    }

    public func handleResponse(_ response: Any?, error: Error?) -> Outcome {
        // A mark that the server no longer has is deleted. To try again would stop all later marks.
        if let error = error, (error as NSError).code != HttpError.notFound {
            return handleFailure(error: error)
        } else {
            return handleSuccess()
        }
    }

    private func handleFailure(error: Error) -> Outcome {
        let willRetryTask = queue.insertTaskIfNecessary(task)

        if willRetryTask {
            performUIUpdate {
                self.docViewerDelegate?.annotationDidFailToSave(error: error)
            }

            return .pausedOnError
        } else {
            return .processNextTask
        }
    }

    private func handleSuccess() -> Outcome {
        if queue.tasks.isEmpty {
            performUIUpdate {
                self.docViewerDelegate?.annotationSaveStateChanges(saving: false)
            }
            return .finished
        } else {
            return .processNextTask
        }
    }
}
