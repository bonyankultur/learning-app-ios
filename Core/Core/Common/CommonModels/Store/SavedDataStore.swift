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

/// A `ReactiveStore` ends with its first error, and a page would then lose its saved rows. This goes on with them, and tells the error beside
/// them.
public final class SavedDataStore<U: UseCase> {

    /// The error of the last update. Nil if it worked, or if there was none.
    public var error: AnyPublisher<Error?, Never> { errorSubject.eraseToAnyPublisher() }

    private let store: ReactiveStore<U>
    private let errorSubject = CurrentValueSubject<Error?, Never>(nil)

    public init(_ store: ReactiveStore<U>) {
        self.store = store
    }

    /// The saved rows, and each change of them. The error comes before the rows, so an empty page never says for a moment that there is nothing.
    public func entities() -> AnyPublisher<[U.Model], Never> {
        store
            .getEntities(keepObservingDatabaseChanges: true)
            .catch { [store, errorSubject] error in
                Just(error)
                    .receive(on: DispatchQueue.main)
                    .handleEvents(receiveOutput: { errorSubject.send($0) })
                    .flatMap { _ in store.getEntitiesFromDatabase(keepObservingDatabaseChanges: true).replaceError(with: []) }
            }
            .eraseToAnyPublisher()
    }

    /// Asks the server. New rows come through `entities`.
    public func refresh() -> AnyPublisher<Void, Never> {
        store
            .getEntities(ignoreCache: true)
            .map { _ -> Error? in nil }
            .catch { error -> Just<Error?> in Just(error) }
            .receive(on: DispatchQueue.main)
            .handleEvents(receiveOutput: { [errorSubject] in errorSubject.send($0) })
            .map { _ in }
            .eraseToAnyPublisher()
    }
}
