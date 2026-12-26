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
import CombineSchedulers
import Foundation

/// Sends one message to several families, one after the other. After a send without an answer it asks the server, and it never sends the
/// same message two times by itself.
final class FamilySender {

    enum Outcome: Equatable {
        case all
        /// These have not got it, or nobody knows. The person can try again.
        case notAll(names: [String])
        /// All others have it. These can still arrive, or nobody knows whether they are there.
        case onlyOpenOnes
    }

    private(set) var deliveries: [MessageDelivery] {
        didSet { if deliveries != oldValue { didChange(deliveries) } }
    }
    private let parameters: MessageParameters
    private let send: (MessageParameters) -> Future<URLResponse?, Error>
    private let ask: ([SendAttempt]) -> AnyPublisher<[SendAttempt.Outcome], Error>
    /// The login of the person who writes must still be the one that goes out with each request.
    private let isAllowed: () -> Bool
    /// The page, or `FamilySendCenter` after the page has closed.
    private var didChange: ([MessageDelivery]) -> Void = { _ in }
    private var didEnd: (Outcome) -> Void = { _ in }
    private var isStopped = false
    private let scheduler: AnySchedulerOf<DispatchQueue>
    /// Those that the server has refused in this run. The others go on without them.
    private var refused = Set<Int>()
    private var subscriptions = Set<AnyCancellable>()

    /// - parameters:
    ///   - parameters: The message. Each delivery puts its own receivers in.
    init(
        deliveries: [MessageDelivery],
        parameters: MessageParameters,
        scheduler: AnySchedulerOf<DispatchQueue>,
        send: @escaping (MessageParameters) -> Future<URLResponse?, Error>,
        ask: @escaping ([SendAttempt]) -> AnyPublisher<[SendAttempt.Outcome], Error>,
        isAllowed: @escaping () -> Bool
    ) {
        self.deliveries = deliveries
        self.parameters = parameters
        self.scheduler = scheduler
        self.send = send
        self.ask = ask
        self.isAllowed = isAllowed
    }

    /// Only the last one who asks gets the news.
    /// - parameters:
    ///   - didChange: Called before each send too. If the app ends then, the draft must know of it.
    func report(didChange: @escaping ([MessageDelivery]) -> Void, didEnd: @escaping (Outcome) -> Void) {
        self.didChange = didChange
        self.didEnd = didEnd
    }

    /// The person does not want the rest to go out. What the server has got already stays there.
    func stop() {
        isStopped = true
        report(didChange: { _ in }, didEnd: { _ in })
    }

    /// - parameters:
    ///   - isAnyway: The person has read that some can come two times.
    func start(isAnyway: Bool = false) {
        askForOpenOnes(isAnyway: isAnyway) { sender, hasAnswer in
            // Without an answer to a question there is none for a message either.
            if hasAnswer || isAnyway { sender.sendNext() } else { sender.end() }
        }
    }

    // MARK: - Private

    private func sendNext() {
        guard !isStopped else { return }
        guard isAllowed() else { return end() }
        guard let index = deliveries.indices.first(where: { deliveries[$0].state == .waiting && !refused.contains($0) }) else {
            return end()
        }
        let earlier = deliveries[index]
        let parameters = parameters.to(earlier.target.receiverIDs, context: earlier.target.course)
        deliveries[index].startSend(parameters)
        let startedAt = Clock.now

        send(parameters)
            .receive(on: scheduler)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self, case .failure(let error) = completion else { return }
                    let seconds = Clock.now.timeIntervalSince(startedAt)

                    if SendAttempt.canHaveArrived(after: error, seconds: seconds) {
                        askForOpenOnes(isAnyway: false, over: SendAttempt.isOver(after: error) ? (index, earlier) : nil) { sender, _ in
                            // The connection is bad, so the next one would only wait for a minute too.
                            let isClear = sender.deliveries[index].state == .sent || sender.refused.contains(index)
                            if isClear { sender.sendNext() } else { sender.end() }
                        }
                    } else {
                        deliveries[index].wasRefused(before: earlier)
                        refused.insert(index)
                        if SendAttempt.neverLeft(error, seconds: seconds) { end() } else { sendNext() }
                    }
                },
                receiveValue: { [weak self] _ in
                    self?.deliveries[index].didArrive()
                    self?.sendNext()
                }
            )
            .store(in: &subscriptions)
    }

    /// - parameters:
    ///   - over: The server does not work on this one any more. If it is not there, it was refused.
    private func askForOpenOnes(
        isAnyway: Bool,
        over: (index: Int, earlier: MessageDelivery)? = nil,
        then next: @escaping (FamilySender, _ hasAnswer: Bool) -> Void
    ) {
        let open = deliveries.indices.filter { deliveries[$0].state != .sent && deliveries[$0].canBeOnServer }
        let attempts = open.compactMap { deliveries[$0].attempt }
        guard !open.isEmpty else { return next(self, true) }

        ask(attempts)
            .map(Optional.some)
            .replaceError(with: nil)
            .receive(on: scheduler)
            .sink { [weak self] outcomes in
                guard let self else { return }
                let isComplete = outcomes?.count == open.count
                var deliveries = deliveries
                for (position, index) in open.enumerated() {
                    let outcome = isComplete ? outcomes?[position] : nil
                    if outcome == .sent {
                        deliveries[index].didArrive()
                    } else if outcome == .notSent, let over, over.index == index {
                        deliveries[index].wasRefused(before: over.earlier)
                        refused.insert(index)
                    } else {
                        deliveries[index].didNotFind(canGoOutAgain: isAnyway || outcome == .notSent && !deliveries[index].canStillArrive)
                    }
                }
                self.deliveries = deliveries
                next(self, isComplete)
            }
            .store(in: &subscriptions)
    }

    private func end() {
        // The one who asked holds this sender, and these would hold the one who asked.
        let didEnd = didEnd
        report(didChange: { _ in }, didEnd: { _ in })

        // Not after each one: with the first three, nobody knows yet that there are many.
        if deliveries.contains(where: \.canBeOnServer) { NotificationCenter.default.post(name: GetUnansweredSentMessages.didSend, object: nil) }

        let missing = deliveries.filter { $0.state != .sent }
        if missing.isEmpty {
            didEnd(.all)
        } else if missing.allSatisfy({ $0.state == .open }) {
            didEnd(.onlyOpenOnes)
        } else {
            didEnd(.notAll(names: missing.map(\.target.name)))
        }
    }
}
