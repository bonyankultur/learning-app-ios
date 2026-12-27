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

struct RubricsView: View {
    @ObservedObject var viewModel: RubricsViewModel
    /// For a recording: criteria with two steps are rows of one card, and the sum stands above them.
    var isCompact = false
    /// False if the next part begins with a line and some room of its own.
    var endsWithLine = true
    /// Scrolls until the whole field of a note is above the keyboard.
    var showField: (_ id: String, _ isKeyboardOpening: Bool) -> Void = { _, _ in }

    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.appEnvironment) var env
    @Environment(\.viewController) var controller

    var body: some View {
        let isOneCard = isCompact && viewModel.criterionViewModels.allSatisfy(\.hasTwoShortSteps)

        VStack {
            if !isCompact { AUI.Divider() }

            // The sum goes under the title before it would break.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    title
                    sum
                }
                VStack(alignment: .leading, spacing: 2) {
                    title
                    sum
                }
            }
            .paddingStyle(set: .standardCell)

            VStack(spacing: isOneCard ? 0 : 16) {
                ForEach(viewModel.criterionViewModels) { criterion in
                    RubricCriterionView(
                        viewModel: criterion,
                        isCompact: isCompact,
                        isShadowVisible: !isOneCard,
                        showField: showField
                    )
                    if isOneCard, criterion.id != viewModel.criterionViewModels.last?.id {
                        AUI.Divider(.padded)
                    }
                }
            }
            .background {
                if isOneCard {
                    Color.clear.elevation(.cardLarge, background: Color.backgroundLightestElevated)
                }
            }
            .padding(.horizontal, 16)
            .onAppear {
                viewModel.controller = controller
            }

            Spacer().frame(height: endsWithLine ? 32 : 16)

            if endsWithLine { AUI.Divider() }
        }
        .background(isCompact ? Color.backgroundLightest : Color.backgroundLight)
    }

    private var title: some View {
        Text("Rubric", bundle: .teacher)
            .font(.semibold16)
            .foregroundColor(.textDarkest)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var sum: some View {
        if isCompact, let sum = viewModel.sum {
            Text(sum)
                .font(.regular16)
                .foregroundStyle(Color.textDark)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityLabel(viewModel.accessibleSum ?? sum)
        }
    }
}

#if DEBUG

#Preview {
    let env = PreviewEnvironment()
    let context = env.database.viewContext
    let assignment = Assignment(context: context)
        .with { assignment in

            assignment.id = "234"
            assignment.rubricPointsPossible = 10
            assignment.rubric = [
                CDRubricCriterion(context: context).with({ cret in
                    cret.points = 10
                    cret.shortDescription = "Effective Use of Space"
                    cret.assignmentID = "234"
                    cret.ratings = [
                        CDRubricRating(context: context).with({ rating in
                            rating.points = 2
                        }),
                        CDRubricRating(context: context).with({ rating in
                            rating.points = 3
                        }),
                        CDRubricRating(context: context).with({ rating in
                            rating.points = 4
                        }),
                        CDRubricRating(context: context).with({ rating in
                            rating.points = 56
                        })
                    ]
                }),
                CDRubricCriterion(context: context).with({ cret in
                    cret.points = 10
                    cret.shortDescription = "Rubric default empty"
                    cret.assignmentID = "234"
                    cret.criterionUseRange = true
                    cret.ratings = [
                        CDRubricRating(context: context).with({ rating in
                            rating.points = 2
                            rating.shortDescription = "Good"
                        }),
                        CDRubricRating(context: context).with({ rating in
                            rating.points = 3
                            rating.shortDescription = "Very good"
                        }),
                        CDRubricRating(context: context).with({ rating in
                            rating.points = 4
                            rating.shortDescription = "Excellent"
                        })
                    ]
                }),
                CDRubricCriterion(context: context).with({ cret in
                    cret.points = 10
                    cret.shortDescription = "Content Placing"
                    cret.longDescription = "Long Effective Use of Space"
                    cret.assignmentID = "234"
                    cret.ratings = [
                        CDRubricRating(context: context).with({ rating in
                            rating.points = 2
                            rating.shortDescription = "33 33333"
                            rating.longDescription = "Excellent"
                        }),
                        CDRubricRating(context: context).with({ rating in
                            rating.points = 3
                            rating.shortDescription = "34-23"
                        }),
                        CDRubricRating(context: context).with({ rating in
                            rating.points = 4
                            rating.shortDescription = "34-23"
                        }),
                        CDRubricRating(context: context).with({ rating in
                            rating.points = 56
                            rating.shortDescription = "34-23"
                        })
                    ]
                }),
                CDRubricCriterion(context: context).with({ cret in
                    cret.points = 10
                    cret.shortDescription = "Score attribution"
                    cret.assignmentID = "234"
                    cret.ratings = [
                        CDRubricRating(context: context).with({ rating in
                            rating.points = 2
                        }),
                        CDRubricRating(context: context).with({ rating in
                            rating.points = 3
                        }),
                        CDRubricRating(context: context).with({ rating in
                            rating.points = 4
                        }),
                        CDRubricRating(context: context).with({ rating in
                            rating.points = 56
                        })
                    ]
                })
            ]
        }

    let submission = Submission(context: env.database.viewContext)

    let model = {
        let rubrics = RubricsViewModel(
            assignment: assignment,
            submission: submission,
            interactor: RubricGradingInteractorPreview(),
            router: env.router
        )

        rubrics.criterionViewModels[1].userComment = "Content is perfectly placed, highly relevant, and enhances clarity. Shows strong understanding of audience and purpose."

        return rubrics
    }()

    BaseScreen(
        state: .data,
        config: .init(
            refreshable: false,
            emptyPandaConfig: .init(
                scene: SpacePanda(),
                title: String(localized: "Moderated Grading Unsupported", bundle: .teacher)
            )
        )
    ) { _ in
        RubricsView(viewModel: model)
            .padding(.bottom, 16)
    }
    .environment(\.appEnvironment, env)
}

#endif
