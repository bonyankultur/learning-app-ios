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

@testable import Core
import SwiftUI
import XCTest

final class HomeroomCardViewTests: CoreTestCase {

    /// With the largest text on an iPad, the ages of this class were cut: "Lördagar 10:00 · 4…". The card had the height for both lines, but
    /// gave the text a little less. With a higher card beside it, there is room enough. So both must look the same.
    @MainActor
    func test_time_whenTheCardIsAsHighAsItsContent_shouldNotBeCut() throws {
        let card = makeCard(id: "1", name: "Junior 1", time: "Lördagar 10:00 · 4–7 år")
        let courses = ["Quran", "Arabiska", "Islamisk uppfostran"].enumerated().map { makeCard(id: ID("\($0.offset + 2)"), name: $0.element) }

        // The first one is the width on an iPad. In the others, the text also breaks if the test has letters of normal size.
        let cutWidths = try ([386] + Array(stride(from: 130, through: 180, by: 2))).filter { width in
            let alone = try makePicture(card, courses, width: width, hasHighCardBeside: false)
            let beside = try makePicture(card, courses, width: width, hasHighCardBeside: true)
            // Without the round corners at the lower end.
            let area = CGRect(x: 0, y: 0, width: width * 2, height: alone.height - 40)
            return try pixels(of: alone, in: area) != pixels(of: beside, in: area)
        }

        XCTAssertEqual(cutWidths, [])
    }

    // MARK: - Private helpers

    private func makeCard(id: ID, name: String, time: String? = nil) -> DashboardCard {
        Course.make(from: .make(id: id, public_description: time))
        return DashboardCard.save(.make(id: id, image: nil, shortName: name, term: nil), position: 0, in: databaseClient)
    }

    @MainActor
    private func makePicture(_ card: DashboardCard, _ courses: [DashboardCard], width: Int, hasHighCardBeside: Bool) throws -> CGImage {
        let columnCount = hasHighCardBeside ? 2 : 1
        let grid = DashboardGrid(itemIDs: Array(0..<columnCount), itemWidth: CGFloat(width), spacing: 16, columnCount: columnCount) { index in
            if index == 0 {
                HomeroomCardView(homeroom: card, courses: courses, layout: .init(width: CGFloat(width), isWide: true))
            } else {
                Color.clear.frame(height: 2000)
            }
        }
        let renderer = ImageRenderer(content: grid.environment(\.dynamicTypeSize, .accessibility5))
        renderer.scale = 2
        return try XCTUnwrap(renderer.cgImage)
    }

    private func pixels(of picture: CGImage, in area: CGRect) throws -> Data {
        try XCTUnwrap(picture.cropping(to: area).flatMap { UIImage(cgImage: $0).pngData() })
    }
}
