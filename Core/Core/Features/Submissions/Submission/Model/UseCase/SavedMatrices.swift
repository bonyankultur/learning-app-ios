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

import CoreData
import Foundation

/// Which matrix this phone has saved on the server, and when. An answer that was asked for before a save can come after it, and it still has
/// the older matrix. Without this, that one would take the place of the saved one, and the next choice would send it.
enum SavedMatrices {

    /// Counts the saves. A clock can jump.
    private static var count = 0
    private static var lastSaves: [String: Int] = [:]
    private static let lock = NSLock()

    /// Ask for it before a request goes out.
    static var now: Int { lock.withLock { count } }

    static func didSave(submissionID: String) {
        lock.withLock {
            count += 1
            lastSaves[submissionID] = count
        }
    }

    static func isSaved(submissionID: String, after moment: Int) -> Bool {
        lock.withLock { lastSaves[submissionID] ?? 0 > moment }
    }
}

extension Submission {

    /// For the answer to a request that asks for the matrix. A field that is not there means that the hand-in has none.
    /// - parameters:
    ///   - moment: `SavedMatrices.now` from before the request.
    static func saveWithMatrix(_ items: [APISubmission], askedAt moment: Int?, in context: NSManagedObjectContext) {
        let isOlder = { (item: APISubmission) in
            moment.map { SavedMatrices.isSaved(submissionID: item.id.value, after: $0) } ?? false
        }
        for var item in items {
            if isOlder(item) { item.rubric_assessment = nil }
            save(item, in: context)
        }
        RubricAssessment.deleteMatrices(missingIn: items.filter { !isOlder($0) }, in: context)
    }
}
