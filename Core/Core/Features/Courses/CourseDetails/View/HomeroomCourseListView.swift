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

/// The courses of a class, on the page of the class.
struct HomeroomCourseListView: View {

    let courses: [DashboardCard]
    /// Small children have subjects, as in school. The others have courses.
    var isForSmallChildren = false

    @Environment(\.appEnvironment) private var env
    @Environment(\.viewController) private var controller
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            title
                .font(.semibold14)
                .foregroundStyle(Color.textDark)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Color.backgroundLight)
                .accessibilityAddTraits(.isHeader)
            Divider()
            ForEach(courses, id: \.id) { course in
                Button {
                    env.router.route(to: "/courses/\(course.id)?contextColor=\(course.color.hexString.dropFirst())", from: controller)
                } label: {
                    row(course)
                }
                .buttonStyle(.plain)
                .identifier("HomeroomDetails.courseButton")
                Divider()
            }
        }
    }

    private var title: Text {
        isForSmallChildren ? Text("Subjects", bundle: .core) : Text("Courses", bundle: .core)
    }

    private func row(_ course: DashboardCard) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Color(course.color)
                if let url = course.imageURL {
                    RemoteImage(url, width: 56, height: 44)
                }
            }
            .frame(width: 56, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .accessibilityHidden(true)
            Text(course.shortName)
                .font(.regular17)
                .foregroundStyle(Color.textDarkest)
                .frame(maxWidth: .infinity, alignment: .leading)
            AUI.DisclosureIndicator()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
