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

/// Asks the server whether it has a message that the app sent without an answer. It never sends anything.
struct SendAttemptInteractor {
    let env: AppEnvironment
    /// Whose messages these are. The question goes out with this login only.
    let owner: LoginSession?
    var didFind: (_ messageIDs: [String], SendAttempt, LoginSession) -> Void = { MessageDraftWatcher.shared.didArrive($0, of: $1, owner: $2) }

    /// - returns: One outcome for each attempt, in the same order. An error if there is no answer.
    func outcomes(of attempts: [SendAttempt]) -> AnyPublisher<[SendAttempt.Outcome], Error> {
        attempts.publisher
            .setFailureType(to: Error.self)
            .flatMap(maxPublishers: .max(1)) { outcome(of: $0) }
            .collect()
            .eraseToAnyPublisher()
    }

    private func outcome(of attempt: SendAttempt) -> AnyPublisher<SendAttempt.Outcome, Error> {
        let userID = owner?.userID ?? ""

        if attempt.isAnswer, let conversationID = attempt.parameters.conversationID {
            return answer(to: GetConversationRequest(id: conversationID, include: []))
                .map { conversation, serverClock in
                    let found = attempt.search(inAnswered: conversation, userID: userID, serverClock: serverClock)
                    if let owner, !found.messageIDs.isEmpty { performUIUpdate { didFind(found.messageIDs, attempt, owner) } }
                    return found.outcome
                }
                .eraseToAnyPublisher()
        }
        let limit = 100
        return answer(to: GetConversationsRequest(include: [], perPage: limit, scope: .sent, filter: nil))
            .flatMap { conversations, serverClock in
                let isComplete = attempt.isComplete(conversations, limit: limit, serverClock: serverClock)
                return attempt.candidates(in: conversations, userID: userID, serverClock: serverClock).publisher
                    .setFailureType(to: Error.self)
                    .flatMap(maxPublishers: .max(6)) { answer(to: GetConversationRequest(id: $0.id.value, include: [])) }
                    .map { conversation, _ in conversation }
                    .collect()
                    .map { attempt.outcome(inNew: $0, isComplete: isComplete, userID: userID, serverClock: serverClock) }
            }
            .eraseToAnyPublisher()
    }

    /// Not from the saved data, because the question is what the server has now.
    private func answer<Request: APIRequestable>(to request: Request) -> AnyPublisher<(Request.Response, serverClock: TimeInterval), Error> {
        Deferred {
            Future<(Request.Response, serverClock: TimeInterval), Error> { promise in
                guard let owner, owner == env.currentSession else { return promise(.failure(UnsentComment.notPossibleNow)) }
                let start = Clock.now
                env.api.makeRequest(request) { value, response, error in
                    // The server has written its time somewhere between the question and now. After a slow answer that says too little.
                    let duration = Clock.now.timeIntervalSince(start)
                    guard let value, error == nil, let serverTime = response?.serverTime, duration < 8 else {
                        return promise(.failure(error ?? NSError.internalError()))
                    }
                    let middle = start.addingTimeInterval(duration / 2)
                    promise(.success((value, serverClock: serverTime.timeIntervalSince(middle))))
                }
            }
        }
        // The person has waited for a minute already.
        .timeout(.seconds(8), scheduler: DispatchQueue.main, customError: { URLError(.timedOut) })
        .eraseToAnyPublisher()
    }
}
