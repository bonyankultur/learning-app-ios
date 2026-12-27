//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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

import XCTest

class StringExtensionsTests: XCTestCase {

    func testPathComponentReplacement() {
        let path1 = "/courses/1234/assignments/123"
        XCTAssertEqual(path1.replacingPathComponent(of: "123", with: "567"), "/courses/1234/assignments/567")

        let path2 = "courses/734/assignments/123/submissions/47345"
        XCTAssertEqual(path2.replacingPathComponent(of: "734", with: "898"), "courses/898/assignments/123/submissions/47345")

        let path3 = "//courses/cid_123/assignments/123/submissions/56545"
        XCTAssertEqual(path3.replacingPathComponent(of: "123", with: "565"), "//courses/cid_123/assignments/565/submissions/56545")
    }

    func testRemovingXMLEscaping() {
        XCTAssertEqual("&lt;&gt;&amp;&apos;&quot;".removingXMLEscaping, "<>&'\"")
        XCTAssertEqual("ltilaunch?custom_productId=1&amp;custom_resourceid=2&amp;type=3".removingXMLEscaping, "ltilaunch?custom_productId=1&custom_resourceid=2&type=3")
        XCTAssertEqual("<>&'\"".removingXMLEscaping, "<>&'\"")
        XCTAssertEqual("&amp=&gt;".removingXMLEscaping, "&amp=>")
    }

    func testContainsNumbers() {
        XCTAssertFalse("".containsNumber)
        XCTAssertFalse("test".containsNumber)
        XCTAssertTrue("123".containsNumber)
        XCTAssertTrue("test123".containsNumber)
    }

    func testContainsLetter() {
        XCTAssertFalse("".containsLetter)
        XCTAssertFalse("123-+.</@#$*".containsLetter)
        XCTAssertTrue("A".containsLetter)
        XCTAssertTrue("C+".containsLetter)
        XCTAssertTrue("B-".containsLetter)
    }

    func testContainsOnlyNumbers() {
        XCTAssertFalse("test".containsOnlyNumbers)
        XCTAssertFalse("test123".containsOnlyNumbers)
        XCTAssertFalse("-123".containsOnlyNumbers)
        XCTAssertTrue("".containsOnlyNumbers)
        XCTAssertTrue("123".containsOnlyNumbers)
    }

    func testIsNotEmpty() {
        XCTAssertFalse("".isNotEmpty)
        XCTAssertTrue("test".isNotEmpty)
    }

    func testNilIfEmpty() {
        XCTAssertEqual("".nilIfEmpty, nil)
        XCTAssertEqual("test".nilIfEmpty, "test")
    }

    func test_number_shouldTakeTheCommaOfSwedishAndTheDot() {
        let swedish = Locale(identifier: "sv_SE")

        XCTAssertEqual("2,5".number(writtenIn: swedish), 2.5)
        XCTAssertEqual("0,5".number(writtenIn: swedish), 0.5)
        XCTAssertEqual("83,33".number(writtenIn: swedish), 83.33)
        XCTAssertEqual("2.5".number(writtenIn: swedish), 2.5)
        XCTAssertEqual("2.5".number(writtenIn: Locale(identifier: "en_US")), 2.5)
        XCTAssertEqual("some text".number(writtenIn: swedish), nil)
        XCTAssertEqual("".number(writtenIn: swedish), nil)
    }

    func test_number_whenTheRegionHasCommasBetweenThousands_shouldTakeOneCommaAsTheDecimalSign() {
        let english = Locale(identifier: "en_US")

        XCTAssertEqual("2,5".number(writtenIn: english), 2.5)
        XCTAssertEqual("0,5".number(writtenIn: english), 0.5)
        XCTAssertEqual("83,33".number(writtenIn: english), 83.33)
        XCTAssertEqual("1,000.5".number(writtenIn: english), 1000.5)
        XCTAssertEqual("1,000,000".number(writtenIn: english), 1000000)
        XCTAssertEqual("2,,5".number(writtenIn: english), nil)
        XCTAssertEqual("2,,5".number(writtenIn: Locale(identifier: "sv_SE")), nil)
    }

    func test_withoutThousandsSeparators() {
        let english = Locale(identifier: "en_US")

        XCTAssertEqual("1,234.5".withoutThousandsSeparators(locale: english), "1234.5")
        XCTAssertEqual("1\u{00a0}234,5".withoutThousandsSeparators(locale: Locale(identifier: "sv_SE")), "1234,5")
        XCTAssertEqual("some, text".withoutThousandsSeparators(locale: english), "some, text")
    }

    func testNSRange() {
        XCTAssertEqual("test".nsRange, NSRange(location: 0, length: 4))
    }

    func testExtractsIFrames() {
        let testHTML = "<iframe param=1>content</iframe><iframe></iframe>"

        let results = testHTML.extractiFrames()

        XCTAssertEqual(results.count, 2)
        XCTAssertEqual(results.first, "<iframe param=1>content</iframe>")
        XCTAssertEqual(results.last, "<iframe></iframe>")
    }

    func testDeletesPrefix() {
        XCTAssertEqual("Canvas1".deletingPrefix("Canvas"), "1")
        XCTAssertEqual("1Canvas1".deletingPrefix("Canvas"), "1Canvas1")
    }

    func testSHA256() {
        let text1 = "Some text 1"
        let text2 = "Some text 2"

        let hash1 = text1.sha256()
        let hash2 = text2.sha256()
        XCTAssertEqual(hash1 != hash2, true)
        XCTAssertEqual(hash1, text1.sha256())
    }

    func testJoinedForOptionalStrings() {
        var texts: [String?] = ["one", nil, "three"]
        XCTAssertEqual(texts.joined(separator: ","), "one,three")
        XCTAssertEqual(texts.joined(separator: ""), "onethree")

        texts = ["1", "", "3"]
        XCTAssertEqual(texts.joined(separator: ","), "1,,3")

        texts = ["3"]
        XCTAssertEqual(texts.joined(separator: ","), "3")

        texts = []
        XCTAssertEqual(texts.joined(separator: "."), "")
    }

    func testAccessibilityJoined() {
        var texts: [String?] = ["one", nil, "three"]
        XCTAssertEqual(texts.accessibilityJoined(), "one, three")

        texts = ["1", "", "3"]
        XCTAssertEqual(texts.accessibilityJoined(), "1, , 3")

        texts = ["3"]
        XCTAssertEqual(texts.accessibilityJoined(), "3")

        texts = []
        XCTAssertEqual(texts.accessibilityJoined(), "")
    }

    func test_withoutFullStop() {
        XCTAssertEqual("name 1, name G.".withoutFullStop, "name 1, name G")
        XCTAssertEqual("name G. and name 2".withoutFullStop, "name G. and name 2")
        XCTAssertEqual("".withoutFullStop, "")
    }

    func testIsNilOrEmpty() {
        XCTAssertEqual((nil as String?).isNilOrEmpty, true)
        XCTAssertEqual(("" as String?).isNilOrEmpty, true)
        XCTAssertEqual(("a" as String?).isNilOrEmpty, false)
    }
}
