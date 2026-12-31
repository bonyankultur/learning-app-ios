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
    let course: Context
    let courseName: String

    public init(id: String, pupilID: String, pupilName: String, course: Context, courseName: String) {
        self.id = id
        self.pupilID = pupilID
        self.pupilName = pupilName
        self.course = course
        self.courseName = courseName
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
    /// Nil if there is none for sure, and also if nobody knows.
    let conversationID: String?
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
            .zip(conversationID(with: guardian, for: session))
            .receive(on: DispatchQueue.main)
            .map { [env] name, conversationID -> GuardianTalk? in
                guard let name, env.currentSession == session else { return nil }
                return GuardianTalk(guardian: guardian, name: name, conversationID: conversationID)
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

    /// Canvas never takes a person out of a conversation, and it names all of them, also those without an account today. So the IDs say for sure who
    /// can read it. If one of the lists is missing, there can be a newer one in it, and then a new conversation is the right answer.
    private func conversationID(with guardian: GuardianOfPupil, for session: LoginSession) -> AnyPublisher<String?, Never> {
        let scopes: [GetConversationsRequest.Scope?] = [nil, .sent, .archived]
        let lists = scopes.map { scope in
            env.api
                .exhaust(GetConversationsRequest(include: [], perPage: 100, scope: scope, filter: "user_\(guardian.id)"))
                .map { conversations, _ in conversations }
        }
        return Publishers.MergeMany(lists)
            .collect()
            .map { lists -> String? in
                lists
                    .flatMap { $0 }
                    .filter { $0.isOnly(with: guardian, for: session) }
                    .max { $0.lastDate < $1.lastDate }?
                    .id.value
            }
            .replaceError(with: nil)
            .timeout(longestSearch, scheduler: DispatchQueue.main)
            .replaceEmpty(with: nil)
            .eraseToAnyPublisher()
    }
}

private extension APIConversation {

    var lastDate: Date { [last_message_at, last_authored_message_at].compactMap { $0 }.max() ?? .distantPast }

    /// Both lists of people must say it, and no word of the server may be missing.
    func isOnly(with guardian: GuardianOfPupil, for session: LoginSession) -> Bool {
        Set((audience ?? []).map(\.value)) == [guardian.id]
            && Set(participants.map(\.id.value)).subtracting([session.userID]) == [guardian.id]
            && context_code == guardian.course.canvasContextID
            && cannot_reply != true
    }
}
