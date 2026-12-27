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

/// Whether the school has written terms of use. Without them the row in the settings would only lead to an error.
public enum SchoolTerms {
    /// Nobody has asked the server yet.
    case unknown
    case missing
    case present

    /// - returns: `present` also after an error, because the page behind the row says then that it could not load. But terms that are missing do
    ///   not come back with an error.
    public func updated(with answer: APIAccountTermsOfService?, error: Error?) -> SchoolTerms {
        guard error == nil, let answer else { return self == .missing ? .missing : .present }
        return (answer.content ?? "").trimmed().isEmpty ? .missing : .present
    }
}
