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
import UIKit

extension View {

    /// For a field that grows with its text. The system writes a Tab character into it, but it looks like a field with one line, and nobody comes
    /// out of it with the key. A text that is pasted keeps its Tab characters.
    /// - parameter move: False for Shift-Tab, which goes back.
    public func onTabKey(_ move: @escaping (_ isForward: Bool) -> Void) -> some View {
        // Some keyboards have a character of its own for Shift-Tab.
        let backTab = KeyEquivalent("\u{19}")
        return onKeyPress(keys: [.tab, backTab]) { press in
            // With another key it belongs to the system. Control-Tab is the way out of a field for a person who has only a keyboard.
            guard press.modifiers.subtracting([.shift, .capsLock]).isEmpty else { return .ignored }
            move(press.key != backTab && !press.modifiers.contains(.shift))
            return .handled
        }
    }
}

/// The fields of a list whose length is not known. There, no page can say which one is the next.
public enum NextTextField {

    /// Goes to the next field that the person can write in, in the order in which they stand on the page, and round at the end.
    public static func move(isForward: Bool, in page: UIView) {
        let onPage: [UIView] = fields(in: page)
        guard let current = onPage.first(where: { $0.isFirstResponder }) else { return }
        // Beside the list there can be other columns with fields of their own.
        let list: UIScrollView? = scrollView(around: current)
        let inList: [UIView] = onPage
            .filter { scrollView(around: $0) === list }
            .sorted { isBefore($0.convert($0.bounds, to: page), $1.convert($1.bounds, to: page)) }
        guard inList.count > 1, let index = inList.firstIndex(of: current) else { return }
        let step = isForward ? 1 : inList.count - 1
        inList[(index + step) % inList.count].becomeFirstResponder()
    }

    /// Two fields beside each other seldom have the same height.
    private static func isBefore(_ one: CGRect, _ other: CGRect) -> Bool {
        let isInOneLine: Bool = abs(one.midY - other.midY) <= 8
        return isInOneLine ? one.minX < other.minX : one.midY < other.midY
    }

    private static func fields(in view: UIView) -> [UIView] {
        // A part that is folded has no height.
        guard !view.isHidden, view.alpha > 0.01, view.isUserInteractionEnabled, !(view.clipsToBounds && view.bounds.height < 1) else { return [] }
        if let field = view as? UITextField { return field.isEnabled ? [field] : [] }
        if let field = view as? UITextView { return field.isEditable ? [field] : [] }
        return view.subviews.flatMap(fields)
    }

    private static func scrollView(around view: UIView) -> UIScrollView? {
        var parent = view.superview
        while let view = parent, !(view is UIScrollView) { parent = view.superview }
        return parent as? UIScrollView
    }
}
