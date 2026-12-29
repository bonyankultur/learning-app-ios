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

/// Tells the open pages that somebody has written, so that nobody has to pull a page down for it.
final class MessageNews {
    static let shared = MessageNews()

    /// A notice came while the app is open in front.
    let didGetNotice = PassthroughSubject<Void, Never>()

    /// For the list. With an open line, the signal has loaded the message before its notice comes.
    func news(line: Liveline) -> AnyPublisher<Void, Never> {
        didGetNotice
            .filter { !line.isReady }
            .merge(with: line.didHear.map { _ in })
            .eraseToAnyPublisher()
    }
}
