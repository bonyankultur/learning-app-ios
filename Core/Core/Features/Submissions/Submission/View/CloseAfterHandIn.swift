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

extension UIViewController {

    /// Call it only when the server has said yes. Closes the page of a text or an address, and then says on the page below that the work is
    /// handed in. A file and a recording have a message of their own.
    public func closeAfterHandIn() {
        // The page can be gone already, and then this could be the phone of another person.
        guard let pageBelow = presentingViewController else { return dismiss(animated: true) }
        pageBelow.dismiss(animated: true) {
            pageBelow.snackBarOnScreen().showSnack(String(localized: "Your assignment is handed in.", bundle: .core))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }
}
