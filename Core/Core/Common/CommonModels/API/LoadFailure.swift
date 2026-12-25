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

/// Why a page could not load, as far as the person can do something about it.
public enum LoadFailure: Equatable {
    /// The request did not reach the server, or no answer came back. The person can check the network.
    case noNetwork
    /// The network works, but the server has a fault. Only time helps.
    case serverFault
    /// The person has no access, or the page is gone. A new try gives the same answer.
    case noAccess

    /// - parameters:
    ///   - error: Nil when the server has answered, but what the page needs was not in the answer.
    public init(_ error: Error?) {
        let refusals = [HttpError.unauthorized, HttpError.forbidden, HttpError.notFound]
        let nsError = error as NSError?
        if error is APIError || (nsError?.domain == NSError.Constants.domain && refusals.contains(nsError?.code ?? 0)) {
            self = .noAccess
        } else if nsError?.isNetworkAway == true {
            self = .noNetwork
        } else {
            self = .serverFault
        }
    }
}
