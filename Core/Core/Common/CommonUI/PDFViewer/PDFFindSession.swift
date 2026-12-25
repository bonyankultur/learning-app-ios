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
import UIKit

/// Finds text in a PDF for the search bar of the system.
///
/// `PDFView` has a search too, but it compares the letters exactly as the file stores them. An Arabic PDF often stores
/// joined letters as one sign and writes the vowel signs, so that search misses most words as a person types them.
final class PDFFindSession: UIFindSession {
    private weak var pdfView: PDFView?
    private var pages: [Int: SearchablePDFText] = [:]
    private var results: [PDFSelection] = []
    private var current: Int?
    /// Each new search gets a new number, and an older one that still runs then stops.
    private var searchNumber = 0
    private let didUpdate: () -> Void

    /// - parameter didUpdate: Runs after each search and each step, because the search bar must read "1 of 5" again.
    init(pdfView: PDFView, didUpdate: @escaping () -> Void) {
        self.pdfView = pdfView
        self.didUpdate = didUpdate
        super.init()
    }

    override var resultCount: Int { results.count }
    override var highlightedResultIndex: Int { current ?? NSNotFound }

    override func performSearch(query: String, options: UITextSearchOptions?) {
        searchNumber += 1
        search(for: query, options: options, page: 0, found: [], number: searchNumber)
    }

    override func highlightNextResult(in direction: UITextStorageDirection) {
        guard let current, results.isNotEmpty else { return }
        let step = direction == .backward ? results.count - 1 : 1
        highlight((current + step) % results.count)
        didUpdate()
    }

    override func invalidateFoundResults() {
        searchNumber += 1
        results = []
        current = nil
        pdfView?.highlightedSelections = nil
    }

    /// One page at a time, so that the app also answers during a search in a long document.
    private func search(for query: String, options: UITextSearchOptions?, page index: Int, found: [PDFSelection], number: Int) {
        guard number == searchNumber, let document = pdfView?.document else { return }
        guard index < document.pageCount else { return show(found) }

        var found = found
        if let page = document.page(at: index) {
            let text = pages[index] ?? SearchablePDFText(page.string ?? "")
            pages[index] = text
            found += text.ranges(of: query, options: options).compactMap { page.selection(for: $0) }
        }
        DispatchQueue.main.async { [weak self] in
            self?.search(for: query, options: options, page: index + 1, found: found, number: number)
        }
    }

    private func show(_ found: [PDFSelection]) {
        results = found
        current = nil
        if let pdfView, let document = pdfView.document, found.isNotEmpty {
            let currentPage = pdfView.currentPage.map(document.index(for:)) ?? 0
            let next = found.firstIndex { $0.pages.first.map(document.index(for:)) ?? 0 >= currentPage }
            highlight(next ?? 0)
        } else {
            pdfView?.highlightedSelections = nil
        }
        didUpdate()
    }

    private func highlight(_ index: Int) {
        current = index
        // New copies each time, because the view keeps the old colour of a selection that it already shows.
        pdfView?.highlightedSelections = results.enumerated().compactMap { position, result in
            let copy = result.copy() as? PDFSelection
            copy?.color = position == index ? .systemOrange : .systemYellow
            return copy
        }
        pdfView?.go(to: results[index])
    }
}

/// The text of a page in the form that a person types: joined Arabic letters as single letters, without vowel signs,
/// and a new line as a space. It knows the place of each sign in the text of the page.
struct SearchablePDFText {
    private let text: NSString
    private let places: [NSRange]

    init(_ original: String) {
        var text = ""
        var places: [NSRange] = []
        var location = 0
        for character in original {
            let place = NSRange(location: location, length: character.utf16.count)
            location += place.length
            for part in Self.typed(character) where part != " " || text.last != " " {
                text.unicodeScalars.append(part)
                places.append(contentsOf: repeatElement(place, count: part.utf16.count))
            }
        }
        self.text = text as NSString
        self.places = places
    }

    /// The places of the query in the text of the page.
    func ranges(of query: String, options: UITextSearchOptions?) -> [NSRange] {
        let query = SearchablePDFText(query).text.trimmingCharacters(in: .whitespaces)
        guard query.isNotEmpty else { return [] }

        var compare: NSString.CompareOptions = .literal
        if options?.stringCompareOptions.contains(.caseInsensitive) != false { compare.insert(.caseInsensitive) }
        var ranges: [NSRange] = []
        var rest = NSRange(location: 0, length: text.length)
        while rest.length > 0 {
            let match = text.range(of: query, options: compare, range: rest)
            guard match.location != NSNotFound, match.length > 0 else { break }
            rest = NSRange(location: NSMaxRange(match), length: text.length - NSMaxRange(match))
            if isAllowed(match, by: options?.wordMatchMethod ?? .contains) {
                ranges.append(places[match.location].union(places[NSMaxRange(match) - 1]))
            }
        }
        return ranges
    }

    private func isAllowed(_ match: NSRange, by method: UITextSearchOptions.WordMatchMethod) -> Bool {
        switch method {
        case .startsWith: return !isLetter(match.location - 1)
        case .fullWord: return !isLetter(match.location - 1) && !isLetter(NSMaxRange(match))
        default: return true
        }
    }

    private func isLetter(_ index: Int) -> Bool {
        guard index >= 0, index < text.length, let scalar = UnicodeScalar(text.character(at: index)) else { return false }
        return CharacterSet.alphanumerics.contains(scalar)
    }

    private static func typed(_ character: Character) -> [UnicodeScalar] {
        if character.isWhitespace { return [" "] }
        if character.isASCII { return Array(character.unicodeScalars) }
        // This splits joined Arabic letters, and keeps å, ä and ö as one sign each, so that "a" does not find "å".
        return String(character).precomposedStringWithCompatibilityMapping.unicodeScalars.compactMap { part in
            switch part.value {
            // Vowel signs, the hamza above or below a letter, the signs of the Quran, and the line that makes a word longer.
            case 0x0610...0x061A, 0x0640, 0x064B...0x065F, 0x0670, 0x06D6...0x06ED: return nil
            // All forms of alef, also the one that starts many words in the Quran.
            case 0x0622, 0x0623, 0x0625, 0x0671: return "\u{0627}"
            // Waw and ya that carry a hamza, and the last ya of a word, which many people write without its dots.
            case 0x0624: return "\u{0648}"
            case 0x0626, 0x0649: return "\u{064A}"
            // Signs that nobody sees, for example those that set the direction of the text.
            default: return part.properties.generalCategory == .format ? nil : part
            }
        }
    }
}
