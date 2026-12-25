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

/// Stops a swipe that would close the page with a message that is not sent.
final class ComposeMessageSwipeGuard: NSObject, UIAdaptivePresentationControllerDelegate {
    private let canClose: () -> Bool
    private let didClose: () -> Void
    private let didTryToClose: () -> Void

    init(canClose: @escaping () -> Bool, didClose: @escaping () -> Void, didTryToClose: @escaping () -> Void) {
        self.canClose = canClose
        self.didClose = didClose
        self.didTryToClose = didTryToClose
    }

    func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
        canClose()
    }

    /// Only after a swipe, not when the app closes the page.
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        didClose()
    }

    func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
        didTryToClose()
    }
}
