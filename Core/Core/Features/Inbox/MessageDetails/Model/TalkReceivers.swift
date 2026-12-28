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

/// Who gets the next answer in a conversation. The worst fault here is a message that reaches a person whom the writer does not see.
///
/// So there is one stored list, `people`. The line above the field shows it, and the message goes to it. Nobody counts it again at the press of
/// the button. Nobody comes into it who is not in the conversation already.
final class TalkReceivers: ObservableObject {

    struct Person: Equatable, Identifiable {
        let id: String
        let name: String
        let part: FamilyAnswer.Part
        /// A teacher can also be the guardian of a pupil. Such a person always stands there by name.
        let isOnlyTeacher: Bool
    }

    /// Canvas tells a teacher whose guardian somebody is. Without its answer, a guardian of another family could get the message.
    enum Question: Equatable {
        /// There is nothing to ask.
        case none
        case asking
        /// Nobody knows, for example without a network. The person can ask again.
        case failed
        /// Canvas does not want to say it. Who is not confirmed stays out.
        case refused
        case answered
    }

    enum Families: Equatable {
        case one
        /// The line has the numbers in place of the names, and the names come before the message goes out.
        case several(Int)
        /// More than one, or the role of somebody is not known. There is no number of families then.
        case notKnown
    }

    // MARK: - Outputs

    @Published private(set) var people: [Person] = []
    @Published private(set) var question: Question = .none
    /// Those who came after the first letter. The line marks them, and the message waits until the line stands there.
    @Published private(set) var newIDs = Set<String>()
    /// The people are not those whom the person expects. The line stands in strong text until they write.
    @Published private(set) var isStrong = false
    /// In a talk about one pupil: those of the family who do not get it. The line says so.
    @Published private(set) var leftOut: [Person] = []

    var receiverIDs: [String] { people.map(\.id) }

    /// False while something is missing that the person must see or decide first.
    var canSend: Bool {
        !people.isEmpty && newIDs.isSubset(of: shownIDs) && question != .asking && question != .failed
    }

    var families: Families { families(of: receiverIDs) }

    /// All others in the conversation, for the full list.
    var everybody: [Person] { audience }

    // MARK: - Private

    /// What decides the list, without the answer of Canvas about the guardians.
    private struct Choice: Equatable {
        var ids: [String] = []
        /// They get it only if Canvas names them for this pupil, see `FamilyAnswer`.
        var guardiansToCheck: [String] = []
        /// A talk about one pupil.
        var isFamily = false
    }

    private struct Event {
        let date: Date
        let authorID: String
        let receiverIDs: [String]
        /// Nil for an answer that the server does not have yet.
        let message: ConversationMessage?
    }

    private let myID: String
    private let reader: AppEnvironment.App?
    private let interactor: FamilyInteractor
    private let scheduler: AnySchedulerOf<DispatchQueue>
    private var conversation: Conversation?
    private var answers: [AnswerOnItsWay] = []
    private var audience: [Person] = []
    private var reach: AnswerReach?
    private var asking: AnyCancellable?
    private var choice = Choice()
    /// The person has chosen "Reply All".
    private var isToAll = false
    /// There is a text or a file in the field. Then the list is fixed.
    private var hasContent = false
    /// False until the conversation has its messages. The person can write before that.
    private var hasChoice = false
    /// The people of an opened draft, until it is known who of them is still there.
    private var draftIDs: Set<String>?
    /// The last message of this page, until the conversation has it.
    private var lastSent: Event?
    /// Those of `newIDs` whom the line shows.
    private var shownIDs = Set<String>()

    init(
        myID: String,
        reader: AppEnvironment.App?,
        interactor: FamilyInteractor,
        scheduler: AnySchedulerOf<DispatchQueue> = .main
    ) {
        self.myID = myID
        self.reader = reader
        self.interactor = interactor
        self.scheduler = scheduler
    }

    // MARK: - Inputs

    /// For each answer of the server, and when an answer of the person comes or goes.
    func update(_ conversation: Conversation, answers: [AnswerOnItsWay] = []) {
        self.conversation = conversation
        self.answers = answers
        let course = AnswerReach(of: conversation).course
        audience = conversation.audience.filter { $0.id != myID }.map { Person($0, in: course) }
        // The clock of the phone can be some seconds before the one of the server.
        if let sent = lastSent, messages.contains(where: { $0.date > sent.date.addingTimeInterval($0.authorID == myID ? -60 : 0) }) { lastSent = nil }
        askForGuardians(in: conversation)
        follow()
    }

    /// After the network has come back, or after a new login.
    func askAgain() {
        guard question == .failed, let conversation else { return }
        reach = nil
        askForGuardians(in: conversation)
        follow()
    }

    /// - parameters:
    ///   - hasContent: Whether a text or a file is in the field now.
    func didWrite(hasContent: Bool) {
        let wasEmpty = !self.hasContent
        self.hasContent = hasContent
        isStrong = false
        if hasContent {
            // The first letter fixes the list as the line shows it.
            if wasEmpty { newIDs = [] }
        } else if !wasEmpty {
            follow()
        }
    }

    /// The draft that the field opens with. It keeps its own people, as far as they are still in the conversation.
    func openDraft(receiverIDs: [String]) {
        hasContent = true
        isToAll = false
        choice = Choice(ids: receiverIDs)
        hasChoice = true
        draftIDs = Set(receiverIDs).subtracting([myID])
        people = []
        follow()
    }

    func chooseReply() {
        isToAll = false
        choice = choiceOfRule()
        newIDs = []
        show()
    }

    /// Only those who are there now. Who comes into the conversation later does not get it without a word.
    func chooseReplyAll() {
        isToAll = true
        choice = Choice(ids: audience.map(\.id))
        newIDs = []
        show()
    }

    /// The line has drawn these people.
    func didShow(_ ids: Set<String>) {
        guard ids != shownIDs else { return }
        objectWillChange.send()
        shownIDs = ids
    }

    /// The message has left the field with `receiverIDs`. The next one starts with the rule again.
    func didSend() {
        lastSent = Event(date: Clock.now, authorID: myID, receiverIDs: receiverIDs, message: nil)
        hasContent = false
        isToAll = false
        draftIDs = nil
        follow()
    }

    // MARK: - The rule

    /// The list follows the rule as long as nothing is written. After that only the people of the old choice can still come or go.
    private func follow() {
        if !isToAll, !hasContent || !hasChoice {
            choice = choiceOfRule()
            hasChoice = !events.isEmpty
        }
        let oldIDs = Set(receiverIDs)
        let hadPeople = !people.isEmpty
        show()
        let ids = Set(receiverIDs)
        if hasContent {
            newIDs.formUnion(hadPeople ? ids.subtracting(oldIDs) : [])
            newIDs.formIntersection(ids)
            if !oldIDs.isSubset(of: ids) { isStrong = true }
            if let draftIDs, !audience.isEmpty {
                isStrong = draftIDs != ids
                self.draftIDs = nil
            }
        } else {
            newIDs = []
            isStrong = events.first.map { $0.authorID == myID && isKnown($0.receiverIDs) && Set($0.receiverIDs) != ids } ?? false
        }
    }

    /// Puts the choice and the answer of Canvas together. This is the only place that writes the list.
    private func show() {
        let confirmedIDs = choice.guardiansToCheck.filter { id in
            guard case .known(let guardians) = reach?.guardians else { return false }
            return guardians.values.contains { $0.contains(id) }
        }
        let ids = Set(choice.ids + confirmedIDs)
        people = audience.filter { ids.contains($0.id) }
        leftOut = choice.isFamily ? audience.filter { !ids.contains($0.id) && !$0.isOnlyTeacher } : []
    }

    /// The same when the page opens, when it opens again, and after each message.
    private func choiceOfRule() -> Choice {
        guard let newest = events.first else { return Choice() }
        guard newest.authorID == myID else { return choiceOfReply(to: newest) }
        // An own message to one person or one family: its people stay.
        let reply = events.first { $0.authorID != myID }.map(choiceOfReply)
        if isKnown(newest.receiverIDs), families(of: newest.receiverIDs) == .one {
            let isFamily = reply.map { $0.isFamily && Set($0.ids).isSubset(of: newest.receiverIDs) } ?? false
            return Choice(ids: newest.receiverIDs, isFamily: isFamily)
        }
        // One to several families counts once, and then the last word of somebody else decides.
        return reply ?? Choice(ids: newest.receiverIDs)
    }

    /// The same people as "Reply" on the page of today. Only a writer who has left is another case: that page takes all others then.
    private func choiceOfReply(to event: Event) -> Choice {
        guard let conversation, let message = event.message, audience.contains(where: { $0.id == event.authorID }) else { return Choice() }
        let options = ComposeMessageOptions(fromType: .reply(conversation: conversation, message: message), reader: reader)
        return Choice(
            ids: options.fieldContents.selectedRecipients.flatMap(\.ids).filter { $0 != myID },
            guardiansToCheck: options.familyAnswer?.guardiansToCheck.map(\.id) ?? [],
            isFamily: options.familyAnswer != nil
        )
    }

    /// The server can leave out who got a message.
    private func isKnown(_ receiverIDs: [String]) -> Bool { !receiverIDs.isEmpty }

    /// The teachers belong to each family.
    private func families(of receiverIDs: [String]) -> Families {
        let people = audience.filter { receiverIDs.contains($0.id) && !$0.isOnlyTeacher }
        guard people.count > 1 else { return .one }
        switch reader {
        // Two pupils can be brother and sister. Before Canvas has said it, they are two families, and the message waits for the answer.
        case .teacher:
            return switch reach?.count(ofReceivers: Set(people.map(\.id))) {
            case .oneFamily: .one
            case .families(let count): .several(count)
            case .notKnown, nil: .notKnown
            }
        // Canvas does not tell them who belongs together. Somebody without a role can be of any family.
        case .student: return people.allSatisfy { $0.part == .guardian || $0.part == .teacher } ? .one : .notKnown
        case .parent:
            let isOne = people.filter { $0.part == .pupil }.count < 2 && !people.contains { $0.part == .unknown }
            return isOne ? .one : .notKnown
        case .horizon, nil: return .notKnown
        }
    }

    /// The newest one first.
    private var events: [Event] {
        let onTheirWay = answers.compactMap { answer -> Event? in
            guard answer.state == .waiting || answer.state == .maybeSent, let date = answer.sentAt else { return nil }
            return Event(date: date, authorID: myID, receiverIDs: answer.recipients.flatMap(\.ids), message: nil)
        }
        return (messages + onTheirWay + [lastSent].compactMap { $0 }).sorted { $0.date > $1.date }
    }

    /// Without the notes that Canvas writes by itself.
    private var messages: [Event] {
        (conversation?.messages ?? [])
            .filter { !$0.generated }
            .map { message in
                Event(
                    date: message.createdAt ?? .distantPast,
                    authorID: message.authorID,
                    receiverIDs: message.participantIDs.filter { !$0.isEmpty && $0 != myID },
                    message: message
                )
            }
            .sorted { $0.date > $1.date }
    }

    // MARK: - Guardians

    private func askForGuardians(in conversation: Conversation) {
        let new = AnswerReach(of: conversation)
        // The same people need no second question after each message. If the last one failed, the server answers again now.
        if let reach, question != .failed, reach.isSameQuestion(as: new) { return }
        reach = new
        asking = nil
        guard reader == .teacher, case .loading = new.guardians, let course = new.course else { return question = .none }
        question = .asking
        asking = interactor
            .guardianIDs(ofPupils: new.pupilIDs, in: course)
            .first()
            .map { Result<[String: Set<String>], Error>.success($0) }
            .catch { Just(.failure($0)) }
            .receive(on: scheduler)
            .sink { [weak self] result in self?.didAnswer(result) }
    }

    private func didAnswer(_ result: Result<[String: Set<String>], Error>) {
        switch result {
        case .success(let guardians):
            reach?.guardians = .known(guardians)
            question = .answered
        case .failure(let error):
            reach?.guardians = .notKnown
            question = error.isRefusalOfTheServer ? .refused : .failed
        }
        follow()
    }
}

private extension TalkReceivers.Person {

    init(_ person: ConversationParticipant, in course: Context?) {
        let roles = Set(person.commonCourses.filter { course == nil || $0.courseID == course?.id }.map(\.role))
        let teachers = Set([Role.teacher, .ta, .designer].map(\.rawValue))
        self.init(
            id: person.id,
            name: person.displayName,
            part: FamilyAnswer.Part(person, in: course),
            isOnlyTeacher: !roles.isEmpty && roles.isSubset(of: teachers)
        )
    }
}

private extension Error {

    /// An answer has come, and it says no or has no list. After the end of a login, or without an answer, a new try can help.
    var isRefusalOfTheServer: Bool {
        let error = self as NSError
        if error.isNoAnswer || error.hasServerFailed || error.domain == NSURLErrorDomain || isUnauthorized || isRefreshTokenInvalid { return false }
        return !(error.domain == NSError.Constants.domain && error.code == HttpError.tooManyRequests)
    }
}
