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

final class SelectableTextTests: CoreTestCase {

    private static let text = "some words that need more than one line on a phone, and then some more words"

    private var hostWindow: UIWindow!

    override func setUp() {
        super.setUp()
        hostWindow = .init(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
    }

    override func tearDown() {
        hostWindow.isHidden = true
        hostWindow.rootViewController = nil
        hostWindow = nil
        super.tearDown()
    }

    func test_text_whenPlaceAndWidthChange_shouldShowAllLines() throws {
        let host = UIHostingController(rootView: makeView(width: 100, top: 0))
        hostWindow.rootViewController = host
        hostWindow.isHidden = false

        // The first is small. A part of a point at the top moves the frame to other pixels.
        for width in [100, 370, 160.5, 402, 233.3] as [CGFloat] {
            for top in [0, 0.2, 0.5, 100.4] as [CGFloat] {
                host.rootView = makeView(width: width, top: top)
                host.view.setNeedsLayout()
                host.view.layoutIfNeeded()

                let textView = try XCTUnwrap(findTextView(in: host.view))
                XCTAssertEqual(textView.bounds.width, width, accuracy: 1)
                assertShowsAllLines(textView, "width \(width), top \(top)")
            }
        }
    }

    // MARK: - Private helpers

    private func makeView(width: CGFloat, top: CGFloat) -> AnyView {
        AnyView(
            VStack(spacing: 0) {
                Color.clear.frame(height: top)
                SelectableText(text: Self.text, font: .regular16, lineHeight: .fit, textColor: .textDarkest)
                    .frame(width: width)
                Spacer(minLength: 0)
            }
        )
    }

    private func findTextView(in view: UIView) -> UITextView? {
        if let textView = view as? UITextView { return textView }
        return view.subviews.lazy.compactMap { self.findTextView(in: $0) }.first
    }

    private func assertShowsAllLines(_ textView: UITextView, _ message: String, line: UInt = #line) {
        let neededHeight = textView.sizeThatFits(CGSize(width: textView.bounds.width, height: .greatestFiniteMagnitude)).height
        XCTAssertGreaterThanOrEqual(textView.bounds.height, neededHeight, message, line: line)

        textView.layoutIfNeeded()
        let layoutManager = textView.layoutManager
        layoutManager.ensureLayout(for: textView.textContainer)
        let shownGlyphs = layoutManager.glyphRange(for: textView.textContainer)
        XCTAssertEqual(shownGlyphs.length, layoutManager.numberOfGlyphs, message, line: line)
        let shownRect = layoutManager.boundingRect(forGlyphRange: shownGlyphs, in: textView.textContainer)
        XCTAssertLessThanOrEqual(shownRect.maxY, textView.bounds.height, message, line: line)
    }
}
