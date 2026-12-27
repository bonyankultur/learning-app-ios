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

import XCTest
import Combine
@testable import Core
@testable import Teacher

class RubricRatingViewModelTests: TeacherTestCase {

    // MARK: - Properties

    private var viewModel: RubricRatingViewModel!
    private var interactor: RubricGradingInteractorMock!
    private var cancellables = Set<AnyCancellable>()
    private var assignment: Assignment!

    // MARK: - Setup and Teardown

    override func setUp() {
        super.setUp()
        interactor = RubricGradingInteractorMock()
        assignment = .make(from: .make())
    }

    override func tearDown() {
        viewModel = nil
        interactor = nil
        cancellables.removeAll()
        super.tearDown()
    }

    // MARK: - Initialization Tests

    func test_init_isSelected_whenRatingIdMatches() {
        interactor.assessmentsSubject.send(["criterion1": .init(rating_id: "rating1")])

        // When
        let rating = CDRubricRating.save(.make(id: "rating1"), assignmentID: assignment.id, in: databaseClient)
        viewModel = RubricRatingViewModel(rating: rating, criterionId: "criterion1", interactor: interactor)

        // Then
        XCTAssertTrue(viewModel.isSelected)
    }

    func test_init_isNotSelected_whenNoMatch() {
        interactor.assessmentsSubject.send(["criterion1": .init(rating_id: "rating2")])

        // When
        let rating = CDRubricRating.save(.make(id: "rating1"), assignmentID: assignment.id, in: databaseClient)
        viewModel = RubricRatingViewModel(rating: rating, criterionId: "criterion1", interactor: interactor)

        // Then
        XCTAssertFalse(viewModel.isSelected)
    }

    func test_isSelected_whenTwoStepsHaveTheSamePoints_shouldBeOnlyTheChosenOne() {
        let ratings = ["rating1", "rating2"].map {
            CDRubricRating.save(.make(id: ID($0), points: 10), assignmentID: assignment.id, in: databaseClient)
        }
        let steps = ratings.map {
            RubricRatingViewModel(rating: $0, stepIDs: ["rating1", "rating2"], criterionId: "criterion1", interactor: interactor)
        }

        // WHEN
        interactor.assessmentsSubject.send(["criterion1": .init(points: 10, rating_id: "rating1")])
        // THEN
        XCTAssertEqual(steps.map(\.isSelected), [true, false])

        // WHEN
        steps.last?.isSelected.toggle()
        // THEN
        XCTAssertEqual(interactor.selectedRating?.ratingId, "rating2")
        XCTAssertEqual(interactor.criterionIdForClearedRating, nil)

        // WHEN the server does not name a step
        interactor.assessmentsSubject.send(["criterion1": .init(points: 10)])
        // THEN
        XCTAssertEqual(steps.first?.isSelected, true)
    }

    // MARK: - Logic Tests

    func test_matchPoints_strict() {
        let rating = CDRubricRating.save(.make(points: 10), assignmentID: assignment.id, in: databaseClient)
        viewModel = RubricRatingViewModel(rating: rating, criterionId: "criterion1", interactor: interactor)

        // Then
        XCTAssertTrue(viewModel.matchPoints(10, strict: true))
        XCTAssertFalse(viewModel.matchPoints(9.9, strict: true))
    }

    func test_matchPoints_ranged() {
        let rating = CDRubricRating.save(.make(points: 10), assignmentID: assignment.id, in: databaseClient)
        viewModel = RubricRatingViewModel(rating: rating, ratingPointsLowerBound: 5, criterionId: "criterion1", interactor: interactor)

        // Then
        XCTAssertTrue(viewModel.matchPoints(7))
        XCTAssertTrue(viewModel.matchPoints(10))
        XCTAssertFalse(viewModel.matchPoints(5))
        XCTAssertFalse(viewModel.matchPoints(10.1))
    }

    func test_selection() {
        // Given
        let rating = CDRubricRating.save(.make(id: "r11", points: 10), assignmentID: assignment.id, in: databaseClient)
        viewModel = RubricRatingViewModel(rating: rating, ratingPointsLowerBound: 5, criterionId: "crit341", interactor: interactor)

        // When
        viewModel.isSelected = true

        // Then
        XCTAssertEqual(interactor.selectedRating?.criterionId, "crit341")
        XCTAssertEqual(interactor.selectedRating?.ratingId, "r11")

        // When
        viewModel.isSelected = false

        // Then
        XCTAssertEqual(interactor.criterionIdForClearedRating, "crit341")
    }

    func test_selection_whenTheStepIsGoneFromTheStore_shouldSendTheSamePoints() throws {
        let rating = CDRubricRating.make(from: .make(id: "r11", points: 10), in: databaseClient)
        viewModel = RubricRatingViewModel(rating: rating, criterionId: "crit341", interactor: interactor)
        databaseClient.delete([rating])
        try databaseClient.save()

        viewModel.isSelected = true

        XCTAssertEqual(interactor.selectedRating?.ratingId, "r11")
        XCTAssertEqual(interactor.selectedRating?.points, 10)
    }

    func test_display_props() {
        // Given
        let rating = CDRubricRating
            .save(
                .make(
                    description: "short name",
                    id: "r11",
                    long_description: "A very long desc about it",
                    points: 8
                ),
                assignmentID: assignment.id,
                in: databaseClient
            )

        viewModel = RubricRatingViewModel(rating: rating, ratingPointsLowerBound: 5, criterionId: "criterion1", interactor: interactor)

        // Then
        XCTAssertEqual(viewModel.value, 8.formatted())
        XCTAssertEqual(viewModel.bubble.title, "short name")
        XCTAssertEqual(viewModel.bubble.subtitle, "A very long desc about it")
        XCTAssertEqual(viewModel.accessibilityLabel, "short name")
    }
}
