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

final class PDFFindSessionTests: CoreTestCase {

    // MARK: - Text of a page

    func test_ranges_withArabic_shouldFindWordsAsTyped() {
        // WHEN the text has vowel signs and shadda
        XCTAssertEqual(matches(of: "كتاب", in: "قَرَأَ الكِتَابَ"), ["كِتَابَ"])
        XCTAssertEqual(matches(of: "معلم", in: "المُعَلِّم"), ["مُعَلِّم"])

        // WHEN the query has vowel signs and the text has none
        XCTAssertEqual(matches(of: "كِتَاب", in: "هذا كتاب"), ["كتاب"])

        // WHEN lam and alef are stored as one joined sign
        XCTAssertEqual(matches(of: "الأول", in: "الدرس ا\u{FEF7}ول"), ["ا\u{FEF7}ول"])
        XCTAssertEqual(matches(of: "سلام", in: "س\u{FEFC}م"), ["س\u{FEFC}م"])

        // WHEN letters are stored in the form that they have inside a word
        XCTAssertEqual(matches(of: "كتب", in: "\u{FEDB}\u{FE98}\u{FE90}"), ["\u{FEDB}\u{FE98}\u{FE90}"])

        // WHEN alef has another form
        XCTAssertEqual(matches(of: "احمد", in: "أحمد"), ["أحمد"])
        XCTAssertEqual(matches(of: "أيمان", in: "إيمان"), ["إيمان"])
        XCTAssertEqual(matches(of: "القران", in: "ٱلقرآن"), ["ٱلقرآن"])

        // WHEN the last ya has no dots
        XCTAssertEqual(matches(of: "في", in: "فى"), ["فى"])
    }

    func test_ranges_withSwedish_shouldKeepLettersApart() {
        XCTAssertEqual(matches(of: "för", in: "for för FÖR"), ["för", "FÖR"])
        XCTAssertEqual(matches(of: "a", in: "å ä"), [])

        // WHEN the file stores the letter and its dots as two signs
        XCTAssertEqual(matches(of: "för", in: "fo\u{0308}r"), ["fo\u{0308}r"])
    }

    func test_ranges_whenWordsAreOnTwoLines_shouldFindThem() {
        XCTAssertEqual(matches(of: "två ord", in: "här är två\nord"), ["två\nord"])
    }

    func test_ranges_whenQueryIsBlank_shouldBeEmpty() {
        XCTAssertEqual(matches(of: " ", in: "some text"), [])
    }

    // MARK: - Session

    func test_performSearch_shouldFindOnAllPagesAndStepRound() throws {
        let pdfView = PDFView(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
        pdfView.document = try makeDocument(pages: ["some word", "other", "word and word"])
        let updated = expectation(description: "updated")
        updated.assertForOverFulfill = false
        var updateCount = 0
        let testee = PDFFindSession(pdfView: pdfView) {
            updateCount += 1
            updated.fulfill()
        }

        testee.performSearch(query: "word", options: nil)
        wait(for: [updated], timeout: 5)

        XCTAssertEqual(testee.resultCount, 3)
        XCTAssertEqual(testee.highlightedResultIndex, 0)
        XCTAssertEqual(pdfView.highlightedSelections?.map(\.string), ["word", "word", "word"])

        testee.highlightNextResult(in: .backward)
        XCTAssertEqual(testee.highlightedResultIndex, 2)
        XCTAssertEqual(updateCount, 2)
        XCTAssertEqual(pdfView.highlightedSelections?.last?.color, .systemOrange)
        XCTAssertEqual(pdfView.highlightedSelections?.first?.color, .systemYellow)

        testee.highlightNextResult(in: .forward)
        XCTAssertEqual(testee.highlightedResultIndex, 0)

        testee.invalidateFoundResults()
        XCTAssertEqual(testee.resultCount, 0)
        XCTAssertEqual(testee.highlightedResultIndex, NSNotFound)
    }

    // MARK: - Private helpers

    private func matches(of query: String, in text: String) -> [String] {
        SearchablePDFText(text).ranges(of: query, options: nil).map { (text as NSString).substring(with: $0) }
    }

    private func makeDocument(pages: [String]) throws -> PDFDocument {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 300, height: 400)).pdfData { context in
            for text in pages {
                context.beginPage()
                (text as NSString).draw(at: CGPoint(x: 20, y: 20), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
            }
        }
        return try XCTUnwrap(PDFDocument(data: data))
    }
}
