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

/// The sizes in the card of a class.
struct HomeroomCardLayout: Equatable {

    let width: CGFloat
    /// The window has room for cards beside each other. Then the pictures are larger, and all cards of a row are equally high.
    let isWide: Bool

    /// The names of the courses in the letters for accessibility have no room under small pictures, on a phone and on an iPad. So the courses
    /// are rows then, one under the other.
    static func hasCourseRows(at textSize: DynamicTypeSize) -> Bool { textSize.isAccessibilitySize }
    static let pictureInRow = CGSize(width: 56, height: 29)

    /// Wide: as high as the drawn pictures of the classes (1200 x 514) need it, so that nothing of them is cut off.
    var pictureHeight: CGFloat {
        isWide ? (width * 514 / 1200).rounded() : 92
    }

    /// Wide: up to three courses fill the row together. One or two have the same size, and are not stretched.
    func coursePicture(courseCount: Int) -> CGSize {
        let narrow = CGSize(width: CourseTile.pictureWidth(courseCount: courseCount, cardWidth: width), height: 56)
        guard isWide, courseCount <= 3 else { return narrow }
        let courseWidth = ((width - 2 * CourseTile.margin - 2 * CourseTile.spacing) / 3).rounded(.down)
        return CGSize(width: courseWidth, height: (courseWidth * 56 / 108).rounded())
    }
}
