//
// This file is part of Canvas.
// Copyright (C) 2026-present  Instructure, Inc.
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

/// The address to which the server sends the person back after the login.
///
/// The upstream app uses a server of its own maker for this. This app uses an address on the school's own server. The
/// app takes the code out of the address before it opens, so the page does not have to exist. The same address must be
/// in the settings of the app's key on that server.
enum MobileVerify {

    static let path = "/canvas/login"

    static var redirectUri: String {
        (SchoolLogin.current?.baseURL ?? API.noServer).appending(path: path).absoluteString
    }

    static func getAuthenticationCode(client: APIVerifyClient, url: URL) -> String? {
        guard let host = client.base_url?.host(), url.host() == host, url.path == path else { return nil }
        return url.queryValue(for: "code")
    }
}
