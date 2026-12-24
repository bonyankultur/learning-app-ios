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

/// A class on the dashboard, with its courses inside the card. The class and each course open their own page.
struct HomeroomCardView: View {

    @ObservedObject var homeroom: DashboardCard
    let courses: [DashboardCard]
    let width: CGFloat

    @Environment(\.appEnvironment) private var env
    @Environment(\.viewController) private var controller
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            homeroomButton
            if !courses.isEmpty {
                courseList
            }
        }
        .frame(width: width, alignment: .leading)
        .background(Color.backgroundLightest)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.borderMedium, lineWidth: 1 / displayScale))
    }

    private var homeroomButton: some View {
        Button {
            open(homeroom)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                CardImage(card: homeroom, width: width, height: 92)
                    .overlay(alignment: .topLeading) {
                        // The courses show their own results. A class without courses shows its own.
                        if courses.isEmpty { ResultMark(card: homeroom).padding(4) }
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(homeroom.shortName)
                        .font(.semibold18)
                        .foregroundStyle(Color.textDarkest)
                    // The school writes the day and the time in the course's own description.
                    if let description = homeroom.course?.publicDescription?.nilIfEmpty ?? homeroom.term {
                        Text(description)
                            .font(.regular14)
                            .foregroundStyle(Color.textDark)
                    }
                }
                .multilineTextAlignment(.leading)
                .padding(16)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .identifier("Dashboard.HomeroomCard.homeroomButton")
    }

    private var courseList: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(courses, id: \.id) { course in
                    Button {
                        open(course)
                    } label: {
                        CourseTile(card: course)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .identifier("Dashboard.HomeroomCard.courseButton")
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 16)
    }

    private func open(_ card: DashboardCard) {
        env.router.route(to: "/courses/\(card.id)?contextColor=\(card.color.hexString.dropFirst())", from: controller)
    }
}

private struct CourseTile: View {

    @ObservedObject var card: DashboardCard

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CardImage(card: card, width: 108, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(alignment: .topLeading) { ResultMark(card: card) }
            Text(card.shortName)
                .font(.regular14)
                .foregroundStyle(Color.textDarkest)
                .lineLimit(1)
        }
        .frame(width: 108, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// The student's result on a picture. A teacher has no result of their own.
private struct ResultMark: View {

    @ObservedObject var card: DashboardCard

    var body: some View {
        if let course = card.course, !card.isTeacherEnrollment {
            let hasResult = !course.displayGrade.isLocalizedNA
            Text(verbatim: hasResult ? course.displayGrade : "–")
                .font(.semibold12)
                .foregroundStyle(Color(card.color))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.backgroundLightest))
                .padding(6)
                .accessibilityLabel(hasResult ? Text(course.displayGrade) : Text("Not Graded", bundle: .core))
        }
    }
}

private struct CardImage: View {

    @ObservedObject var card: DashboardCard
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack {
            Color(card.color)
            if let url = card.imageURL {
                RemoteImage(url, width: width, height: height)
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .accessibilityHidden(true)
    }
}
