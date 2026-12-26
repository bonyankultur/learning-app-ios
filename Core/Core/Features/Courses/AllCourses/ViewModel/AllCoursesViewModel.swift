//
// This file is part of Canvas.
// Copyright (C) 2022-present  Instructure, Inc.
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
import SwiftUI

public class AllCoursesViewModel: ObservableObject {
    public enum ViewState: Equatable {
        case loading
        case error
        case data(AllCoursesSections)
        case empty
    }

    // MARK: - Outputs

    @Published public private(set) var state: ViewState = .loading
    /// What the page says in the state `error`.
    private(set) var loadFailure = LoadFailure.serverFault

    // MARK: - Inputs

    public let filter = CurrentValueSubject<String, Never>("")

    // MARK: - Private State

    private var interactor: AllCoursesInteractor
    private let makeInteractor: (() -> AllCoursesInteractor)?
    private var subscriptions = Set<AnyCancellable>()

    /// - parameters:
    ///   - makeInteractor: The interactor gives nothing more after an error, so a new try needs a new one, which loads at once.
    public init(_ interactor: AllCoursesInteractor, makeInteractor: (() -> AllCoursesInteractor)? = nil) {
        self.interactor = interactor
        self.makeInteractor = makeInteractor
        showSections()

        filter
            .sink { [weak self] in self?.setFilter($0) }
            .store(in: &subscriptions)
    }

    private func setFilter(_ filter: String) {
        interactor
            .setFilter(filter)
            .sink()
            .store(in: &subscriptions)
    }

    private func showSections() {
        interactor
            .sections
            .map { [filter] in
                if filter.value.isEmpty {
                    return $0.isEmpty ? ViewState.empty : ViewState.data($0)
                } else {
                    return ViewState.data($0)
                }
            }
            .catch { [weak self] error in
                self?.loadFailure = LoadFailure(error)
                return Just(ViewState.error)
            }
            .assign(to: &$state)
    }

    func retryAfterError() {
        guard let makeInteractor else { return }
        state = .loading
        interactor = makeInteractor()
        showSections()
        setFilter(filter.value)
    }

    public func refresh(completion: @escaping () -> Void) {
        interactor
            .refresh()
            .sink { _ in
                completion()
            }
            .store(in: &subscriptions)
    }
}
