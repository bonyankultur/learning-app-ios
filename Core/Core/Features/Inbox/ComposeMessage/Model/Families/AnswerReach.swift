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

/// An older conversation can have more than one family, and Canvas cannot split it. So the page says how far an answer goes.
struct AnswerReach {

    enum Guardians {
        case loading
        /// The server has not answered, or there was nothing to ask.
        case notKnown
        /// By the ID of the pupil.
        case known([String: Set<String>])
    }

    var guardians: Guardians
    /// Nil if the conversation belongs to none. Then nobody can say whose guardians they are.
    let course: Context?
    let pupilIDs: [String]
    private let parts: [String: FamilyAnswer.Part]

    init(of conversation: Conversation) {
        let context = conversation.contextCode.flatMap { Context(canvasContextID: $0) }
        let course = context?.contextType == .course ? context : nil
        self.course = course
        parts = Dictionary(conversation.audience.map { ($0.id, FamilyAnswer.Part($0, in: course)) }, uniquingKeysWith: { first, _ in first })
        pupilIDs = parts.filter { $0.value == .pupil }.map(\.key).sorted()
        // With one person beside the teachers there is nothing to find out.
        let isQuestion = course != nil && !pupilIDs.isEmpty && parts.values.filter { $0 != .teacher }.count > 1
        guardians = isQuestion ? .loading : .notKnown
    }

    /// Whether it is about the same people with the same roles. Then the answer of the server is the same too.
    func isSameQuestion(as other: AnswerReach) -> Bool { course == other.course && parts == other.parts }

    enum Count: Equatable {
        case oneFamily
        case families(Int)
        /// More than one, or nobody knows. The number would be a guess.
        case notKnown
    }

    func count(ofReceivers receiverIDs: Set<String>) -> Count {
        let people = receiverIDs.filter { parts[$0] != .teacher }
        let families = families.filter { !$0.isDisjoint(with: people) }
        let others = people.filter { id in
            if families.contains(where: { $0.contains(id) }) { return false }
            // Most of them belong to the pupil. The line must not come and go in each talk of one family.
            if case .loading = guardians, parts[id] == .guardian { return false }
            return true
        }
        guard families.count + others.count > 1 else { return .oneFamily }
        // The number of families must be right, or it is not there.
        guard case .known = guardians, others.isEmpty else { return .notKnown }
        return .families(families.count)
    }

    /// Nil if the answer stays in one family.
    func textForTeacher(receiverIDs: Set<String>) -> String? {
        switch count(ofReceivers: receiverIDs) {
        case .oneFamily: nil
        case .notKnown: Self.text(receiverIDs.count)
        case .families(let count): String(localized: "The answer goes to \(count) families, \(receiverIDs.count) people.", bundle: .core)
        }
    }

    static func text(_ receiverCount: Int) -> String {
        String(localized: "The answer goes to \(receiverCount) people.", bundle: .core)
    }

    /// Brothers and sisters with the same guardian are one family.
    private var families: [Set<String>] {
        var guardianIDs: [String: Set<String>] = [:]
        if case .known(let found) = guardians { guardianIDs = found }
        return pupilIDs.reduce(into: []) { families, pupilID in
            let family = Set([pupilID]).union(guardianIDs[pupilID] ?? [])
            let same = families.filter { !$0.isDisjoint(with: family) }
            families.removeAll { !$0.isDisjoint(with: family) }
            families.append(same.reduce(family) { $0.union($1) })
        }
    }
}
