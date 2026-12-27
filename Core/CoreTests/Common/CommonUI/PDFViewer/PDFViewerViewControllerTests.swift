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

import PDFKit
import XCTest
@testable import Core

final class PDFViewerViewControllerTests: CoreTestCase {

    private var url: URL!

    override func setUp() {
        super.setUp()
        url = URL.Directories.temporary.appendingPathComponent("\(UUID.string).pdf")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url)
        url = nil
        super.tearDown()
    }

    func test_init_whenFileIsNotPDF_shouldBeNil() throws {
        try Data("some text".utf8).write(to: url)

        XCTAssertNil(PDFViewerViewController(url: url, env: environment))
    }

    func test_pageLabel_shouldShowCurrentPageAndPageCount() throws {
        let testee = try makeViewer(pageCount: 3)

        XCTAssertEqual(testee.pageLabel.text, "1 / 3")
        XCTAssertEqual(testee.pageLabel.accessibilityLabel, "Page")
        XCTAssertEqual(testee.pageLabel.accessibilityValue, "1 of 3")
    }

    func test_scaleFactor_whenPageIsWiderThanScreen_shouldFitWidth() throws {
        let testee = try makeViewer(pageCount: 2, pageSize: CGSize(width: 600, height: 800))

        XCTAssertLessThanOrEqual(testee.pdfView.scaleFactor, 0.5)
        XCTAssertEqual(testee.pdfView.scaleFactor, testee.pdfView.scaleFactorForSizeToFit, accuracy: 0.001)
    }

    func test_link_shouldOpenThroughRouter() throws {
        let testee = try makeViewer(pageCount: 2)
        let link = try XCTUnwrap(URL(string: "https://some.host/courses/42"))

        testee.pdfViewWillClick(onLink: testee.pdfView, with: link)

        XCTAssertEqual(router.lastRoutedTo(link), true)
        XCTAssertNil(router.lastUserInfo)
    }

    func test_link_whenThePDFIsOfAStudent_shouldSayItToTheNextPage() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "instructure", withExtension: "pdf"))
        let testee = try XCTUnwrap(PDFViewerViewController(url: url, userInfoOfLinks: StudentFile.userInfoOfLinks, env: environment))

        testee.pdfViewWillClick(onLink: testee.pdfView, with: .make("https://some.host/files/42"))

        XCTAssertNotNil(router.lastUserInfo?[StudentFile.routeKey])
    }

    func test_searchBarGround_shouldBeDarkOnlyInDarkMode() throws {
        let testee = try makeViewer(pageCount: 1)
        let light = UITraitCollection(userInterfaceStyle: .light)
        let colour = try XCTUnwrap(testee.searchBarGround.backgroundColor)

        XCTAssertEqual(colour.hexString(for: .dark), UIColor.backgroundLightest.hexString(for: .dark))
        XCTAssertEqual(colour.resolvedColor(with: light).cgColor.alpha, 0)
        // Without a keyboard it covers nothing.
        XCTAssertEqual(testee.searchBarGround.frame.height, 0, accuracy: 0.5)
        XCTAssertEqual(testee.searchBarGround.isUserInteractionEnabled, false)
    }

    // MARK: - Private helpers

    private func makeViewer(pageCount: Int, pageSize: CGSize = CGSize(width: 300, height: 400)) throws -> PDFViewerViewController {
        try UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize)).writePDF(to: url) { context in
            (0..<pageCount).forEach { _ in context.beginPage() }
        }
        let viewer = try XCTUnwrap(PDFViewerViewController(url: url, env: environment))
        viewer.view.frame = CGRect(x: 0, y: 0, width: 300, height: 400)
        viewer.view.layoutIfNeeded()
        return viewer
    }
}
