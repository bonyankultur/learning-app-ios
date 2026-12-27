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

class RubricRatingViewModel: ObservableObject, Identifiable {

    // MARK: - Outputs

    @Published var isSelected: Bool = false {
        didSet {
            didTap()
            if isSelected {
                interactor.selectRating(
                    criterionId: criterionId,
                    points: points,
                    ratingId: ratingID
                )
            } else {
                interactor.clearRating(criterionId: criterionId)
            }
        }
    }

    /// Not called when the choice comes from the server or from another step.
    var didTap: () -> Void = {}

    // Values and not the step of the store: if that one is gone, a tap would send 0 points.
    let ratingID: String
    let points: Double
    let bubble: RubricRatingBubble

    var value: String { points.formatted() }
    var accessibilityLabel: String { bubble.title.nilIfEmpty ?? value }

    // MARK: - Private Properties

    let ratingPointsLowerBound: Double?
    private let criterionId: String
    private let interactor: RubricGradingInteractor

    /// - parameters:
    ///   - stepIDs: Of all steps of the criterion. Two can have the same points, and then only the id says which one is chosen.
    init(
        rating: CDRubricRating,
        ratingPointsLowerBound: Double? = nil,
        stepIDs: Set<String> = [],
        criterionId: String,
        interactor: RubricGradingInteractor
    ) {
        self.ratingID = rating.id
        self.points = rating.points
        self.bubble = RubricRatingBubble(title: rating.shortDescription, subtitle: rating.longDescription)
        self.ratingPointsLowerBound = ratingPointsLowerBound
        self.criterionId = criterionId
        self.interactor = interactor

        interactor.assessments
            .map { [weak self, ratingID] in
                let assessmentForRubric = $0[criterionId]
                guard let assessment = assessmentForRubric else { return false }

                if assessment.rating_id == ratingID {
                    return true
                }

                if let chosenID = assessment.rating_id, stepIDs.contains(chosenID) {
                    return false
                }

                if let points = assessment.points {
                    return self?.matchPoints(points, strict: true) ?? false
                }

                return false
            }
            .removeDuplicates()
            .assign(to: &$isSelected)
    }

    func matchPoints(_ points: Double, strict: Bool = false) -> Bool {
        if let ratingPointsLowerBound, !strict {
            return points > ratingPointsLowerBound && points <= self.points
        }
        return points == self.points
    }
}
