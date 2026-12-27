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
import SwiftUI

struct RubricCriterionView: View {
    @Environment(\.viewController) var controller
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ObservedObject var viewModel: RubricCriterionViewModel
    private let isCompact: Bool
    private let isShadowVisible: Bool
    private let showField: (_ id: String, _ isKeyboardOpening: Bool) -> Void

    @State private var isExpanded: Bool

    /// - parameter isCompact: A criterion with two steps is one row then. Its texts, its field and its note come after a tap on the name.
    init(
        viewModel: RubricCriterionViewModel,
        isCompact: Bool = false,
        isShadowVisible: Bool = true,
        showField: @escaping (_ id: String, _ isKeyboardOpening: Bool) -> Void = { _, _ in }
    ) {
        self.viewModel = viewModel
        self.isCompact = isCompact
        self.isShadowVisible = isShadowVisible
        self.showField = showField

        let expanded = viewModel.hideRubricPoints && viewModel.userRatingId == nil
        self._isExpanded = .init(initialValue: expanded)
    }

    private var isRow: Bool { isCompact && viewModel.hasTwoShortSteps && viewModel.hasPointsOfAStep }
    private var areDetailsVisible: Bool { !isRow || isExpanded }
    private var expandedHint: String {
        isExpanded
            ? String(localized: "Expanded", bundle: .teacher)
            : String(localized: "Collapsed", bundle: .teacher)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isRow { nameAndSteps } else { header }

            if isExpanded {

                if viewModel.longDescription.isNotEmpty {

                    Text(viewModel.longDescription)
                        .font(.regular14)
                        .foregroundColor(.textDarkest)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                }
            }

            if viewModel.shouldShowRubricRatings, areDetailsVisible {

                if viewModel.hideRubricPoints {
                    RubricTextRatingsListView(isExpanded: $isExpanded, viewModel: viewModel)
                } else {
                    RubricPointsRatingsListView(isExpanded: $isExpanded, viewModel: viewModel)
                }
            }

            // They only lose their height, because a text in them that is not saved yet would be lost with them.
            VStack(spacing: 0) {
                if shouldShowPointsScoreInput {
                    RubricScoreInputView(viewModel: viewModel)
                }
            }
            .folded(!areDetailsVisible)

            VStack(spacing: 0) {
                if viewModel.shouldShowNote {
                    RubricNoteView(
                        comment: viewModel.userComment,
                        typedNote: viewModel.typedNote,
                        showsBoth: viewModel.hasEarlierNote,
                        fieldID: "note/\(viewModel.criterionID)",
                        showField: showField,
                        typed: viewModel.keepNote
                    ) { newComment in
                        viewModel.updateComment(newComment)
                    }
                }
            }
            // A note that is not sent yet does not fold away: nobody would think of it any more.
            .folded(!areDetailsVisible && viewModel.typedNote == nil)
        }
        .elevation(.cardLarge, background: isCompact ? Color.backgroundLightestElevated : .backgroundLightest, isShadowVisible: isShadowVisible)
    }

    private var header: some View {
        Button(
            action: {
                withAnimation { isExpanded.toggle() }
            },
            label: {
                HStack {
                    Text(viewModel.title)
                        .font(.semibold16)
                        .foregroundColor(.textDarkest)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)

                    Image
                        .chevronDown
                        .scaledIcon(size: 24)
                        .foregroundStyle(Color.textDark)
                        .padding(12)
                        .rotationEffect(isExpanded ? .degrees(180) : .zero)
                }
                .contentShape(Rectangle())
            }
        )
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint(expandedHint)
    }

    private var nameAndSteps: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation { isExpanded.toggle() }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(viewModel.title)
                            .font(.semibold16)
                            .foregroundStyle(Color.textDarkest)
                            .multilineTextAlignment(.leading)
                        Image.chevronDown
                            .scaledIcon(size: 16)
                            .foregroundStyle(Color.textDark)
                            .rotationEffect(isExpanded ? .degrees(180) : .zero)
                            .accessibilityHidden(true)
                    }
                    if let note = viewModel.noteOfClosedRow, !isExpanded {
                        Text(note)
                            .font(.regular14)
                            .foregroundStyle(Color.textDark)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(expandedHint)

            // An open row has the same steps with their words.
            if !isExpanded {
                ForEach(viewModel.ratingViewModels) { rating in
                    RubricStepButton(viewModel: rating, criterion: viewModel.title)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var shouldShowPointsScoreInput: Bool {
        if viewModel.shouldShowRubricRatings {
            return viewModel.hideRubricPoints == false
        } else {
            return viewModel.hideRubricPoints == false && isExpanded == false
        }
    }
}

private extension View {
    func folded(_ isFolded: Bool) -> some View {
        frame(height: isFolded ? 0 : nil, alignment: .top)
            .clipped()
            .allowsHitTesting(!isFolded)
            .accessibilityHidden(isFolded)
    }
}

#if DEBUG

#Preview {

    let env = PreviewEnvironment()
    let context = env.database.viewContext
    let assignment = Assignment(context: context)
        .with { assignment in
            assignment.id = "234"
            assignment.hideRubricPoints = true
            assignment.freeFormCriterionCommentsOnRubric = false
            assignment.rubric = [
                CDRubricCriterion(context: context).with({ cret in
                    cret.points = 12
                    cret.shortDescription = "Effective Use of Space"
                    cret.longDescription = "Great use of space to show depth with use of foreground, middleground, and background."
                    cret.id = "1"
                    cret.assignmentID = "234"
                    cret.ratings = [
                        CDRubricRating(context: context).with({ rating in
                            rating.id = "11"
                            rating.points = 2
                            rating.shortDescription = "Poor"
                            rating.longDescription = "Comprehensive, insightful, and relevant. Information is completely accurate."
                        }),
                        CDRubricRating(context: context).with({ rating in
                            rating.id = "22"
                            rating.points = 3
                            rating.shortDescription = "Good"
                            rating.longDescription = "Comprehensive, insightful, and relevant. Information is completely accurate."
                        }),
                        CDRubricRating(context: context).with({ rating in
                            rating.id = "33"
                            rating.points = 4
                            rating.shortDescription = "Very Good"
                            rating.longDescription = "Comprehensive, insightful, and relevant. Information is completely accurate."
                        }),
                        CDRubricRating(context: context).with({ rating in
                            rating.id = "44"
                            rating.points = 5
                            rating.shortDescription = "Excellent"
                            rating.longDescription = "Comprehensive, insightful, and relevant. Information is completely accurate."
                        })
                    ]
                })
            ]
        }

    let submission = Submission(context: env.database.viewContext).with { sub in
        sub.assignment = assignment
    }

    let interactor = RubricGradingInteractorPreview()

    let model = {

        let model = RubricsViewModel(
            assignment: assignment,
            submission: submission,
            interactor: interactor,
            router: env.router
        ).criterionViewModels.first!

        model.ratingViewModels.last?.isSelected = true
        model.userComment = "Content is perfectly placed, highly relevant, and enhances clarity. Shows strong understanding of audience and purpose."
        model.userRatingBubble = .init(
            title: "Excellent",
            subtitle: "Comprehensive, insightful, and relevant. Information is completely accurate."
        )

        return model
    }()

    VStack {
        RubricCriterionView(
            viewModel: model
        )
    }
    .padding(16)
    .background(Color.backgroundLight)
    .environment(\.appEnvironment, env)
}

#endif
