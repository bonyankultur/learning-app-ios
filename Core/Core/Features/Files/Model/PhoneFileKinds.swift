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
import UniformTypeIdentifiers

/// The kinds of files that the phone makes itself, for an assignment that takes only some kinds. So the page can offer the ways that lead to a
/// file that the server takes, and leave out the others.
public struct PhoneFileKinds {

    public enum Scan {
        /// All sheets in one file
        case pdf
        /// A picture of each sheet
        case photos
    }

    /// Empty if the assignment takes all.
    private let allowedExtensions: Set<String>

    /// - parameters:
    ///   - allowedExtensions: What the assignment takes. Empty if it takes all.
    public init(allowedExtensions: [String]) {
        self.allowedExtensions = Set(allowedExtensions.map { $0.lowercased() })
    }

    /// How the app saves a photo. Nil if the assignment takes none that the app can make.
    public var photoExtension: String? {
        ["jpg", "jpeg", "png"].first(where: takes)
    }

    /// A scan is a document, so it becomes a pdf where the assignment takes no picture.
    public var scan: Scan? {
        if photoExtension != nil { return .photos }
        return takes("pdf") ? .pdf : nil
    }

    /// What the camera can take. It saves a film only as mov.
    public var cameraTypes: [String] { types(film: takes("mov")) }

    /// What a person can choose in the library. It also has films that come from somewhere else.
    public var libraryTypes: [String] {
        types(film: allowedExtensions.isEmpty || UTI.from(extensions: Array(allowedExtensions)).contains { $0.isVideo })
    }

    /// The recorder saves sound only as m4a.
    public var takesRecording: Bool { takes("m4a") }

    private func types(film: Bool) -> [String] {
        [
            film ? UTType.movie.identifier : nil,
            photoExtension == nil ? nil : UTType.image.identifier
        ].compactMap { $0 }
    }

    private func takes(_ pathExtension: String) -> Bool {
        allowedExtensions.isEmpty || allowedExtensions.contains(pathExtension)
    }
}
