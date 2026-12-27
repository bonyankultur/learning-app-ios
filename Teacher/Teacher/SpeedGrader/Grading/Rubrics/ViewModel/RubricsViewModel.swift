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

import Core
import Combine
import SwiftUI

class RubricsViewModel: ObservableObject {

    // MARK: - Outputs

    @Published private(set) var isSaving = false
    @Published private(set) var submission: Submission
    /// For example "2 / 3 pts". Nil if the matrix has no points.
    @Published private(set) var sum: String?
    @Published private(set) var accessibleSum: String?

    private(set) var criterionViewModels: [RubricCriterionViewModel] = []
    let interactor: RubricGradingInteractor

    var controller = WeakViewController()

    // MARK: - Private

    private let router: Router
    private let assignment: Assignment
    private var subscriptions = Set<AnyCancellable>()

    // MARK: - Public Methods

    init(
        assignment: Assignment,
        submission: Submission,
        interactor: RubricGradingInteractor,
        router: Router,
        makeNoteDraft: (_ criterionID: String) -> CommentDraft? = { _ in nil }
    ) {
        self.submission = submission
        self.interactor = interactor
        self.router = router
        self.assignment = assignment

        criterionViewModels = (assignment.rubric ?? []).map { criterion in
            return RubricCriterionViewModel(
                criterion: criterion,
                isFreeFormCommentsEnabled: assignment.freeFormCriterionCommentsOnRubric,
                hideRubricPoints: assignment.hideRubricPoints,
                interactor: interactor,
                noteDraft: makeNoteDraft(criterion.id)
            )
        }
        interactor.page = self

        if !assignment.hideRubricPoints, !criterionViewModels.isEmpty {
            let possible = assignment.rubricPointsPossible ?? criterionViewModels.reduce(0) { $0 + $1.criterion.points }
            interactor.totalRubricScore
                .map { score -> String? in "\(score.formatted()) / \(String.format(pts: possible))" }
                .assign(to: &$sum)
            interactor.totalRubricScore
                .map { score -> String? in "\(score.formatted()) " + String(localized: "out of \(String.format(points: possible))", bundle: .teacher) }
                .assign(to: &$accessibleSum)
        }

        interactor
            .isSaving
            .assign(to: &$isSaving)

        interactor
            .showSaveError
            .sink { [weak self] error in
                self?.showError(error)
            }
            .store(in: &subscriptions)
    }

    // MARK: - Private Methods

    private func showError(_ error: Error) {
        // Two pages of one student can use the same sender. The newer one says it.
        guard interactor.page === self else { return }
        SchoolTelemetry.seen(.alert, error: error)
        let alert = UIAlertController(title: submission.matrixNotSavedLine(assignment: assignment), message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(AlertAction(String(localized: "OK", bundle: .teacher), style: .default))
        router.show(alert, from: controller, options: .modal())
    }
}
