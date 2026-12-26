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
    @Published private(set) var isNotUpdated = false
    /// What the page says in the state `error`.
    private(set) var loadFailure = LoadFailure.serverFault

    // MARK: - Inputs

    public let filter = CurrentValueSubject<String, Never>("")

    // MARK: - Private State

    private var interactor: AllCoursesInteractor
    private let makeInteractor: (() -> AllCoursesInteractor)?
    private var subscriptions = Set<AnyCancellable>()
    private var sectionsSubscription: AnyCancellable?

    /// - parameters:
    ///   - makeInteractor: For the button of the error page. A new interactor loads at once, and the page starts again with its ring.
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
        // After "Retry" only the new interactor speaks.
        sectionsSubscription = interactor
            .sections
            .combineLatest(interactor.error.setFailureType(to: Error.self))
            .sinkFailureOrValue(
                receiveFailure: { [weak self] error in self?.showOnlyError(error) },
                receiveValue: { [weak self] sections, error in self?.show(sections, error: error) }
            )
    }

    private func show(_ sections: AllCoursesSections, error: Error?) {
        if let error { loadFailure = LoadFailure(error) }
        // With a search, an empty list only says that nothing fits. But if there was no list before, nobody knows that after an error.
        let hasNothing = sections.isEmpty && (filter.value.isEmpty || (error != nil && !isListShown))
        isNotUpdated = error != nil && !hasNothing
        if hasNothing {
            state = error == nil ? .empty : .error
        } else {
            state = .data(sections)
        }
    }

    private func showOnlyError(_ error: Error) {
        loadFailure = LoadFailure(error)
        isNotUpdated = isListShown
        if !isListShown { state = .error }
    }

    private var isListShown: Bool {
        guard case .data = state else { return false }
        return true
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
