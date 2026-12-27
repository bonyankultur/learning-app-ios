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

import Foundation
import XCTest
@testable import Core

class RubricTests: CoreTestCase {
    func testSaveRating() {
        CDRubricRating.make(from: .make(id: "1"), assignmentID: "2")
        let item = APIRubricRating.make(id: "1", points: 100.0)

        CDRubricRating.save(item, assignmentID: "2", in: databaseClient)
        let ratings: [CDRubricRating] = databaseClient.fetch()

        XCTAssertEqual(ratings.count, 1)
        XCTAssertEqual(ratings.first?.points, 100)
    }

    func testSaveAssessment() {
        RubricAssessment.make(from: .make(points: 2.0), id: "1", submissionID: "1")
        let item = APIRubricAssessment.make(points: 200.0)

        RubricAssessment.save(item, in: databaseClient, id: "1", submissionID: "1")
        let assessments: [RubricAssessment] = databaseClient.fetch()

        XCTAssertEqual(assessments.count, 1)
        XCTAssertEqual(assessments.first?.points, 200)
    }

    /// A page can be open on them. With new ones, a tap on a step would send 0 points.
    func test_save_whenTheAssignmentComesAgain_shouldKeepTheObjectsOfItsRubric() throws {
        let ratings: [APIRubricRating] = [.make(id: "r1", points: 1), .make(id: "r2", points: 2)]
        let assignment = Assignment.make(from: .make(rubric: [.make(id: "c1", ratings: ratings), .make(id: "c2")]))
        let criterion = try XCTUnwrap(assignment.rubric?.first)
        let rating = try XCTUnwrap(criterion.ratings?.first)

        // WHEN it is saved as the app does it. The helper `make` would make a second assignment with the same number.
        Assignment.save(
            .make(rubric: [.make(id: "c1", ratings: [.make(id: "r1", points: 7), .make(id: "r3", points: 3)])]),
            in: databaseClient,
            updateSubmission: false,
            updateScoreStatistics: false
        )
        try databaseClient.save()

        // THEN
        XCTAssertEqual((databaseClient.fetch() as [Assignment]).count, 1)
        XCTAssertEqual(assignment.rubric, [criterion])
        XCTAssertEqual(criterion.ratings?.first, rating)
        XCTAssertEqual(rating.points, 7)
        XCTAssertEqual(criterion.ratings?.map(\.id), ["r1", "r3"])
        XCTAssertEqual((databaseClient.fetch(NSPredicate(format: "id == %@", "r2")) as [CDRubricRating]).count, 0)
        XCTAssertEqual((databaseClient.fetch() as [CDRubricCriterion]).count, 1)
    }

    func test_matrix_shouldHaveAllOfTheHandInAndNothingElse() {
        RubricAssessment.make(from: .init(comments: "some note", points: 7), id: "id 1", submissionID: "submission 1")
        RubricAssessment.make(from: .init(points: 42), id: "id 2", submissionID: "submission 1")
        RubricAssessment.make(from: .init(points: 100), id: "id 1", submissionID: "submission 2")

        XCTAssertEqual(RubricAssessment.matrix(submissionID: "submission 1", in: databaseClient), [
            "id 1": .init(comments: "some note", points: 7),
            "id 2": .init(points: 42)
        ])
        XCTAssertEqual(RubricAssessment.matrix(submissionID: "submission 3", in: databaseClient), [:])
    }
}
