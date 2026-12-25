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

import Combine
import Foundation

/// The children that a parent may open the app as. Only the server decides this: it is asked for each linked child, as that
/// child. The app knows no ages and no rules.
struct OwnChildrenInteractor {
    /// Logged in as the parent.
    let api: API

    func children() -> AnyPublisher<[LoginSession], Never> {
        api.makeRequest(GetObservedStudents(observerID: "").request)
            .map { response, _ in
                var ids = Set<String>()
                return response.compactMap(\.observed_user).filter { ids.insert($0.id.value).inserted }
            }
            .flatMap { [api] children -> AnyPublisher<[LoginSession], Error> in
                // The first answer has renewed an old key, so the key is taken from here.
                guard let parent = api.loginSession else { return Just([]).setFailureType(to: Error.self).eraseToAnyPublisher() }
                return Publishers.MergeMany(children.map { Self.open($0, by: parent) })
                    .compactMap { $0 }
                    .collect()
                    .map { allowed in children.compactMap { child in allowed.first { $0.userID == child.id.value } } }
                    .setFailureType(to: Error.self)
                    .eraseToAnyPublisher()
            }
            .replaceError(with: [])
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    /// Nil for every answer that is not a clear yes.
    private static func open(_ child: APIUser, by parent: LoginSession) -> AnyPublisher<LoginSession?, Never> {
        let childAPI = API(parent.childView(of: child))
        return childAPI.makeRequest(GetUserRequest(userID: "self"), refreshToken: false)
            .map { [childAPI] response, _ in
                response.id == child.id && childAPI.loginSession != nil ? parent.childView(of: response) : nil
            }
            .replaceError(with: nil)
            .eraseToAnyPublisher()
    }
}
