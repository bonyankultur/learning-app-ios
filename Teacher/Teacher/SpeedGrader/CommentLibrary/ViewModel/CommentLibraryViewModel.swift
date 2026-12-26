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

import Core
import Combine
import SwiftUI

class CommentLibraryViewModel: ObservableObject {

    @Published private(set) var state: ScreenState = .loading
    /// What the page says in the state `error`.
    private(set) var loadFailure = LoadFailure.serverFault
    @Published private(set) var comments: [LibraryComment] = []
    @Published var endCursor: String?

    // comment currently entered in comment input view
    let comment: CurrentValueSubject<String, Never>

    private let env = AppEnvironment.shared
    private var subscriptions = Set<AnyCancellable>()
    /// Only the answer to the newest question counts. The teacher can type more before an answer comes.
    private var questionNumber = 0

    init(comment: CurrentValueSubject<String, Never>) {
        self.comment = comment

        comment
            .debounce(for: 0.5, scheduler: DispatchQueue.main)
            .removeDuplicates()
            .mapToVoid()
            .flatMap { [weak self] in
                return Future { promise in
                    self?.refresh(completion: { promise(.success) })
                }
            }
            .sink(receiveValue: {})
            .store(in: &subscriptions)
    }

    func attributedText(with string: String, rangeString: Binding<String>, attributes: AttributeContainer) -> Text {
        Text(string) {
            if let range = $0.range(of: rangeString.wrappedValue, options: .caseInsensitive) {
                $0[range].setAttributes(attributes)
            }
        }
    }

    func retryAfterError() {
        refresh {}
    }

    func loadNextPage(completion: @escaping () -> Void) {
        Task { @MainActor in
            await self.fetchNextPage()
            completion()
        }
    }

    func dismiss(_ viewController: WeakViewController) {
        env.router.dismiss(viewController)
    }
}

extension CommentLibraryViewModel {

    @available(*, renamed: "refresh()")
    public func refresh(completion: @escaping () -> Void) {
        Task {
            await refresh()
            completion()
        }
    }

    @MainActor
    public func refresh() async {
        state = .loading
        questionNumber += 1
        let number = questionNumber

        let userId = env.currentSession?.userID ?? ""
        let requestable = GetCommentLibraryRequest(query: comment.value, userId: userId)

        do {
            let response = try await env.api.makeRequest(requestable)
            guard number == questionNumber else { return }
            let newComments = response.comments.map { LibraryComment(id: $0.id, text: $0.comment)}
            comments = newComments
            endCursor = response.pageInfo?.nextCursor
            state = comments.isEmpty ? .empty : .data
        } catch {
            guard number == questionNumber else { return }
            loadFailure = LoadFailure(error)
            state = .error
        }
    }

    @MainActor
    public func fetchNextPage() async {
        guard let endCursor else { return }
        let number = questionNumber

        let userId = env.currentSession?.userID ?? ""
        let requestable = GetCommentLibraryRequest(
            query: comment.value,
            userId: userId,
            cursor: endCursor
        )

        if let response = try? await env.api.makeRequest(requestable), number == questionNumber {
            let newComments = response.comments.map { LibraryComment(id: $0.id, text: $0.comment)}
            let allComments = comments + newComments
            comments = allComments

            state = comments.isEmpty ? .empty : .data
            self.endCursor = response.pageInfo?.nextCursor
        }
    }
}

class LibraryComment: Identifiable, Hashable {

    let id: ID
    let text: String

    init(id: String, text: String) {
        self.id = ID(id)
        self.text = text
    }

    static func == (lhs: LibraryComment, rhs: LibraryComment) -> Bool {
        lhs.id == rhs.id && lhs.text == rhs.text
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(text)
    }
}
