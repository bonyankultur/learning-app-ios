//
// This file is part of Canvas.
// Copyright (C) 2025-present  Instructure, Inc.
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
import Core
import CoreData
import SwiftUI

protocol SpeedGraderInteractor: AnyObject {
    var gradeStatusInteractor: GradeStatusInteractor { get }
    var customGradebookColumnsInteractor: CustomGradebookColumnsInteractor { get }
    var submissionWordCountInteractor: SubmissionWordCountInteractor { get }

    var state: CurrentValueSubject<SpeedGraderInteractorState, Never> { get }
    var data: SpeedGraderData? { get }
    /// Submissions can take some time to load so we separate the loading of metadata to have the nav bar themed quickly
    var contextInfo: CurrentValueSubject<SpeedGraderContextInfo?, Never> { get }

    var assignmentID: String { get }
    var userID: String { get }
    var context: Context { get }

    /// Loads all data and updates `state`, `data` and `contextInfo` properties.
    func load()
    func refreshSubmission(forUserId: String) -> AnyPublisher<Void, Error>
}

struct SpeedGraderContextInfo: Equatable {
    let courseName: String
    let courseColor: Color
    let assignmentName: String
}

struct SpeedGraderData {
    let assignment: Assignment

    /// Latest submission for each student
    let submissions: [Submission]

    /// They stay when a load takes a hand-in away.
    let userIDs: [String]
    private let assignmentID: String

    /// Index for the selected student
    let focusedSubmissionIndex: Int

    /// Grading Scheme to be used
    let gradingScheme: GradingScheme?

    init(assignment: Assignment, submissions: [Submission], focusedSubmissionIndex: Int, gradingScheme: GradingScheme? = nil) {
        self.assignment = assignment
        self.submissions = submissions
        self.userIDs = submissions.map(\.userID)
        self.assignmentID = assignment.id
        self.focusedSubmissionIndex = focusedSubmissionIndex
        self.gradingScheme = gradingScheme
    }

    /// The hand-in as it is on the phone now. Another page can have loaded it again since this list was made.
    func submission(at index: Int, in context: NSManagedObjectContext) -> Submission {
        let old = submissions[index]
        guard let submission = Submission.newest(assignmentID: assignmentID, userID: userIDs[index], in: context) else { return old }
        submission.fetchedGroup = submission.fetchedGroup ?? old.fetchedGroup
        return submission
    }
}

enum SpeedGraderInteractorState: Equatable {
    case loading
    case data
    case error(SpeedGraderInteractorError)
}

enum SpeedGraderInteractorError: Error, Equatable {
    case userIdNotFound
    case submissionNotFound
    case unexpectedError(Error)

    static func == (lhs: SpeedGraderInteractorError, rhs: SpeedGraderInteractorError) -> Bool {
        switch (lhs, rhs) {
        case (.userIdNotFound, .userIdNotFound),
             (.submissionNotFound, .submissionNotFound),
             (.unexpectedError, .unexpectedError):
            return true
        default:
            return false
        }
    }
}

let SpeedGraderAllUsersUserId = "speedgrader"
