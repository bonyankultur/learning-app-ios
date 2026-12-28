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
    let layout: HomeroomCardLayout

    @Environment(\.appEnvironment) private var env
    @Environment(\.viewController) private var controller
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            homeroomButton
            if !courses.isEmpty {
                if HomeroomCardLayout.hasCourseRows(at: dynamicTypeSize) {
                    courseRows
                } else {
                    courseList
                }
            }
        }
        .frame(width: layout.width, alignment: .leading)
        // The grid offers each card the height of its row.
        .frame(maxHeight: layout.isWide ? .infinity : nil, alignment: .top)
        .background(Color.backgroundLightest)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.borderMedium, lineWidth: 1 / displayScale))
    }

    private var homeroomButton: some View {
        Button {
            open(homeroom)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                CardImage(card: homeroom, width: layout.width, height: layout.pictureHeight)
                    .overlay(alignment: .topLeading) {
                        // The courses show their own results. A class without courses shows its own.
                        if courses.isEmpty { ResultMark(card: homeroom).padding(4) }
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(homeroom.shortName)
                        .font(.semibold18)
                        .foregroundStyle(Color.textDarkest)
                    if let timeText = homeroom.timeText {
                        Text(timeText)
                            .font(.regular14)
                            .foregroundStyle(Color.textDark)
                    }
                }
                .multilineTextAlignment(.leading)
                // The card shares its height out, and a tiny bit too little takes a whole line away.
                .fixedSize(horizontal: false, vertical: true)
                .padding(16)
            }
            // Without courses, the white part below opens the class too.
            .frame(maxHeight: layout.isWide && courses.isEmpty ? .infinity : nil, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .identifier("Dashboard.HomeroomCard.homeroomButton")
    }

    private var courseList: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: CourseTile.spacing) {
                ForEach(courses, id: \.id) { course in
                    Button {
                        open(course)
                    } label: {
                        CourseTile(card: course, picture: layout.coursePicture(courseCount: courses.count))
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .identifier("Dashboard.HomeroomCard.courseButton")
                }
            }
            .padding(.horizontal, CourseTile.margin)
        }
        .padding(.bottom, 16)
    }

    private var courseRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(courses, id: \.id) { course in
                Button {
                    open(course)
                } label: {
                    CourseRow(card: course)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .identifier("Dashboard.HomeroomCard.courseButton")
            }
        }
        .padding(.horizontal, CourseTile.margin)
        .padding(.bottom, 16)
    }

    private func open(_ card: DashboardCard) {
        env.router.route(to: "/courses/\(card.id)?contextColor=\(card.color.hexString.dropFirst())", from: controller)
    }
}

private struct CourseRow: View {
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @ObservedObject var card: DashboardCard

    var body: some View {
        HStack(spacing: 12) {
            CardImage(card: card, width: HomeroomCardLayout.pictureInRow.width, height: HomeroomCardLayout.pictureInRow.height)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            Text(card.shortName)
                .font(.regular14)
                .foregroundStyle(Color.textDarkest)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            ResultMark(card: card)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

struct CourseTile: View {

    static let spacing: CGFloat = 8
    static let margin: CGFloat = 16

    @ObservedObject var card: DashboardCard
    let picture: CGSize

    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Three courses fit into the card of a small phone. Else the last picture is cut so little that it looks like a fault, and not like a
    /// row that goes on. With more courses the row scrolls in any case.
    static func pictureWidth(courseCount: Int, cardWidth: CGFloat) -> CGFloat {
        let full: CGFloat = 108
        guard (1...3).contains(courseCount) else { return full }
        let count = CGFloat(courseCount)
        return min(full, ((cardWidth - 2 * margin - (count - 1) * spacing) / count).rounded(.down))
    }

    var body: some View {
        let font = UIFont.scaledNamedFont(.regular14)
        let fit = CourseNameFit(name: card.shortName, font: font, pictureWidth: picture.width)
        VStack(alignment: .leading, spacing: 4) {
            CardImage(card: card, width: picture.width, height: picture.height)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(alignment: .topLeading) { ResultMark(card: card) }
            Text(card.shortName)
                .font(Font(font.withSize(font.pointSize * fit.scale)))
                .foregroundStyle(Color.textDarkest)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: fit.width, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Room for the name of a course under its picture. SwiftUI cuts a word that is wider than its place, also when smaller letters would fit.
/// So the letters get smaller first, but not below 80 %, and after that the place gets wider.
struct CourseNameFit: Equatable {
    let scale: CGFloat
    let width: CGFloat

    init(name: String, font: UIFont, pictureWidth: CGFloat) {
        let widestWord = name
            .split(whereSeparator: \.isWhitespace)
            .map { String($0).size(withAttributes: [.font: font]).width }
            .max() ?? 0
        // One point is for rounding.
        let room = pictureWidth - 1
        scale = widestWord > room ? max(0.8, room / widestWord) : 1
        width = max(pictureWidth, (widestWord * scale).rounded(.up) + 1)
    }
}

/// The student's result on a picture. Without a result there is no mark, because an empty one looks like a button.
private struct ResultMark: View {

    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @ObservedObject var card: DashboardCard

    var body: some View {
        if let grade = card.course?.gradeOnCard, !card.isTeacherEnrollment {
            Text(verbatim: grade)
                .font(.bold12)
                .foregroundStyle(Color(card.color))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.backgroundLightest))
                .padding(6)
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
