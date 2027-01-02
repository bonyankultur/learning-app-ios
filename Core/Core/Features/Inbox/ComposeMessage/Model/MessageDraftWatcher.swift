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
import UIKit

/// Finds out whether a message has arrived that the app sent without an answer. It only asks, and it never sends.
public final class MessageDraftWatcher {
    public static let shared = MessageDraftWatcher()

    /// After a send, in seconds. At the last one the message is no longer expected.
    private static let moments = [60, 120, 300, MessageDraft.waitingTime]

    /// The state of the draft has changed for sure then.
    private static let delay: TimeInterval = 0.1

    /// The conversation that the person sees as a talk. Its bubble says already that the message has gone out.
    var conversationOnScreen: String?

    /// How long an answer waits for the one before it.
    private static let longestTurn: TimeInterval = 10

    private let scheduler: AnySchedulerOf<DispatchQueue>
    private let processManager: ProcessManager
    private let store: MessageDraftStore
    private let ask: (AppEnvironment, LoginSession, [SendAttempt]) -> AnyPublisher<[SendAttempt.Outcome], Error>
    private var env: AppEnvironment?
    private var timer: Timer?
    private var nextLookAt: Date?
    private var asked: [String: AnyCancellable] = [:]
    /// The answers that are on their way to the server, by the draft, with their start.
    private var running: [String: Date] = [:]
    /// The result of a send comes soon, and it says more than a question. The open line says "something new" for an own message too, and the page
    /// loads the conversation then.
    private static let timeForResult: TimeInterval = 10
    private var followed = Set<AnyCancellable>()
    /// The own messages of a conversation that belong to a known attempt, with the start of that attempt.
    private var arrived: [String: [String: Date]] = [:]
    /// The attempts that the server has taken without the ID of their message, by the conversation.
    private var taken: [String: [SendAttempt]] = [:]
    /// For each conversation, whether its last answer has a result.
    private var lastTurns: [String: CurrentValueSubject<Bool, Never>] = [:]
    private var subscriptions = Set<AnyCancellable>()

    init(
        store: MessageDraftStore = MessageDraftStore(),
        scheduler: AnySchedulerOf<DispatchQueue> = .main,
        processManager: ProcessManager = ProcessInfo.processInfo,
        ask: @escaping (AppEnvironment, LoginSession, [SendAttempt]) -> AnyPublisher<[SendAttempt.Outcome], Error> = { env, owner, attempts in
            SendAttemptInteractor(env: env, owner: owner).outcomes(of: attempts)
        }
    ) {
        self.store = store
        self.scheduler = scheduler
        self.processManager = processManager
        self.ask = ask
    }

    deinit {
        timer?.invalidate()
    }

    /// When a person has opened the app or an account.
    public func start(env: AppEnvironment) {
        self.env = env
        if subscriptions.isEmpty {
            NotificationCenter.default
                .publisher(for: UIApplication.didBecomeActiveNotification)
                .sink { [weak self] _ in self?.look() }
                .store(in: &subscriptions)
            NotificationCenter.default
                .publisher(for: MessageDraftStore.didChange)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.didChangeDrafts() }
                .store(in: &subscriptions)
        }
        look()
    }

    func look() {
        planNextLook()
        guard let env, let session = env.currentSession, session == env.sessionOnScreen else { return }

        for draft in store.drafts(of: session) where draft.isAsSent && asked[draft.id] == nil && !isResultExpected(of: draft) {
            // Only the last send has the text of the draft. If an older text has arrived, the new one must stay.
            asked[draft.id] = ask(env, session, question(about: draft.attempts.suffix(1), of: draft.id, owner: session))
                .receive(on: DispatchQueue.main)
                .sink(
                    receiveCompletion: { [weak self] _ in self?.asked[draft.id] = nil },
                    receiveValue: { [weak self] outcomes in
                        if outcomes == [.sent] {
                            self?.didFind(draft, of: session)
                        } else if let outcome = outcomes.first {
                            self?.didNotFind(draft, outcome: outcome, of: session)
                        }
                    }
                )
        }
    }

    private func isResultExpected(of draft: MessageDraft) -> Bool {
        running[draft.id].map { (0..<Self.timeForResult).contains(Clock.now.timeIntervalSince($0)) } ?? false
    }

    // MARK: - One after the other

    /// On a bad network, the second of two answers could arrive first. So it waits for the result of the first one, but only for a moment, and
    /// not when the person leaves the app: the wrong order is better than no message.
    /// - parameters:
    ///   - draft: As it is on the phone, with this attempt.
    func sendInTurn(
        _ draft: MessageDraft,
        in conversationID: String,
        owner: LoginSession,
        send: @escaping () -> Future<URLResponse?, Error>
    ) -> Future<URLResponse?, Error> {
        let hasResult = CurrentValueSubject<Bool, Never>(false)
        let before = lastTurns.updateValue(hasResult, forKey: key(conversationID, owner))
        let start = { [weak self] () -> Future<URLResponse?, Error> in
            self?.running[draft.id] = Clock.now
            let answer = send()
            self?.whenOver(answer) { _ in
                hasResult.send(true)
                performUIUpdate { self?.running[draft.id] = nil }
            }
            return answer
        }
        guard let before, !before.value else { return withBackgroundTime(start) }

        let askedAt = Clock.now
        // It never leaves the phone then, and the draft says "Not Sent".
        let notSent: Error = URLError(.cannotConnectToHost)
        let endBackgroundTime = askForBackgroundTime()
        return Future { [self] promise in
            before.filter { $0 }.map { _ in }.receive(on: scheduler)
                .merge(
                    with: Just(()).delay(for: .seconds(Self.longestTurn), scheduler: scheduler),
                    NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification).map { _ in }
                )
                .first()
                .sink { [weak self] in
                    // The app can have slept in the meantime, and the person can have opened the message. It must not go out behind their back.
                    guard let self, isAsItWas(draft, of: owner), Clock.now.timeIntervalSince(askedAt) < 3 * Self.longestTurn else {
                        hasResult.send(true)
                        endBackgroundTime()
                        return promise(.failure(notSent))
                    }
                    let startedAt = Clock.now
                    whenOver(start()) { result in
                        // The time before the start says nothing about the network.
                        promise(result.mapError { SendAttempt.neverLeft($0, seconds: Clock.now.timeIntervalSince(startedAt)) ? notSent : $0 })
                        endBackgroundTime()
                    }
                }
                .store(in: &followed)
        }
    }

    /// Without this time, the system can stop the app before the request has left the phone, or before the reply is there.
    func withBackgroundTime(_ send: () -> Future<URLResponse?, Error>) -> Future<URLResponse?, Error> {
        let endBackgroundTime = askForBackgroundTime()
        let answer = send()
        whenOver(answer) { _ in endBackgroundTime() }
        return answer
    }

    /// The system gives the time on a thread of its own, and that one waits here. The result can come before the thread starts, and a semaphore
    /// remembers this.
    /// - returns: Call it when the work is done.
    private func askForBackgroundTime() -> () -> Void {
        let isOver = DispatchSemaphore(value: 0)
        processManager.performExpiringActivity(reason: "Send an answer") { isExpired in
            // The system calls it a second time when the time is over.
            if isExpired { isOver.signal() } else { isOver.wait() }
        }
        return { isOver.signal() }
    }

    private func whenOver(_ answer: Future<URLResponse?, Error>, then next: @escaping (Result<URLResponse?, Error>) -> Void) {
        answer
            .sink(
                receiveCompletion: { if case .failure(let error) = $0 { next(.failure(error)) } },
                receiveValue: { next(.success($0)) }
            )
            .store(in: &followed)
    }

    // MARK: - Two equal answers

    /// One message of the server stands for one attempt only. All other drafts of the conversation remember that it is not theirs, or "Yes"
    /// and "Yes" again would both be taken for the first one.
    func didArrive(_ messageIDs: [String], of attempt: SendAttempt, owner: LoginSession) {
        guard attempt.isAnswer, let conversationID = attempt.parameters.conversationID else { return }
        messageIDs.forEach { arrived[key(conversationID, owner), default: [:]][$0] = attempt.startedAt }
        if messageIDs.contains(SendAttempt.placeholderID) { taken[key(conversationID, owner), default: []].append(attempt) }
        for draft in store.allDrafts(of: owner) where draft.conversationID == conversationID {
            var new = draft
            new.attempts = draft.attempts.map { knowingOthers($0, owner: owner) }
            if new.attempts != draft.attempts { try? store.updateAttempts(of: new, of: owner) }
        }
    }

    /// For the next press: it knows these messages as those of others. So a taken answer whose message is among them must not be counted beside
    /// it. The drafts from before keep their count, because they do not know the message.
    /// - parameters:
    ///   - messages: The own ones that the conversation has at the press.
    func forgetTaken(in conversationID: String, whoseMessagesAre messages: [ConversationMessage], owner: LoginSession) {
        let key = key(conversationID, owner)
        var messages = messages.filter { $0.id != SendAttempt.placeholderID && arrived[key]?[$0.id] == nil }
        taken[key]?.removeAll { attempt in
            let own = messages.filter { message in
                // The clock of the phone can be some seconds before the one of the server.
                message.body.trimmed() == attempt.parameters.body.trimmed()
                    && message.createdAt.map { $0 > attempt.startedAt.addingTimeInterval(-60) } == true
                    && attempt.otherMessageIDs?.contains(message.id) != true
            }.prefix(attempt.sendCount ?? 1)
            guard own.count == attempt.sendCount ?? 1 else { return false }
            messages.removeAll { message in own.contains { $0.id == message.id } }
            return true
        }
    }

    func knowingOthers(_ attempt: SendAttempt, owner: LoginSession) -> SendAttempt {
        guard attempt.isAnswer, let conversationID = attempt.parameters.conversationID else { return attempt }
        let others = arrived[key(conversationID, owner)]?.filter { $0.value != attempt.startedAt }.map(\.key) ?? []
        let equalOnes = (taken[key(conversationID, owner)] ?? []).filter {
            $0.startedAt != attempt.startedAt && attempt.isSame(as: $0.parameters, isAnswer: $0.isAnswer)
        }
        var attempt = attempt
        if !others.isEmpty { attempt.otherMessageIDs = (attempt.otherMessageIDs ?? []).union(others) }
        if !equalOnes.isEmpty {
            attempt.takenEqualOnes = equalOnes.reduce(into: attempt.takenEqualOnes ?? [:]) { $0[$1.startedAt] = $1.sendCount ?? 1 }
        }
        return attempt
    }

    /// - parameters:
    ///   - draftID: The draft of these attempts. All others can have an equal one, also if a page has them open, or if the server did not have
    ///     them at the last question.
    func question(about attempts: [SendAttempt], of draftID: String?, owner: LoginSession) -> [SendAttempt] {
        guard attempts.contains(where: \.isAnswer) else { return attempts }
        let others = store.allDrafts(of: owner).filter { $0.id != draftID }.flatMap(\.attempts)
        return attempts.map { attempt in
            var attempt = knowingOthers(attempt, owner: owner)
            attempt.countTwins(among: others)
            return attempt
        }
    }

    private func key(_ conversationID: String, _ owner: LoginSession) -> String { owner.uniqueID + "/" + conversationID }

    // MARK: -

    /// What the draft knew before a send. It is right again if the server refuses that one.
    typealias Earlier = (attempts: [SendAttempt], sentContent: MessageDraft.Content?, lastSentAt: Date?, isKnownMissing: Bool?)

    /// The page of this message has closed before the server answered.
    func follow(_ answer: Future<URLResponse?, Error>, of draft: MessageDraft, earlier: Earlier, owner: LoginSession) {
        let start = draft.lastSentAt ?? Clock.now
        answer
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self, case .failure(let error) = completion else { return }
                    if !SendAttempt.canHaveArrived(after: error, seconds: Clock.now.timeIntervalSince(start)) {
                        wasRefused(draft, earlier: earlier, of: owner)
                    } else if SendAttempt.isOver(after: error) {
                        askOnce(for: draft, earlier: earlier, of: owner)
                    }
                },
                receiveValue: { [weak self] _ in self?.didFind(draft, of: owner) }
            )
            .store(in: &followed)
    }

    /// The server has said no, so there is nothing to wait for.
    private func wasRefused(_ draft: MessageDraft, earlier: Earlier, of session: LoginSession) {
        // Also while a page has it open. That page saves only what the person changes, so without this the message would look for minutes as if
        // it was on its way.
        guard isAsItWas(draft, in: store.allDrafts(of: session)) else { return }
        var refused = draft
        (refused.attempts, refused.sentContent, refused.lastSentAt, refused.isKnownMissing) = earlier
        try? store.updateAttempts(of: refused, of: session)
    }

    private func askOnce(for draft: MessageDraft, earlier: Earlier, of session: LoginSession) {
        guard let env else { return }
        ask(env, session, question(about: draft.attempts.suffix(1), of: draft.id, owner: session))
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { _ in },
                receiveValue: { [weak self] outcomes in
                    if outcomes == [.sent] {
                        self?.didFind(draft, of: session)
                    } else if outcomes == [.notSent] {
                        self?.wasRefused(draft, earlier: earlier, of: session)
                    }
                }
            )
            .store(in: &followed)
    }

    private func didFind(_ draft: MessageDraft, of session: LoginSession) {
        guard isAsItWas(draft, of: session) else { return }
        store.remove(draft.id, of: session)
        // The app has perhaps not seen the answer of the server, so nothing else says that there is a new message.
        if let env, env.currentSession == session {
            env.database.performWriteTask { client in
                GetUnansweredSentMessages.forgetAnswers(in: client)
                if let id = draft.conversationID, let attempt = draft.attempts.last, attempt.isAnswer {
                    InboxMessageListItem.didWrite(attempt.parameters.body, at: attempt.startedAt, in: id, of: session.uniqueID, client: client)
                }
                try? client.save()
            }
        }
        NotificationCenter.default.post(name: GetUnansweredSentMessages.didSend, object: nil)
        guard let env, env.sessionOnScreen == session else { return }
        let text = FamilySender.textOfSuccess(
            [draft.attempts.last?.target].compactMap { $0 },
            conversationCount: draft.attempts.last?.conversationCount ?? 1
        )
        let leftOutCount = store.leftOutCount(ofDraft: draft.id, of: session)
        if leftOutCount == 0, draft.conversationID != nil, draft.conversationID == conversationOnScreen { return UIAccessibility.announce(text) }
        env.topViewController?.snackBarOnScreen().showSent(text, leftOutCount: leftOutCount)
    }

    /// "Not Sent" must be true. So the app says it only if the server has a clear answer, and not before the waiting is over.
    private func didNotFind(_ draft: MessageDraft, outcome: SendAttempt.Outcome, of session: LoginSession) {
        guard let lastSentAt = draft.lastSentAt, Clock.now.timeIntervalSince(lastSentAt) >= MessageDraft.waitingTime else { return }
        // If only some receivers lack it, it was sent.
        let isMissing = outcome == .notSent
        guard isMissing != (draft.isKnownMissing ?? false), isAsItWas(draft, of: session) else { return }
        // It can have learned of other messages since the question.
        guard var current = store.drafts(of: session).first(where: { $0.id == draft.id }) else { return }
        current.isKnownMissing = isMissing
        try? store.save(current, of: session)
    }

    /// In the meantime the person can have opened it, changed it, sent it again or logged out.
    private func isAsItWas(_ draft: MessageDraft, of session: LoginSession) -> Bool {
        isAsItWas(draft, in: store.drafts(of: session))
    }

    private func isAsItWas(_ draft: MessageDraft, in drafts: [MessageDraft]) -> Bool {
        drafts.contains {
            $0.id == draft.id
                && $0.lastSentAt == draft.lastSentAt
                && $0.content == draft.content
                && $0.isIndividual == draft.isIndividual
                && $0.attachments == draft.attachments
                && $0.attempts.count == draft.attempts.count
        }
    }

    /// The timer can be late. A new plan would then drop the look that is due, and the next one is minutes away.
    private func didChangeDrafts() {
        if let nextLookAt, nextLookAt <= Clock.now { look() } else { planNextLook() }
    }

    private func planNextLook() {
        timer?.invalidate()
        nextLookAt = nil
        guard let env, let session = env.currentSession else { return }
        let now = Clock.now
        let next = store.drafts(of: session)
            .filter { $0.state == .waiting }
            .compactMap(\.lastSentAt)
            .flatMap { sentAt in Self.moments.map { sentAt.addingTimeInterval($0) } }
            .map { $0.addingTimeInterval(Self.delay) }
            .filter { $0 > now }
            .min()
        guard let next else { return }

        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            self?.nextLookAt = nil
            // The row can have another state now, also if the server does not answer.
            NotificationCenter.default.post(name: MessageDraftStore.didChange, object: nil)
            self?.look()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        nextLookAt = next
    }
}
