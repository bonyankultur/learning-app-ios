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

/// A recording that runs, or that waits for the person to send it. The recorder holds this as long as only the recorder has the recording.
final class UnsentRecording {
    private struct Reference {
        weak var recording: UnsentRecording?
    }

    private static var references: [Reference] = []
    static var all: [UnsentRecording] { references.compactMap(\.recording) }

    /// The page of the recorder. The recorder can also be a small part of another page, and then that one is not named here.
    private(set) weak var page: UIViewController?
    private let stop: () -> Void

    init(page: UIViewController?, stop: @escaping () -> Void) {
        self.page = page
        self.stop = stop
        Self.references.removeAll { $0.recording == nil }
        Self.references.append(.init(recording: self))
    }

    /// The person has chosen to lose it. The microphone must not stay on after the page has closed.
    func discard() {
        stop()
    }

    #if DEBUG
    /// The recorder of another test can still be there.
    static func forgetAll() {
        references = []
    }
    #endif
}
