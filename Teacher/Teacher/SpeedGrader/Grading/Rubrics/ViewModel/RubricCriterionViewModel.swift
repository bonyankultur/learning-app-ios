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
import Foundation
import SwiftUI

class RubricCriterionViewModel: ObservableObject, Identifiable {

    // MARK: - Published

    @Published var userComment: String?
    @Published var userPoints: Double?
    @Published var userRatingId: String?
    @Published var userRatingBubble: RubricRatingBubble?
    /// A note that the teacher has typed and not sent.
    @Published private(set) var typedNote: String?
    /// True if the note was typed on an earlier visit, or if the server did not take it. The saved one can be another one, so the page shows
    /// both.
    private(set) var hasEarlierNote: Bool
    @Published private(set) var stepTapCount = 0
    /// Points that the teacher has typed or cleared in the field.
    @Published private(set) var typedPointsCount = 0
    @Published var isShowingErrorAlert = false
    private(set) var errorAlertViewModel = ErrorAlertViewModel()

    // MARK: - Outputs

    // Values and not the criterion of the store: a load can take that away while the page is open.
    let criterionID: String
    let title: String
    let longDescription: String
    let points: Double
    private let isUsingRange: Bool
    let isFreeFormCommentsEnabled: Bool
    let hideRubricPoints: Bool
    let ratingViewModels: [RubricRatingViewModel]

    var isSaving: CurrentValueSubject<Bool, Never> {
        interactor.isSaving
    }

    var shouldShowRubricRatings: Bool {
        !isFreeFormCommentsEnabled
    }

    /// The note is a comment to the pupil.
    var shouldShowNote: Bool { SchoolLogin.servesPupils }

    /// The saved note in one line. A note that is not sent has its open field instead.
    var noteOfClosedRow: String? {
        guard shouldShowNote, typedNote == nil else { return nil }
        return userComment?.trimmed().replacingOccurrences(of: "\n", with: " ").nilIfEmpty
    }

    /// Two steps with short numbers, such as 0 and 1, fit beside the name.
    var hasTwoShortSteps: Bool {
        shouldShowRubricRatings && !hideRubricPoints && !isUsingRange
            && ratingViewModels.count == 2 && ratingViewModels.allSatisfy { $0.value.count <= 2 }
    }

    /// False if the teacher has written other points. They need their own field.
    var hasPointsOfAStep: Bool {
        userPoints.map { points in ratingViewModels.contains { $0.points == points } } ?? true
    }

    // MARK: - Private Properties

    private let interactor: RubricGradingInteractor
    private let noteDraft: CommentDraft?
    private var refusedNote: String?
    private var subscriptions = Set<AnyCancellable>()

    init(
        criterion: CDRubricCriterion,
        isFreeFormCommentsEnabled: Bool,
        hideRubricPoints: Bool,
        interactor: RubricGradingInteractor,
        noteDraft: CommentDraft? = nil
    ) {
        self.criterionID = criterion.id
        self.title = criterion.shortDescription
        self.longDescription = criterion.longDescription
        self.points = criterion.points
        self.isUsingRange = criterion.criterionUseRange
        self.isFreeFormCommentsEnabled = isFreeFormCommentsEnabled
        self.hideRubricPoints = hideRubricPoints
        self.interactor = interactor
        self.noteDraft = noteDraft
        let saved = interactor.savedNote(criterionId: criterion.id)
        let draft = noteDraft?.text
        let isEarlier = draft.map { $0.trimmed() != saved?.trimmed() } ?? false
        self.typedNote = isEarlier ? draft : nil
        self.hasEarlierNote = isEarlier
        // The server has this one. While something is on its way, that is not sure.
        if let draft, !isEarlier, !interactor.isSaving.value { noteDraft?.didArrive(draft) }

        let ratings = (criterion.ratings ?? [])
            .sorted(by: { $0.points < $1.points })
        let stepIDs = Set(ratings.map(\.id))

        if criterion.criterionUseRange {

            var ratingModels = [RubricRatingViewModel]()
            var lowerPoints: Double = 0

            for rating in ratings {
                ratingModels.append(
                    RubricRatingViewModel(
                        rating: rating,
                        ratingPointsLowerBound: lowerPoints,
                        stepIDs: stepIDs,
                        criterionId: criterion.id,
                        interactor: interactor
                    )
                )
                lowerPoints = rating.points
            }

            ratingViewModels = ratingModels

        } else {

            ratingViewModels = ratings
                .map {
                    RubricRatingViewModel(
                        rating: $0,
                        stepIDs: stepIDs,
                        criterionId: criterion.id,
                        interactor: interactor
                    )
                }
        }

        for step in ratingViewModels {
            step.didTap = { [weak self] in self?.stepTapCount += 1 }
        }

        interactor
            .assessments
            .sink { [weak self] assessments in
                self?.updateUserValues(assessments)
            }
            .store(in: &subscriptions)
    }

    private func updateUserValues(_ assessments: APIRubricAssessmentMap) {
        let assessment = assessments[criterionID]

        userComment = assessment?.comments
        userPoints = assessment?.points
        userRatingId = assessment?.rating_id?.nilIfEmpty

        let ratingModel = userRatingId
            .flatMap { ratingId in ratingViewModels.first { $0.ratingID == ratingId } }
        ?? userPoints
            .flatMap({ points in ratingViewModels.first { $0.matchPoints(points) } })

        userRatingBubble = ratingModel.flatMap({ $0.bubble })

        // Only the answer was lost, and the server has the note all the same.
        if let refusedNote, typedNote == refusedNote, refusedNote.trimmed() == userComment?.trimmed() {
            self.refusedNote = nil
            typedNote = nil
        }
    }

    // MARK: - User Actions

    /// Call it after each change, so that the note is still there after a swipe to another student.
    func keepNote(_ text: String) {
        let isUnsent = !text.trimmed().isEmpty && text.trimmed() != userComment?.trimmed()
        typedNote = isUnsent ? text : nil
        noteDraft?.keep(typedNote ?? "")
    }

    /// The draft stays until the server has the note, see `RubricGradingInteractor`.
    func updateComment(_ newComment: String) {
        typedNote = nil
        noteDraft?.keep(newComment)
        userComment = newComment
        interactor.updateComment(criterionId: criterionID, comment: newComment)
    }

    /// The page shows the note of the server again. What the teacher has written goes back into the field, and does not go away.
    func keepRefusedNote(_ note: String?) {
        guard let note = note?.nilIfEmpty, typedNote == nil, note.trimmed() != userComment?.trimmed() else { return }
        refusedNote = note
        hasEarlierNote = true
        typedNote = note
        noteDraft?.keep(note)
    }

    func updateCustomRating(_ newPoints: Double) {
        interactor.selectRating(criterionId: criterionID, points: newPoints, ratingId: APIRubricAssessment.customRatingId)
    }

    /// An empty field takes the points away, and the note stays. Else the field would be empty while the server still has the points.
    func setPointsFromTextField(_ text: String, locale: Locale = .current) {
        if text.isEmpty {
            typedPointsCount += 1
            interactor.clearRating(criterionId: criterionID)
        } else if let number = text.number(writtenIn: locale) {
            typedPointsCount += 1
            updateCustomRating(number)
        } else {
            errorAlertViewModel = .invalidGrade(text)
            isShowingErrorAlert = true
        }
    }

    /// The teacher has left the field for the points and has not changed it. After a failed save, the page can still show points that the
    /// server does not have.
    func sendAgainIfNotSaved() {
        interactor.sendAgainIfNotSaved()
    }

    // MARK: - Rubric Score input

    var pointsPossibleText: String {
        String.format(pts: points)
    }

    var pointsPossibleAccessibilityText: String {
        String.format(points: points)
    }
}

struct RubricRatingBubble {
    let title: String
    let subtitle: String
}
