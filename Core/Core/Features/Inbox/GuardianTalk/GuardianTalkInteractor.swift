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

/// A guardian among the contacts of one pupil, in the class from which the teacher has come.
public struct GuardianOfPupil: Equatable {
    /// The one of Canvas.
    let id: String
    let pupilID: String
    let pupilName: String
    /// As the list of contacts has it. It never says who the person is, see `GuardianTalk.contactText`.
    let contactName: String
    let course: Context

    public init(id: String, contactName: String, pupilID: String, pupilName: String, course: Context) {
        self.id = id
        self.contactName = contactName
        self.pupilID = pupilID
        self.pupilName = pupilName
        self.course = course
    }

    static func text(ofPupil name: String) -> String {
        String(localized: "Guardian of \(name)", bundle: .core, comment: "Below the name of the guardian")
    }
}

/// What the app has learned before the page opens.
public struct GuardianTalk: Equatable {
    let guardian: GuardianOfPupil
    /// The one that Canvas has for this ID, and not the one of the contacts. If another server ever gave a wrong ID, the teacher sees it.
    let name: String
    /// The one that all people of the class know. A teacher can have a private name for it, and the guardian must not read that.
    let courseName: String
    /// Nil if there is none for sure, and also if nobody knows.
    let conversationID: String?

    /// The teacher has written here since the contacts were open.
    var hasWritten = false

    /// For the teacher, if the first name of the contact is nowhere in the name of the account. The title has only that one. It says it and stops
    /// nothing: people are called by more than one name, and only the teacher can know if this is the right one.
    var contactText: String? {
        guard !hasWritten, !Self.hasFirstName(of: guardian.contactName, in: name) else { return nil }
        return String(localized: "The list of contacts says \(guardian.contactName.withoutFullStop).", bundle: .core)
    }

    /// "Anna-Karin" and "Anna Karin" are the same, and the family name can stand first. But "Ali" is not in "Alina".
    private static func hasFirstName(of contactName: String, in name: String) -> Bool {
        let words = { (text: String) in
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split(whereSeparator: \.isWhitespace)
        }
        let known = Set(words(name).flatMap { $0.split(separator: "-") + [Substring($0.filter { $0 != "-" })] })
        guard let first = words(contactName).first else { return true }
        return first.split(separator: "-").allSatisfy(known.contains) || known.contains(Substring(first.filter { $0 != "-" }))
    }
}

/// A message about a child must never reach a wrong person. So Canvas has the last word before a page to write opens.
public struct GuardianTalkInteractor {
    private let env: AppEnvironment
    private let longestCheck: DispatchQueue.SchedulerTimeType.Stride
    private let longestSearch: DispatchQueue.SchedulerTimeType.Stride

    public init(env: AppEnvironment) {
        self.init(env: env, longestCheck: 10, longestSearch: 5)
    }

    /// - parameters:
    ///   - longestSearch: A new conversation is always right, so nobody waits long for an old one.
    init(env: AppEnvironment, longestCheck: DispatchQueue.SchedulerTimeType.Stride, longestSearch: DispatchQueue.SchedulerTimeType.Stride) {
        self.env = env
        self.longestCheck = longestCheck
        self.longestSearch = longestSearch
    }

    /// - returns: Nil if this person is not a guardian of this pupil in this class now, if this teacher may not write to them, or if Canvas does
    ///   not say it.
    public func talk(with guardian: GuardianOfPupil) -> AnyPublisher<GuardianTalk?, Never> {
        // While the app works for another account, the answer would be the one for that person.
        guard let session = env.currentSession, session.canWriteMessages, !env.root.isBusyForAnotherAccount, guardian.id != session.userID else {
            return Just(nil).eraseToAnyPublisher()
        }
        return name(of: guardian, for: session)
            .zip(courseName(of: guardian.course), conversations(with: guardian, for: session))
            .receive(on: DispatchQueue.main)
            .map { [env] name, courseName, conversations -> GuardianTalk? in
                guard let name, let courseName, env.currentSession == session else { return nil }
                let newest = conversations
                    .filter { $0.isInClass(of: guardian, named: courseName) }
                    .max { $0.lastDate < $1.lastDate }
                return GuardianTalk(guardian: guardian, name: name, courseName: courseName, conversationID: newest?.id.value)
            }
            .eraseToAnyPublisher()
    }

    private func name(of guardian: GuardianOfPupil, for session: LoginSession) -> AnyPublisher<String?, Never> {
        env.api
            .exhaust(GetGuardiansRequest(userID: session.userID, course: guardian.course, pupilIDs: [guardian.pupilID]))
            .map { guardians, _ -> String? in
                guardians.first { $0.id.value == guardian.id && $0.pupilIDs.contains(guardian.pupilID) }?.name.nilIfEmpty
            }
            .replaceError(with: nil)
            .timeout(longestCheck, scheduler: DispatchQueue.main)
            .replaceEmpty(with: nil)
            .eraseToAnyPublisher()
    }

    /// With a private name for the class, Canvas gives that one as the name, and the real one beside it.
    private func courseName(of course: Context) -> AnyPublisher<String?, Never> {
        env.api
            .makeRequest(GetCourseRequest(courseID: course.id, include: []))
            .map { course, _ -> String? in course.original_name?.nilIfEmpty ?? course.name?.nilIfEmpty }
            .replaceError(with: nil)
            .timeout(longestCheck, scheduler: DispatchQueue.main)
            .replaceEmpty(with: nil)
            .eraseToAnyPublisher()
    }

    /// Canvas never takes a person out of a conversation, and it names all of them, also those without an account today. So the IDs say for sure who
    /// can read it. If one of the lists is missing, there can be a newer one in it, and then a new conversation is the right answer.
    private func conversations(with guardian: GuardianOfPupil, for session: LoginSession) -> AnyPublisher<[APIConversation], Never> {
        let scopes: [GetConversationsRequest.Scope?] = [nil, .sent, .archived]
        let lists = scopes.map { scope in
            env.api
                .exhaust(GetConversationsRequest(
                    include: [],
                    perPage: 100,
                    scope: scope,
                    filter: guardian.course.canvasContextID,
                    secondFilter: "user_\(guardian.id)"
                ))
                .map { conversations, _ in conversations }
        }
        return Publishers.MergeMany(lists)
            .collect()
            .map { lists in lists.flatMap { $0 }.filter { $0.isOnly(with: guardian, for: session) } }
            .replaceError(with: [])
            .timeout(longestSearch, scheduler: DispatchQueue.main)
            .replaceEmpty(with: [])
            .eraseToAnyPublisher()
    }
}

private extension APIConversation {

    var lastDate: Date { [last_message_at, last_authored_message_at].compactMap { $0 }.max() ?? .distantPast }

    /// Both lists of people must say it, and no word of the server may be missing.
    func isOnly(with guardian: GuardianOfPupil, for session: LoginSession) -> Bool {
        Set((audience ?? []).map(\.value)) == [guardian.id]
            && Set(participants.map(\.id.value)).subtracting([session.userID]) == [guardian.id]
            && cannot_reply != true
    }

    /// If the teacher is an administrator too, Canvas gives the school as the code, and only the name says the class. A message from the school has
    /// the name of the school there.
    func isInClass(of guardian: GuardianOfPupil, named courseName: String) -> Bool {
        if context_code == guardian.course.canvasContextID { return true }
        return context_code?.hasPrefix("account_") == true && context_name == courseName
    }
}
