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

import Foundation

/// What the server says on the open line, and what the app does when the line ends.
///
/// The line only says that something is new, and never what. The app then loads it in the normal way. Without a line all works as before, so
/// nobody hears of a line that is not there.
struct LivelineRules {

    enum Signal: Equatable {
        /// The server listens for this person from now on. What came before must be loaded once.
        case ready
        case conversation(id: String)
        /// The number of unread messages. The server counts it later than the message.
        case unread
    }

    enum Status: Equatable {
        case on
        case off
        /// No answer, for example in a lift.
        case unknown
    }

    enum End: Equatable {
        case code(Int)
        /// Something before the program has answered, and there was no line.
        case refused(httpStatus: Int)
        case network
    }

    enum Step: Equatable {
        case tryAgain(after: TimeInterval)
        case renewKey
        /// Until the app comes to the front again.
        case stop
    }

    private enum Code {
        static let serverGoes = 1001
        static let keyRefused = 4401
        static let switchedOff = 4410
        static let tooMany = 4429
    }

    private static let version = 1
    private static let longestWait: TimeInterval = 60

    private var tries = 0
    private var refusals = 0
    private let random: () -> Double

    /// - parameters:
    ///   - random: A number from 0 to 1. Not all phones may come back in the same second.
    init(random: @escaping () -> Double = { .random(in: 0...1) }) {
        self.random = random
    }

    // MARK: - Words of the server

    static func signal(in text: String) -> Signal? {
        struct Frame: Decodable {
            let v: Int
            let type: String
            let id: String?
        }
        guard let frame = try? JSONDecoder().decode(Frame.self, from: Data(text.utf8)), frame.v == version else { return nil }
        switch frame.type {
        case "ready": return .ready
        case "unread": return .unread
        case "conversation":
            guard let id = frame.id, !id.isEmpty, id.count < 20, id.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            return .conversation(id: id)
        default: return nil
        }
    }

    /// - parameters:
    ///   - httpStatus: Nil without an answer.
    static func status(httpStatus: Int?, body: Data?) -> Status {
        struct Answer: Decodable {
            let v: Int
            let on: Bool
        }
        guard let httpStatus, httpStatus < 500, httpStatus != 429 else { return .unknown }
        guard httpStatus == 200, let answer = body.flatMap({ try? JSONDecoder().decode(Answer.self, from: $0) }) else { return .off }
        return answer.v == version && answer.on ? .on : .off
    }

    /// - parameters:
    ///   - reason: The program writes its code there too, in case the system does not hand over a code that it does not know.
    static func end(closeCode: Int?, reason: String?, httpStatus: Int?) -> End {
        let ownCodes = 4000...4999
        if let closeCode, ownCodes.contains(closeCode) { return .code(closeCode) }
        if let code = reason.flatMap({ Int($0) }), ownCodes.contains(code) { return .code(code) }
        if let closeCode, closeCode > 0 { return .code(closeCode) }
        // 101 is the answer of a line that was open.
        if let httpStatus, httpStatus != 101 { return .refused(httpStatus: httpStatus) }
        return .network
    }

    // MARK: - Steps

    mutating func didBecomeReady() {
        refusals = 0
    }

    /// Only a line that has lasted for some time starts the waits from the beginning. Else a program that falls over at once would get a new
    /// line, and a new load, each second.
    mutating func didLast() {
        tries = 0
    }

    /// The question for a new key had no answer. So nobody has refused the new key yet.
    mutating func renewalDidFail() -> Step {
        refusals = 0
        return waitBeforeNextTry()
    }

    mutating func step(after end: End) -> Step {
        switch end {
        case .code(Code.keyRefused), .refused(httpStatus: 401):
            refusals += 1
            return refusals < 2 ? .renewKey : .stop
        case .code(Code.switchedOff), .refused(httpStatus: 404):
            return .stop
        case .code(Code.tooMany), .refused(httpStatus: 429):
            tries += 1
            return .tryAgain(after: Self.longestWait * (1 + random() / 2))
        case .code(Code.serverGoes) where tries == 0:
            tries += 1
            return .tryAgain(after: 1 + 4 * random())
        case .code, .refused, .network:
            return waitBeforeNextTry()
        }
    }

    private mutating func waitBeforeNextTry() -> Step {
        let wait = min(pow(2, Double(tries)), Self.longestWait)
        // No wait is longer than the longest one, and the number does not grow for ever.
        tries = min(tries + 1, 10)
        return .tryAgain(after: wait * (1 - random() / 2))
    }
}
