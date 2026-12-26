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

import Combine
import Foundation
import Core
import CoreData
import UIKit

protocol SubmissionCommentAttemptDelegate: AnyObject {
    func updateComments(for attempt: Int?)
}

protocol SubmissionCommentsViewProtocol: AnyObject {
    func reload()
    func showError(_ error: Error)
    func updateUnsentComments()
    /// The comment did not arrive.
    func giveBack(_ text: String)
}

class SubmissionCommentsPresenter: SubmissionCommentAttemptDelegate {
    let assignmentID: String
    let context: Context
    let env: AppEnvironment
    let submissionID: String
    weak var view: SubmissionCommentsViewProtocol?
    let userID: String

    var comments = [SubmissionComment]()
    lazy var commentsStore = env.subscribe(GetSubmissionComments(
        context: context,
        assignmentID: assignmentID,
        userID: userID
    )) { [weak self] in
        self?.update()
    }
    lazy var featuresStore = env.subscribe(GetEnabledFeatureFlags(context: .course(context.id))) { [weak self] in
         self?.update()
    }
    private(set) var unsentComments = [UnsentComment]()
    private var unsentCommentsSubscription: AnyCancellable?
    private var attempt: Int?
    var draft: CommentDraft?
    lazy var assignment = env.subscribe(GetAssignment(courseID: context.id, assignmentID: assignmentID)) {}

    init(env: AppEnvironment, view: SubmissionCommentsViewProtocol, context: Context, assignmentID: String, userID: String, submissionID: String) {
        self.assignmentID = assignmentID
        self.context = context
        self.env = env
        self.submissionID = submissionID
        self.view = view
        self.userID = userID
        self.draft = CommentDraft(assignmentID: assignmentID, userID: userID, env: env)
    }

    func viewIsReady() {
        SubmissionComment.removeLeftOver(env: env)
        assignment.refresh()
        featuresStore.refresh()
        // The saved comments show at once. A comment can have come since, also an own one whose answer the app did not get.
        commentsStore.refresh(force: true)
        view?.reload()

        updateUnsentComments()
        unsentCommentsSubscription = NotificationCenter.default
            .publisher(for: .unsentCommentsDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateUnsentComments() }
    }

    private func updateUnsentComments() {
        unsentComments = env.uploadManager.unsentComments(courseID: context.id, assignmentID: assignmentID, userID: userID)
        view?.updateUnsentComments()
    }

    func send(_ comment: UnsentComment) {
        addFileComment(batchID: comment.batchID, attempt: comment.attempt)
    }

    func update() {
        if featuresStore.isFeatureFlagEnabled(.assignmentEnhancements) {
            comments = commentsStore.all.filter {
                $0.attemptFromAPI == nil || $0.attemptFromAPI?.intValue == attempt
            }
        } else {
            comments = commentsStore.all
        }
        view?.reload()
    }

    func updateComments(for attempt: Int?) {
        if featuresStore.isFeatureFlagEnabled(.assignmentEnhancements) {
            self.attempt = attempt
        }
        update()
    }

    func addComment(text: String) {
        CreateTextComment(
            env: env,
            courseID: context.id,
            assignmentID: assignmentID,
            userID: userID,
            isGroup: assignment.first?.gradedIndividually == false,
            text: text,
            attempt: attempt
        ).fetch { [weak self, draft] comment, error in
            // Also when the page is closed: else the next one would offer a comment that is there already.
            if error == nil, comment != nil { draft?.didArrive(text) }
            if error != nil || comment == nil {
                draft?.didNotArrive(text)
                performUIUpdate {
                    self?.view?.giveBack(text)
                    // Without an answer, the comment can have arrived all the same. Then the person sees it in the list.
                    self?.commentsStore.refresh(force: true)
                }
                self?.view?.showError(error ?? NSError.instructureError(String(localized: "Could not save the comment", bundle: .student)))
            } else {
                UIAccessibility.announce(String(localized: "Comment sent successfully", bundle: .student))
            }
        }
    }

    func addMediaComment(type: MediaCommentType, url: URL) {
        // Our Canvas has no media service, so a recorded comment is sent as an attached file.
        do {
            let comment = FileUploadContext.submissionComment(courseID: context.id, assignmentID: assignmentID, userID: userID, attempt: attempt)
            addFileComment(batchID: try env.uploadManager.addRecordedComment(type: type, url: url, context: comment))
        } catch {
            view?.showError(error)
        }
    }

    func addFileComment(batchID: String) {
        addFileComment(batchID: batchID, attempt: attempt)
    }

    private func addFileComment(batchID: String, attempt: Int?) {
        UploadFileComment(
            env: env,
            courseID: context.id,
            assignmentID: assignmentID,
            userID: userID,
            isGroup: assignment.first?.gradedIndividually == false,
            batchID: batchID,
            attempt: attempt
        ).fetch { [weak self] comment, error in
            guard let self else { return }
            if error != nil || comment == nil {
                // The row with the button to try again says it, so there is no window.
                if let unsent = env.uploadManager.unsentComment(
                    batchID: batchID, courseID: context.id, assignmentID: assignmentID, userID: userID
                ) {
                    return UIAccessibility.announce(unsent.text)
                }
                view?.showError(error ?? NSError.instructureError(String(localized: "Could not save the comment", bundle: .student)))
            }
        }
    }

    func showAttachment(_ attachment: File, from viewController: UIViewController) {
        guard let url = attachment.url else { return }
        env.router.route(to: url, from: viewController, options: .modal(embedInNav: true, addDoneButton: true))
    }
}
