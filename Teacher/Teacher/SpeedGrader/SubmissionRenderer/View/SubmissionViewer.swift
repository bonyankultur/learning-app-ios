//
// This file is part of Canvas.
// Copyright (C) 2020-present  Instructure, Inc.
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

import SwiftUI
import Core

struct SubmissionViewer: View {
    let assignment: Assignment
    let submission: Submission
    let fileID: String?
    var handleRefresh: (() -> Void)?

    @Environment(\.appEnvironment) var env
    @Environment(\.viewController) var controller
    @Environment(\.dynamicTypeSize) var dynamicTypeSize

    public init(assignment: Assignment, submission: Submission, fileID: String?, handleRefresh: (() -> Void)?) {
        self.assignment = assignment
        self.submission = submission
        self.fileID = fileID
        self.handleRefresh = handleRefresh
    }

    var body: some View {
        switch submission.type {
        case .basic_lti_launch, .external_tool:
            WebSession(url: submission.previewUrl ?? submission.url) { url in
                WebView(url: url,
                        features: [
                            .userAgent(UserAgent.safariLTI.description),
                            .invertColorsInDarkMode,
                            .disableLinksOverlayPreviews,
                            .disableShareMenu
                        ]
                )
                .featuresContext(context)
                .onLink(openInSafari)
            }
        case .discussion_topic:
            WebSession(url: submission.previewUrl) { url in
                WebView(url: url,
                        features: [.invertColorsInDarkMode, .disableShareMenu])
                .featuresContext(context)
                .onLink(handleLink)
                .userInfoOfLinks(StudentFile.userInfoOfLinks)
                .onNavigationFinished(handleRefresh)
            }
        case .online_quiz:
            if assignment.anonymousSubmissions == true {
                VStack {
                    Spacer()
                    HStack { Spacer() }
                    Text("This student's responses are hidden because this assignment is anonymous.", bundle: .teacher)
                    Spacer()
                }
                .font(.regular16)
                .paddingStyle(.standard)
                .foregroundColor(.textDarkest)
                .multilineTextAlignment(.center)
            } else {
                WebSession(url: submission.previewUrl) { url in
                    WebView(url: url,
                            features: [
                                .invertColorsInDarkMode,
                                .disableLinksOverlayPreviews,
                                .disableShareMenu
                            ])
                    .featuresContext(context)
                    .onLink(handleLink)
                    .userInfoOfLinks(StudentFile.userInfoOfLinks)
                    .onNavigationFinished(handleRefresh)
                }
            }
        case .media_recording:
            VideoPlayer(url: submission.mediaComment?.url)
        case .online_text_entry:
            WebView(
                html: submission.body,
                baseURL: env.currentSession?.baseURL,
                features: [.disableShareMenu],
                canToggleTheme: true
            )
            .featuresContext(context)
            .onLink(handleLink)
            .userInfoOfLinks(StudentFile.userInfoOfLinks)
        case .online_upload:
            let file = submission.attachments?.first { fileID == $0.id } ??
                submission.attachmentsSorted.first
            if let file, let id = file.id {
                FileViewer(fileID: id, studentFile: submission.studentFile(file.isAudio ? .recording : .file, assignment: assignment))
            }
        case .online_url:
            URLSubmissionViewer(submission: submission, studentFile: submission.studentFile(.file, assignment: assignment))
        case .student_annotation:
            // The worksheet of the teacher. The app does not show drawings that were made on it elsewhere.
            if let id = assignment.annotatableAttachmentID {
                FileViewer(fileID: id)
            }
        default:
            VStack {
                Spacer()
                HStack { Spacer() }
                if assignment.submissionTypes.contains(.on_paper) {
                    Text("This assignment only allows on-paper submissions.", bundle: .teacher)
                } else if assignment.submissionTypes.contains(.none) {
                    Text("This assignment does not allow submissions.", bundle: .teacher)
                } else if (submission.groupID != nil || submission.fetchedGroup != nil) {
                    Text("This group does not have a submission for this assignment.", bundle: .teacher)
                } else {
                    Text("This student does not have a submission for this assignment.", bundle: .teacher)
                }
                Spacer()
            }
                .font(.regular16)
                .paddingStyle(.standard)
                .foregroundColor(.textDarkest)
                .multilineTextAlignment(.center)
        }
    }

    func handleLink(url: URL) -> Bool {
        env.router.route(to: url, userInfo: StudentFile.userInfoOfLinks, from: controller, options: .modal(embedInNav: true, addDoneButton: true))
        return true
    }

    func openInSafari(url: URL) -> Bool {
        env.loginDelegate?.openExternalURL(url)
        return true
    }

    private var context: Context {
        .course(assignment.courseID)
    }
}

extension Submission {

    func studentFile(_ kind: StudentFile.Kind, assignment: Assignment) -> StudentFile {
        let hasOneOwner = groupID == nil && fetchedGroup == nil
        return StudentFile(kind: kind, studentName: hasOneOwner && !assignment.anonymizeStudents ? user?.name : nil)
    }
}

#if DEBUG
#Preview {
    let environment = PreviewEnvironment()
    SubmissionViewer(
        assignment: .save(
            .make(anonymous_submissions: true),
            in: environment.database.viewContext,
            updateSubmission: false,
            updateScoreStatistics: false
        ),
        submission: .save(
            .make(submission_type: .online_quiz),
            in: environment.database.viewContext
        ),
        fileID: nil,
        handleRefresh: { }
    )
}
#endif
