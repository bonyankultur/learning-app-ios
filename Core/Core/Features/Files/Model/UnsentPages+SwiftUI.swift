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

/// The same as `KeepsUnsentWork`, for a page in SwiftUI that the app shows with a `CoreHostingController`.
protocol KeepsUnsentWorkView: View {
    var keepsUnsentWork: Bool { get }
    func willCloseForAnotherUser()
}

extension KeepsUnsentWorkView {
    func willCloseForAnotherUser() {}
}

extension CoreHostingController: KeepsUnsentWork where Content: KeepsUnsentWorkView {
    var keepsUnsentWork: Bool { rootView.content.keepsUnsentWork }

    func willCloseForAnotherUser() {
        rootView.content.willCloseForAnotherUser()
    }
}

// MARK: - Pages for a choice

/// Each of them gives the choice to the page below at once, so nothing is only here.
extension AddressbookRoleView: KeepsUnsentWorkView {
    var keepsUnsentWork: Bool { true }
}

extension AddressbookRecipientView: KeepsUnsentWorkView {
    var keepsUnsentWork: Bool { true }
}

extension InboxCoursePickerView: KeepsUnsentWorkView {
    var keepsUnsentWork: Bool { true }
}

extension FilePickerView: KeepsUnsentWorkView {
    var keepsUnsentWork: Bool { true }
}

// MARK: - Sheets

extension View {

    /// Put it on all that a `.sheet` shows, if nothing is lost when the sheet closes. The page around a sheet belongs to the system, so
    /// that page can not say it.
    public func losesNothingWhenClosed() -> some View {
        background(LosesNothingMark().accessibilityHidden(true))
    }
}

/// Not a page: the room for the round button of a child's view goes to the innermost page, and that must stay the one of the sheet.
private struct LosesNothingMark: UIViewRepresentable {

    func makeUIView(context: Self.Context) -> LosesNothingMarkView {
        let view = LosesNothingMarkView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: LosesNothingMarkView, context: Self.Context) {}
}

private final class LosesNothingMarkView: UIView {}

extension UIView {
    var hasLosesNothingMark: Bool {
        self is LosesNothingMarkView || subviews.contains { $0.hasLosesNothingMark }
    }
}
