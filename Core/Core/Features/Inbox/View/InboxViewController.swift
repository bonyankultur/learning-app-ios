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

/// The list of messages. In the row of the tabs, its two buttons are those of UIKit, because SwiftUI can only fill the bar of its own page.
final class InboxViewController: CoreHostingController<InboxView>, PageWithTopRow {
    private let model: InboxViewModel

    init(model: InboxViewModel) {
        self.model = model
        super.init(InboxView(model: model))
    }

    @objc required dynamic init?(coder: NSCoder) { nil }

    func putButtons(in topRow: UINavigationItem?) {
        model.hasButtonsInTopRow = topRow != nil
        guard let topRow else { return }

        if model.isShowMenuButton {
            let menu = UIBarButtonItem(primaryAction: UIAction(image: .hamburgerSolid) { [weak self] _ in
                if let self { model.menuDidTap.send(WeakViewController(self)) }
            })
            menu.accessibilityIdentifier = "Inbox.profileButton"
            menu.accessibilityLabel = String(localized: "Profile Menu, Closed", bundle: .core)
            topRow.leftBarButtonItem = menu
        }
        if !model.isReadOnly {
            let newMessage = UIBarButtonItem(primaryAction: UIAction(image: .addSolid) { [weak self] _ in
                if let self { model.newMessageDidTap.send(WeakViewController(self)) }
            })
            newMessage.accessibilityIdentifier = "Inbox.newMessageButton"
            newMessage.accessibilityLabel = String(localized: "New Message", bundle: .core)
            topRow.rightBarButtonItem = newMessage
        }
    }
}
