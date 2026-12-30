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

import Foundation

/// The hand-ins that this app has sent since its start. The teacher would get the same work twice without it.
///
/// Each file tells its end on its own. The numbers of all files can be there before the end of the first one, and then each end looks like the last one.
/// A new try uploads the files again, and they get new numbers.
public final class SentHandIns {
    static let shared = SentHandIns()

    private let lock = NSLock()
    private var names: Set<String> = []

    public init() {}

    /// - returns: False if the same work has gone out already.
    func claim(_ handIn: FileSubmission) -> Bool {
        let fileIDs = handIn.files.compactMap(\.apiID).sorted()
        let name = ([handIn.objectID.uriRepresentation().absoluteString] + fileIDs).joined(separator: "|")
        return lock.withLock { names.insert(name).inserted }
    }
}
