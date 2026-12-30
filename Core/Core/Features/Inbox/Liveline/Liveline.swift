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

/// Keeps a line to the school's server open while the app is in front, so that a new message is there at once.
///
/// It says nothing to the person, also not when it is missing: then all works as without it, with notices and pulls. The server decides with its
/// status if there is a line, so it can be switched off without a new version of the app.
public final class Liveline {
    public static let shared = Liveline()

    enum News: Equatable {
        /// The line is new. All that came before it must be loaded once.
        case everything
        case conversation(id: String)
    }

    private static let timeUntilReady: TimeInterval = 20
    private static let timeBetweenPings: TimeInterval = 25
    /// See `LivelineRules.didLast`.
    private static let timeToLast: TimeInterval = 30
    /// The number changes for many messages together.
    private static let timeToCollect: TimeInterval = 0.3

    let didHear = PassthroughSubject<News, Never>()
    /// The server listens for the person on the screen. Each new message comes over the line then.
    private(set) var isReady = false

    private let transport: LivelineTransport
    private let scheduler: AnySchedulerOf<DispatchQueue>
    private let makeRules: () -> LivelineRules
    private var subscriptions = Set<AnyCancellable>()

    private var isInFront = false
    /// Whose line this is. Set also while there is none, for example between two tries.
    private var person: LoginSession?
    private var rules: LivelineRules
    private var isThere = false
    private var connection: LivelineConnection?
    private var isPingOnItsWay = false
    private var isCountDue = false
    /// Something came while another account had the app for its work in the background.
    private var hasMissedNews = false
    /// Whatever has begun before the last change is of no interest any more, for example an answer for the person before.
    private var turn = 0

    init(
        transport: LivelineTransport = LivelineWebTransport(),
        scheduler: AnySchedulerOf<DispatchQueue> = .main,
        makeRules: @escaping () -> LivelineRules = { LivelineRules() }
    ) {
        self.transport = transport
        self.scheduler = scheduler
        self.makeRules = makeRules
        self.rules = makeRules()
    }

    public func start() {
        let center = NotificationCenter.default
        center.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.appIsInFront(true) }
            .store(in: &subscriptions)
        center.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in self?.appIsInFront(false) }
            .store(in: &subscriptions)
        center.publisher(for: AppEnvironment.personDidChange)
            .sink { [weak self] _ in self?.lookWhoIsHere() }
            .store(in: &subscriptions)
        center.publisher(for: AppEnvironment.accountAtWorkDidChange)
            // The account is not complete in the moment of the change.
            .receive(on: scheduler)
            .sink { [weak self] _ in self?.catchUp() }
            .store(in: &subscriptions)
    }

    private func appIsInFront(_ isInFront: Bool) {
        self.isInFront = isInFront
        lookWhoIsHere()
    }

    /// For the page of one conversation.
    func news(of conversationID: String) -> AnyPublisher<Void, Never> {
        didHear
            .filter { $0 == .everything || $0 == .conversation(id: conversationID) }
            .map { _ in }
            .eraseToAnyPublisher()
    }

    // MARK: - Person

    /// Only the account on the screen has a line, and only with the own key of its person. In a child's view the key is the one of the parent,
    /// and the server cannot see for whom the app would use what it hears.
    private var personForLine: LoginSession? {
        guard isInFront, SchoolLogin.servesPupils,
              // Not `sessionOnScreen`: at a logout, that one is still the person who leaves when `personDidChange` comes.
              let session = AppEnvironment.shared.sessionOpenedByPerson,
              session.masquerader == nil,
              // The key must not go out in the clear.
              session.baseURL.scheme == "https"
        else { return nil }
        return session
    }

    private func lookWhoIsHere() {
        let personNow = personForLine
        guard personNow != person else { return }
        endLine()
        person = personNow
        rules = makeRules()
        isThere = false
        if person != nil { askStatus() }
    }

    /// The download at night can have another account open. Then no request would be for this person.
    private var isPersonAtWork: Bool {
        let env = AppEnvironment.shared
        return person != nil && env.sessionOpenedByPerson == person && env.currentSession == person
    }

    // MARK: - Line

    private func askStatus() {
        guard let person else { return }
        let turn = nextTurn()
        transport.askStatus(of: person.baseURL) { [weak self] status in
            guard let self, self.turn == turn else { return }
            switch status {
            case .on:
                isThere = true
                connect()
            case .off: break
            case .unknown: take(rules.step(after: .network))
            }
        }
    }

    private func connect() {
        guard let person else { return }
        guard isPersonAtWork, let key = AppEnvironment.shared.currentSession?.accessToken else {
            return take(rules.step(after: .network))
        }
        let turn = nextTurn()
        connection = transport.connect(
            to: person.baseURL,
            key: key,
            didHear: { [weak self] text in
                if self?.turn == turn { self?.hear(text) }
            },
            didEnd: { [weak self] end in
                if self?.turn == turn { self?.lineDidEnd(end) }
            }
        )
        after(Self.timeUntilReady) { line in
            if !line.isReady { line.lineDidEnd(.network) }
        }
    }

    private func lineDidEnd(_ end: LivelineRules.End) {
        endLine()
        take(rules.step(after: end))
    }

    private func endLine() {
        nextTurn()
        isReady = false
        // A new line loads everything.
        hasMissedNews = false
        isPingOnItsWay = false
        connection?.close()
        connection = nil
    }

    private func take(_ step: LivelineRules.Step) {
        switch step {
        case .stop: break
        case .renewKey: renewKey()
        case .tryAgain(let wait):
            nextTurn()
            after(wait) { line in
                if line.isThere { line.connect() } else { line.askStatus() }
            }
        }
    }

    /// A normal request. If Canvas refuses the key too, the app gets a new one in its usual way. If Canvas takes it, nothing is renewed: a fault
    /// of the program must not end a good login.
    private func renewKey() {
        guard isPersonAtWork else { return take(rules.renewalDidFail()) }
        let turn = nextTurn()
        AppEnvironment.shared.api.makeRequest(GetConversationsUnreadCountRequest()) { [weak self] _, response, _ in
            performUIUpdate {
                guard let self, self.turn == turn else { return }
                if response is HTTPURLResponse {
                    self.connect()
                } else {
                    self.take(self.rules.renewalDidFail())
                }
            }
        }
    }

    private func sendPing() {
        // The system answers the pings of the server without a word to the app. So only an own one shows that the line is dead, for example after
        // the change from Wi-Fi to the mobile network.
        guard !isPingOnItsWay else { return lineDidEnd(.network) }
        isPingOnItsWay = true
        let turn = turn
        connection?.ping { [weak self] in
            if self?.turn == turn { self?.isPingOnItsWay = false }
        }
        after(Self.timeBetweenPings) { $0.sendPing() }
    }

    // MARK: - Words of the server

    private func hear(_ text: String) {
        guard let signal = LivelineRules.signal(in: text) else { return }
        // No page can load now, because the request would have the login of the other account.
        if !isPersonAtWork { hasMissedNews = true }
        switch signal {
        case .ready:
            guard !isReady else { return }
            isReady = true
            after(Self.timeToLast) { $0.rules.didLast() }
            after(Self.timeBetweenPings) { $0.sendPing() }
            if isPersonAtWork { loadEverything() }
        case .conversation(let id):
            if isReady, isPersonAtWork { didHear.send(.conversation(id: id)) }
        case .unread:
            if isPersonAtWork { askForCount() }
        }
    }

    private func catchUp() {
        guard hasMissedNews, isReady, isPersonAtWork else { return }
        hasMissedNews = false
        loadEverything()
    }

    private func loadEverything() {
        askForCount()
        didHear.send(.everything)
    }

    private func askForCount() {
        guard !isCountDue else { return }
        isCountDue = true
        scheduler.schedule(after: scheduler.now.advanced(by: .seconds(Self.timeToCollect))) { [weak self] in
            self?.isCountDue = false
            UnreadMessageCount.shared.ask()
        }
    }

    // MARK: - Time

    @discardableResult
    private func nextTurn() -> Int {
        turn += 1
        return turn
    }

    /// Does nothing if the line has changed since.
    private func after(_ time: TimeInterval, _ action: @escaping (Liveline) -> Void) {
        let turn = turn
        scheduler.schedule(after: scheduler.now.advanced(by: .seconds(time))) { [weak self] in
            guard let self, self.turn == turn else { return }
            action(self)
        }
    }
}
