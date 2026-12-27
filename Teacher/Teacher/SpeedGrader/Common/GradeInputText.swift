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

import Core
import Foundation

/// The text of a field that sends by itself when the teacher leaves it.
///
/// The field can show less than the server has: 2.333 is "2,33" there. So a text that the teacher has not changed must not go out. It would
/// change the result, and the marking would get a new time and the name of the wrong teacher.
struct GradeInputText {

    var text: String
    /// What stood in the field and what was saved when the teacher came in. Nil while nobody is in the field.
    private var start: (text: String, saved: String)?

    init(text: String) {
        self.text = text
    }

    /// - parameter text: What stood in the field at that moment. The teacher can have typed since then.
    mutating func begin(text: String, saved: String) {
        start = (text, saved)
    }

    /// A new value can come from the server at any time. It does not take away what the teacher is writing.
    mutating func savedTextDidChange(to saved: String) {
        if let start, start.text != text { return }
        text = saved
        if start != nil { start = (saved, saved) }
    }

    /// The teacher has made another choice, such as a step of the matrix or "No Grade". The text from before it must not go out after it.
    mutating func forget(saved: String) {
        text = saved
        if start != nil { start = (saved, saved) }
    }

    /// - returns: The text to send, or nil if the teacher has not changed it. "2,50" is the same as "2,5".
    mutating func end(saved: String, locale: Locale = .current) -> String? {
        let start = self.start ?? (text: saved, saved: saved)
        self.start = nil

        let number = text.number(writtenIn: locale)
        let isChanged = text != start.text && (number == nil || number != start.text.number(writtenIn: locale))
        // A text that is no number goes out each time, so that the page says each time that it is not saved.
        let isSlip = number == nil && !text.isEmpty && text != saved
        if isChanged || isSlip { return text }

        // After a failed save, the field still shows what the teacher wants. So it takes the saved value only if that is a new one.
        text = saved == start.saved ? start.text : saved
        return nil
    }
}
