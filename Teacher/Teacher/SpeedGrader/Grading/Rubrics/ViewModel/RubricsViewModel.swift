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
import Foundation
import SwiftUI

class RubricsViewModel: ObservableObject {

    // MARK: - Outputs

    @Published private(set) var isSaving = false
    /// For example "2 / 3 pts". Nil if the matrix has no points.
    @Published private(set) var sum: String?
    @Published private(set) var accessibleSum: String?

    private(set) var criterionViewModels: [RubricCriterionViewModel] = []
    let interactor: RubricGradingInteractor

    var controller = WeakViewController()

    // MARK: - Private

    private let router: Router
    /// From the start, because the hand-in can be gone later.
    private let notSavedLine: String
    private let sayOnOtherPage: (_ line: String, _ error: Error) -> Void
    private var isOnScreen = true
    /// From the moment when the page goes away. It can still come back, but an alert on it could be lost.
    private var isAway = false
    private var subscriptions = Set<AnyCancellable>()

    // MARK: - Public Methods

    init(
        assignment: Assignment,
        submission: Submission,
        interactor: RubricGradingInteractor,
        router: Router,
        sayOnOtherPage: @escaping (_ line: String, _ error: Error) -> Void = { _, _ in },
        makeNoteDraft: (_ criterionID: String) -> CommentDraft? = { _ in nil }
    ) {
        self.notSavedLine = submission.matrixNotSavedLine(assignment: assignment)
        self.interactor = interactor
        self.router = router
        self.sayOnOtherPage = sayOnOtherPage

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

        for criterion in criterionViewModels {
            criterion.$isShowingErrorAlert
                .sink { [weak self] isShowing in
                    if isShowing, let self, !isOnScreen { sayNotSaved() }
                }
                .store(in: &subscriptions)
        }

        if !assignment.hideRubricPoints, !criterionViewModels.isEmpty {
            let possible = assignment.rubricPointsPossible ?? criterionViewModels.reduce(0) { $0 + $1.points }
            // A zero would look like a result while nothing is chosen. A step with 0 points is a choice.
            let score = Publishers.CombineLatest(interactor.assessments, interactor.totalRubricScore)
                .map { assessments, score -> Double? in assessments.values.contains { $0.points != nil } ? score : nil }
            score
                .map { score -> String? in "\(score?.formatted() ?? "–") / \(String.format(pts: possible))" }
                .assign(to: &$sum)
            score
                .map { score -> String? in
                    guard let score else { return String(localized: "No points yet", bundle: .teacher) }
                    return "\(score.formatted()) " + String(localized: "out of \(String.format(points: possible))", bundle: .teacher)
                }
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

    /// The page of this student is on the screen now.
    func didShow() {
        isOnScreen = true
        interactor.readInBackground()
    }

    /// Also when another screen above the page has closed.
    func didAppear() {
        isOnScreen = true
    }

    func pageDidChange(isAway: Bool) {
        self.isAway = isAway
    }

    var isShowingErrorAlert: Bool { criterionViewModels.contains(where: \.isShowingErrorAlert) }

    /// - parameter hasUnreadError: The message about a text that is no number can come while the page is closing.
    func didLeave(hasUnreadError: Bool) {
        guard isOnScreen else { return }
        isOnScreen = false
        if hasUnreadError { sayNotSaved() }
    }

    // MARK: - Private Methods

    private func sayNotSaved() {
        sayOnOtherPage(notSavedLine, NSError.internalError())
    }

    private func showError(_ error: Error) {
        // Two pages of one student can use the same sender. The newer one says it.
        guard interactor.page === self else { return }
        let page = controller.value
        // The recorder, the share sheet or another question can be open by now, and the system shows no second one over it.
        guard !isAway, !page.isClosing, page.presentedViewController == nil else { return sayInALine(error) }

        let alert = UIAlertController(title: notSavedLine, message: error.textForPerson, preferredStyle: .alert)
        alert.addAction(AlertAction(String(localized: "OK", bundle: .teacher), style: .default) { [weak self] _ in self?.didReadError() })
        router.show(alert, from: controller, options: .modal())
        // The system can refuse it all the same, and it does not say so.
        if page.viewIfLoaded?.window != nil, alert.presentingViewController == nil { return sayInALine(error) }
        SchoolTelemetry.seen(.alert, error: error)
    }

    /// Nobody answers a line, so the choice goes back at once. Else it would stand there as if it was saved.
    private func sayInALine(_ error: Error) {
        showMatrixOfServer { interactor.takeBackUnsaved() }
        sayOnOtherPage(notSavedLine, error)
    }

    private func didReadError() {
        showMatrixOfServer { interactor.didReadError() }
    }

    private func showMatrixOfServer(_ takeBack: () -> Void) {
        let notes = criterionViewModels.map(\.userComment)
        takeBack()
        for (criterion, note) in zip(criterionViewModels, notes) { criterion.keepRefusedNote(note) }
    }
}
