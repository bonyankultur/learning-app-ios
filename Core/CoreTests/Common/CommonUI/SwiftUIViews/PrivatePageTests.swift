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
import TestsFoundation
import XCTest

final class PrivatePageTests: CoreTestCase {

    func test_page_shouldBeCoveredBeforeTheAppGoesToTheBackground() throws {
        window.rootViewController = UIHostingController(rootView: Text(verbatim: "some text").keepsContentPrivate())
        waitUntil(5, shouldFail: true) { mark != nil }
        let testee = try XCTUnwrap(mark)
        XCTAssertNil(testee.cover)

        // WHEN
        NotificationCenter.default.post(name: UIApplication.willResignActiveNotification, object: nil)
        // THEN
        let cover = try XCTUnwrap(testee.cover)
        XCTAssertEqual(window.subviews.last, cover)
        XCTAssertEqual(cover.frame, window.bounds)
        XCTAssertEqual(cover.backgroundColor, .backgroundLightest)

        // WHEN
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        // THEN
        XCTAssertNil(testee.cover)
        XCTAssertNil(cover.superview)
    }

    func test_page_whenItOpensWhileThePersonLeavesTheApp_shouldBeCovered() throws {
        window.rootViewController = UIHostingController(rootView: Text(verbatim: "some text").keepsContentPrivate())
        waitUntil(5, shouldFail: true) { mark != nil }
        let testee = try XCTUnwrap(mark)

        testee.coverPage(ifNotActive: .foregroundActive)
        testee.coverPage(ifNotActive: nil)
        XCTAssertNil(testee.cover)

        testee.coverPage(ifNotActive: .foregroundInactive)
        XCTAssertNotNil(testee.cover)
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        XCTAssertNil(testee.cover)
    }

    func test_cover_whenThePageCloses_shouldGo() throws {
        window.rootViewController = UIHostingController(rootView: Text(verbatim: "some text").keepsContentPrivate())
        waitUntil(5, shouldFail: true) { mark != nil }
        NotificationCenter.default.post(name: UIApplication.willResignActiveNotification, object: nil)
        let cover = try XCTUnwrap(mark?.cover)

        window.rootViewController = UIViewController()

        waitUntil(5, shouldFail: true) { cover.superview == nil }
    }

    // MARK: - Private helpers

    private var mark: PrivatePageMarkView? {
        window.findAllSubviews(ofType: PrivatePageMarkView.self).first
    }
}
