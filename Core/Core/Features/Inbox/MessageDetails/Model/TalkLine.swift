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

/// What stands above the field of a conversation: who gets the next message, and what is in its way.
///
/// It is made only from the stored list, and it carries the people whom it shows. So the button can give back exactly the line with which it was
/// drawn, and `TalkReceivers` sees if the list is another one now.
struct TalkLine: Equatable {

    enum Kind {
        /// `text` is names, and "To" stands before it.
        case names
        /// More than one family. `text` is a sentence with numbers.
        case several
        /// The person must choose.
        case nobody
    }

    enum Waiting {
        case guardians, logins

        var text: String {
            switch self {
            case .guardians: String(localized: "Finding the guardians…", bundle: .core)
            case .logins: String(localized: "Checking who can read the answer…", bundle: .core)
            }
        }
    }

    struct Note: Equatable, Hashable {
        let text: String
        let isRed: Bool
    }

    let receiverIDs: Set<String>
    let kind: Kind
    let text: String
    /// The same for VoiceOver, which reads no brackets.
    private let textToSpeak: String
    let isStrong: Bool
    /// Why the button does not work yet. The page shows it only if it lasts.
    let waiting: Waiting?
    /// The question about the guardians has failed, and the person can ask again.
    let canRetry: Bool
    let notes: [Note]

    /// - parameters:
    ///   - isLocked: Nobody can be taken out any more, for example because the message has perhaps arrived.
    init(of receivers: TalkReceivers, isLocked: Bool = false) {
        let names = TalkNames(receivers.everybody)
        let people = receivers.people
        receiverIDs = Set(people.map(\.id))
        waiting = receivers.question == .asking ? .guardians : receivers.isAskingForLogins ? .logins : nil
        canRetry = receivers.question == .failed
        isStrong = receivers.isStrong || !receivers.newIDs.isEmpty

        // Before the answer about the guardians, two of one family can look like two families.
        let families: TalkReceivers.Families = waiting == .guardians || canRetry ? .one : receivers.families
        switch families {
        case _ where people.isEmpty:
            kind = .nobody
            text = String(localized: "Choose who gets the answer", bundle: .core)
            textToSpeak = text
        case .one:
            kind = .names
            text = names.text(of: people, newIDs: receivers.newIDs)
            textToSpeak = names.text(of: people, newIDs: receivers.newIDs, isSpoken: true)
        case .several(let count):
            kind = .several
            text = String(localized: "The answer goes to \(count) families, \(people.count) people.", bundle: .core)
            textToSpeak = text
        case .notKnown:
            kind = .several
            text = AnswerReach.text(people.count)
            textToSpeak = text
        }

        var notes: [Note] = []
        if let text = Self.outsidersText(receivers.outsiders.map(\.displayName), isLocked: isLocked) { notes.append(.init(text: text, isRed: true)) }
        if canRetry {
            notes.append(.init(text: String(localized: "The guardians could not be found. The message waits until they are.", bundle: .core), isRed: true))
        }
        if let text = Self.unreachedText(receivers.unreached.map(names.name(of:)), canWriteToGuardians: receivers.canWriteToGuardians) {
            notes.append(.init(text: text, isRed: true))
        }
        if let text = Self.withoutLoginText(receivers.withoutLogin.map(names.name(of:))) {
            notes.append(.init(text: text, isRed: receivers.hasStoppedForReading))
        }
        if let text = PeopleNames.maybeUnreadText(receivers.maybeUnread.map(names.name(of:))) {
            notes.append(.init(text: text, isRed: receivers.hasStoppedForReading))
        }
        // While the app still asks, they can come into the list.
        if !receivers.leftOut.isEmpty, waiting != .guardians, !canRetry {
            notes.append(.init(text: Self.leftOutText(receivers.leftOut.map(names.name(of:))), isRed: false))
        }
        self.notes = notes
    }

    /// All of it in one sentence after the other, for VoiceOver. It says at once why the button waits.
    var spokenText: String {
        let first = kind == .names ? String(localized: "To \(textToSpeak)", bundle: .core, comment: "Names of those who get the message") : textToSpeak
        return ([first] + notes.map(\.text) + [waiting?.text].compactMap { $0 }).joined(separator: ". ").replacingOccurrences(of: "..", with: ".")
    }

    /// For the button while it is off. VoiceOver says it from the first moment.
    var reasonItIsOff: String? {
        waiting?.text ?? notes.first(where: \.isRed)?.text ?? (kind == .nobody ? text : nil)
    }

    static func leftOutText(_ names: [String]) -> String {
        String(localized: "\(ListFormatter.localizedString(from: names)) will not get the answer.", bundle: .core)
    }

    private static func outsidersText(_ names: [String], isLocked: Bool) -> String? {
        guard let name = names.first else { return nil }
        guard names.count == 1 else {
            let list = ListFormatter.localizedString(from: names)
            if isLocked { return String(localized: "\(list) are not in this conversation. Write a new message.", bundle: .core) }
            return String(localized: "\(list) are not in this conversation. Remove them, or write a new message.", bundle: .core)
        }
        if isLocked { return String(localized: "\(name) is not in this conversation. Write a new message.", bundle: .core) }
        return String(localized: "\(name) is not in this conversation. Remove \(name), or write a new message.", bundle: .core)
    }

    private static func unreachedText(_ names: [String], canWriteToGuardians: Bool) -> String? {
        guard let name = names.first else { return nil }
        guard names.count == 1 else {
            let list = ListFormatter.localizedString(from: names).withoutFullStop
            return String(localized: "These students have no login of their own, so nobody can read an answer here: \(list).", bundle: .core)
        }
        let text = String(localized: "\(name) has no login of their own, so nobody can read an answer here.", bundle: .core)
        return canWriteToGuardians ? text + " " + String(localized: "Write a new message to the guardians instead.", bundle: .core) : text
    }

    private static func withoutLoginText(_ names: [String]) -> String? {
        guard let name = names.first else { return nil }
        guard names.count == 1 else {
            let list = ListFormatter.localizedString(from: names).withoutFullStop
            return String(localized: "These students have no login of their own and cannot read the answer alone: \(list).", bundle: .core)
        }
        return String(localized: "\(name) has no login of their own and cannot read the answer alone.", bundle: .core)
    }
}

/// The names in a conversation, as short as they can be without a doubt about who it is.
struct TalkNames {
    private let namesByID: [String: String]
    /// They stand before the name, as in "Ustadha Maryam". Alone, they name nobody.
    private static let titles: Set<String> = [
        "ustadh", "ustadha", "ustad", "ustada", "ustaz", "ustaza", "imam", "shejk", "sheikh", "sheikha", "shaykh", "shaykha", "hafiz", "dr", "dr."
    ]

    /// - parameters:
    ///   - everybody: All others in the conversation, also those who do not get the message.
    ///   - isForTitle: The title has little room, and nobody decides by it who gets a message. So teachers and people without a role are short too.
    init(_ everybody: [TalkReceivers.Person], isForTitle: Bool = false) {
        let count = Dictionary(grouping: everybody) { Self.first($0.name).lowercased() }.mapValues(\.count)
        namesByID = everybody.reduce(into: [:]) { names, person in
            // A teacher is called by the whole name. Somebody without a role can be anybody.
            let isShort = (isForTitle || [.pupil, .guardian].contains(person.part)) && count[Self.first(person.name).lowercased()] == 1
            names[person.id] = isShort ? Self.first(person.name) : person.name
        }
    }

    func name(of person: TalkReceivers.Person) -> String { namesByID[person.id] ?? person.name }

    /// Nil for somebody who has left the conversation.
    func name(ofID id: String) -> String? { namesByID[id] }

    /// All names, and then with one name less each time, for a place where they do not fit. No name is ever cut.
    func titles(of people: [TalkReceivers.Person]) -> [String] {
        let names = people.map(name(of:))
        let shorter = (1..<max(names.count, 1)).reversed().map { count in
            String(localized: "\(names.prefix(count).joined(separator: ", ")) + \(names.count - count) more", bundle: .core)
        }
        return [ListFormatter.localizedString(from: names)] + shorter
    }

    /// Only people who are teachers and nothing else can be a number. Everybody else has a right to a name.
    /// - parameters:
    ///   - newIDs: They are marked as new.
    func text(of people: [TalkReceivers.Person], newIDs: Set<String> = [], isSpoken: Bool = false) -> String {
        let teachers = people.filter { $0.isOnlyTeacher && !newIDs.contains($0.id) }
        let isCounted = teachers.count > 1 && (teachers.count < people.count || teachers.count > 3)
        let named = isCounted ? people.filter { person in !teachers.contains { $0.id == person.id } } : people
        var names = named.map { person in
            let name = name(of: person)
            guard newIDs.contains(person.id) else { return name }
            return isSpoken
                ? String(localized: "\(name), new", bundle: .core, comment: "Somebody who gets the message since a moment ago")
                : String(localized: "\(name) (new)", bundle: .core, comment: "Somebody who gets the message since a moment ago")
        }
        if isCounted { names.append(String(localized: "\(teachers.count) teachers", bundle: .core)) }
        return ListFormatter.localizedString(from: names)
    }

    private static func first(_ name: String) -> String {
        let words = name.split(separator: " ")
        guard let first = words.first else { return name }
        return words.prefix(titles.contains(first.lowercased()) ? 2 : 1).joined(separator: " ")
    }
}
