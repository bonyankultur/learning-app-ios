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

import UIKit

/// Makes sure that somebody hears the end of a question. An alert can also go away without a tap: the page under it closes, or it never
/// came up because another page was just closing. The buttons hold this object, so it goes with them.
final class OpenQuestion {
    private var whenGone: (() -> Void)?

    init(whenGone: @escaping () -> Void) {
        self.whenGone = whenGone
    }

    deinit {
        // A page that closes takes a moment, and nothing new can open before that.
        if let whenGone { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: whenGone) }
    }

    /// For the handler of a button.
    func answered(_ action: @escaping () -> Void) -> (UIAlertAction) -> Void {
        { _ in
            self.whenGone = nil
            action()
        }
    }
}
