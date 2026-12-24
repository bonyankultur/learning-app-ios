//
// This file is part of a modified copy of Canvas.
// Copyright (C) 2026-present  The contributors of this copy.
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

/// The top of the page of a class or a course: its picture, a line in its colour, its name, and its class and term.
struct CoursePageHeaderView: View {

    @ObservedObject var viewModel: CourseDetailsHeaderViewModel
    let width: CGFloat

    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let pictureHeight: CGFloat = 128

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            picture
            Color(viewModel.courseColor)
                .frame(height: 3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(viewModel.courseName)
                    .font(.bold24)
                    .foregroundStyle(Color.textDarkest)
                    .accessibilityAddTraits(.isHeader)
                    .identifier("course-details.title-lbl")
                Text(viewModel.classAndTerm)
                    .font(.regular14)
                    .foregroundStyle(Color.textDark)
                    .identifier("course-details.subtitle-lbl")
                if let studentCount = viewModel.studentCount {
                    Text(studentCount)
                        .font(.regular14)
                        .foregroundStyle(Color.textDark)
                        .identifier("course-details.student-count-lbl")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
        }
        .frame(width: width)
        .background(Color.backgroundLightest)
    }

    private var picture: some View {
        ZStack {
            Color(viewModel.courseColor)
            if let url = viewModel.imageURL {
                RemoteImage(url, width: width, height: pictureHeight)
            }
        }
        .frame(width: width, height: pictureHeight)
        .clipped()
        .accessibilityHidden(true)
    }
}

#if DEBUG

#Preview {
    let course = Course.save(
        .make(name: "Class 1", term: .make(name: "Term 1")),
        in: AppEnvironment.shared.globalDatabase.viewContext
    )
    let viewModel = CourseDetailsHeaderViewModel()
    viewModel.courseUpdated(course)
    return CoursePageHeaderView(viewModel: viewModel, width: 402)
}

#endif
