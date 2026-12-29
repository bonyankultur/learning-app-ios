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
/// So there is one stored list, `people`. The line above the field shows it, and `press(_:draftID:)` gives it to the message. Nobody comes into
/// it who is not in the conversation already. It belongs to one page, one person and one conversation.
///
/// The page of a letter asks it too before an answer goes out, see `setReceivers(_:)`. There the person chooses the people.
final class TalkReceivers: ObservableObject {

    struct Person: Equatable, Identifiable {
        let id: String
        let name: String
        let part: FamilyAnswer.Part
        /// A teacher can also be the guardian of a pupil. Such a person always stands there by name.
        let isOnlyTeacher: Bool
        /// False for one of "Everybody in the class" whom the address book does not have. `name` is then the one of the list.
        var isNameKnown = true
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

    /// What the press of the button does.
    enum Press: Equatable {
        /// To exactly these. The list can be another one already, because the next message begins.
        case goesOut(receiverIDs: [String])
        /// The line has only numbers. The page opens the list of all names, and the button there presses once more.
        case readNamesFirst
        /// The line says why.
        case stopped
    }

    // MARK: - Outputs

    @Published private(set) var people: [Person] = []
    @Published private(set) var question: Question = .none
    /// Those who came after the first letter. The line marks them.
    @Published private(set) var newIDs = Set<String>()
    /// The people are not those whom the person expects. The line stands in strong text.
    @Published private(set) var isStrong = false
    /// In a talk about one pupil: those of the family who do not get it. The line says so.
    @Published private(set) var leftOut: [Person] = []
    /// The app finds out if a pupil can read the message.
    @Published private(set) var isAskingForLogins = false
    /// Small children without a login, and nobody at all in the list can read the message. It does not go out.
    @Published private(set) var unreached: [Person] = []
    /// Small children without a login, and only people outside their family can read the message.
    @Published private(set) var withoutLogin: [Person] = []
    /// The one child of `unreached` has a guardian in the class. A new message can go to them.
    @Published private(set) var canWriteToGuardians = false
    /// Nobody knows if these pupils can read the message alone.
    @Published private(set) var maybeUnread: [Person] = []
    /// The line about `withoutLogin` or `maybeUnread` has stopped a press, so it is red now.
    @Published private(set) var hasStoppedForReading = false

    /// Whether the button works. False while something is missing that the person must see or decide first.
    var canSend: Bool {
        !isEnded && !people.isEmpty && lineIDs == ids && question != .asking && question != .failed && !isAskingForLogins && unreached.isEmpty
    }

    /// Canvas has not answered yet, so nobody knows if the message can go out.
    var isAsking: Bool { question == .asking || isAskingForLogins }

    /// The person must read who gets the answer of several families, so each of them needs a name.
    var isNameMissing: Bool { families != .one && people.contains { !$0.isNameKnown } }

    var families: Families { familiesBehind(ids) }
    /// The same for all others in the conversation, for its title.
    var familiesOfConversation: Families { familiesBehind(Set(audience.map(\.id))) }

    /// All others in the conversation, for the full list.
    var everybody: [Person] { audience }

    /// Why this person stays out, if Canvas does not say whose guardian it is.
    func refusalText(of person: Person) -> String? {
        let pupils = audience.filter { $0.part == .pupil }
        guard question == .refused, person.part == .guardian, pupils.count == 1, leftOut.contains(person) else { return nil }
        return String(localized: "It cannot be confirmed that \(person.name) is a guardian of \(pupils[0].name).", bundle: .core)
    }

    enum Answer {
        case reply, replyAll
    }

    /// Which of the two the list is now, also if the person has chosen none. Nil if it is neither, for example the people of a draft.
    ///
    /// A choice alone is not enough: somebody can come into the conversation after it, and does not get the message. Without the mark, the
    /// person sees that a new press is needed to take them in.
    var activeAnswer: Answer? {
        guard !people.isEmpty else { return nil }
        let everybodyIDs = Set(audience.map(\.id))
        let isAll = ids == everybodyIDs
        let isReply = ids == receiverIDs(of: makeChoice(.reply)).intersection(everybodyIDs)
        return switch mode {
        case .reply: isReply ? .reply : nil
        case .all: isAll ? .replyAll : nil
        case .rule: isReply ? .reply : isAll ? .replyAll : nil
        }
    }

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
        var id: String? { message?.id }
    }

    private let myID: String
    private let reader: AppEnvironment.App?
    private let interactor: FamilyInteractor
    private let scheduler: AnySchedulerOf<DispatchQueue>
    private var conversation: Conversation?
    private var conversationID: String?
    private var answers: [AnswerOnItsWay] = []
    private var audience: [Person] = []
    private var reach: AnswerReach?
    private var asking: AnyCancellable?
    private var choice = Choice()

    private enum Mode {
        case rule
        /// "Reply": to the newest message of another person, also after an own message to all.
        case reply
        case all
    }

    /// What the person has chosen for this one message.
    private var mode = Mode.rule
    /// There is a text or a file in the field. Then the list is fixed.
    private var hasContent = false
    /// False until the conversation has its messages. The person can write before that.
    private var hasChoice = false
    /// The people of an opened draft, until it is known who of them is still there.
    private var draftIDs: Set<String>?
    /// The last message of this page, until the conversation has it or it did not go out. It is newer than all that was there at its press, so
    /// the clock of the phone has no say.
    private var lastSent: (receiverIDs: Set<String>, draftID: String?, earlierIDs: Set<String>)?
    /// It can still come back when `lastSent` has gone already.
    private var lastDraftID: String?
    /// Whom the line shows, by name or by number.
    private var lineIDs = Set<String>()
    /// Whose names the open list shows.
    private var openedIDs: Set<String>?
    private var openedListID: String?
    private var ids: Set<String> { Set(people.map(\.id)) }
    /// Whose names the person has read, and then they have pressed the button. The same message needs no second look at them.
    private var readIDs: Set<String>?
    /// Those of the page of a letter.
    private var chosen: [Person] = []
    /// The chosen ones who are not in the conversation. Nobody can say to which family they belong.
    private var guests: [Person] {
        conversation == nil ? [] : chosen.filter { person in !audience.contains { $0.id == person.id } }
    }

    /// By the ID of the pupil. Nil if nobody has answered yet.
    private var logins: [String: Bool]?
    private var askingForLogins: AnyCancellable?
    private var loginWait: AnyCancellable?
    private static let longestLoginWait: DispatchQueue.SchedulerTimeType.Stride = 10
    /// The question has failed. It comes again with the next answer of the server.
    private var isLoginAnswerMissing = false
    private var askingForText: AnyCancellable?
    private var askedChildID: String?

    private enum Warning: Hashable {
        case withoutLogin(String), maybeUnread(String)
    }
    private var warnings: Set<Warning> {
        Set(withoutLogin.map { Warning.withoutLogin($0.id) } + maybeUnread.map { Warning.maybeUnread($0.id) })
    }
    /// Each of them stops one press, and not each message.
    private var heardWarnings = Set<Warning>()
    private let isBusy: () -> Bool
    private var isEnded = false

    /// - parameters:
    ///   - isBusy: Whether the app works for another account in the background. A question would go out as that one then.
    init(
        myID: String,
        reader: AppEnvironment.App?,
        interactor: FamilyInteractor,
        isBusy: @escaping () -> Bool = { AppEnvironment.shared.isBusyForAnotherAccount },
        scheduler: AnySchedulerOf<DispatchQueue> = .main
    ) {
        self.myID = myID
        self.reader = reader
        self.interactor = interactor
        self.isBusy = isBusy
        self.scheduler = scheduler
    }

    // MARK: - Inputs

    /// For each answer of the server, and when an answer of the person comes or goes.
    func update(_ conversation: Conversation, answers: [AnswerOnItsWay] = []) {
        guard !isEnded, conversationID == nil || conversationID == conversation.id else { return }
        conversationID = conversation.id
        self.conversation = conversation
        self.answers = answers
        let course = AnswerReach(of: conversation).course
        audience = conversation.audience.filter { $0.id != myID }.map { Person($0, in: course) }
        if let sent = lastSent, messages.contains(where: { !sent.earlierIDs.contains($0.id ?? "") }) { lastSent = nil }
        askForGuardians(in: conversation)
        if isLoginAnswerMissing { logins = nil }
        if lastDraftID != nil, answers.contains(where: { $0.id == lastDraftID && $0.state == .notSent }) { return didNotGoOut() }
        follow()
    }

    /// The last message did not go out, and there is no draft that says it, for example on a full phone.
    func didNotGoOut() {
        lastSent = nil
        lastDraftID = nil
        follow()
        // The text in the field was perhaps meant as the next one after it.
        if hasContent { isStrong = true }
    }

    /// After the network has come back, or after a new login.
    func askAgain() {
        guard !isEnded, question == .failed, let conversation else { return }
        askForGuardians(in: conversation)
        follow()
    }

    /// - parameters:
    ///   - hasContent: Whether a text or a file is in the field now.
    func didWrite(hasContent: Bool) {
        guard hasContent != self.hasContent else { return }
        self.hasContent = hasContent
        if hasContent {
            // The first letter fixes the list as the line shows it. From here a strong line stays until the send.
            newIDs = []
            isStrong = false
        } else {
            // The next text is another message, so the choice for this one does not count for it.
            mode = .rule
            draftIDs = nil
            follow()
        }
    }

    /// The draft that the field opens with. It keeps its own people, as far as they are still in the conversation.
    func openDraft(receiverIDs: [String]) {
        hasContent = true
        mode = .rule
        choice = Choice(ids: receiverIDs)
        hasChoice = true
        draftIDs = Set(receiverIDs).subtracting([myID])
        people = []
        follow()
    }

    /// For the writer of the newest message of another person, and the family as on the page of today.
    func chooseReply() {
        choose(.reply)
    }

    /// Only those who are there now. Who comes into the conversation later does not get it without a word.
    func chooseReplyAll() {
        choose(.all)
    }

    /// For the page of a letter, where the person chooses who gets the answer.
    /// - parameters:
    ///   - receivers: Also those who are not in the conversation yet, with the part that the address book knows.
    func setReceivers(_ receivers: [Person]) {
        let oldGuestIDs = Set(guests.map(\.id))
        chosen = receivers.reduce(into: []) { people, person in
            if person.id != myID, !people.contains(where: { $0.id == person.id }) { people.append(person) }
        }
        if !Set(guests.map(\.id)).isSubset(of: oldGuestIDs) { forgetLogins() }
        hasContent = true
        mode = .rule
        choice = Choice(ids: chosen.map(\.id))
        hasChoice = true
        draftIDs = nil
        newIDs = []
        isStrong = false
        show()
    }

    /// This line stands on the page now, by name or by number.
    func didShow(_ line: TalkLine) {
        guard line.receiverIDs != lineIDs else { return }
        objectWillChange.send()
        lineIDs = line.receiverIDs
    }

    /// The list of all names is open for the people of this line.
    /// - parameters:
    ///   - listID: An old list can say that it has closed after the next one has opened.
    func didOpenNames(_ line: TalkLine, in listID: String) {
        openedIDs = line.receiverIDs
        openedListID = listID
    }

    func didCloseNames(in listID: String) {
        if listID == openedListID { openedIDs = nil }
    }

    /// The only way to the receivers for the page. After `goesOut` the next message begins, so the list can be another one.
    /// - parameters:
    ///   - line: The one with which the button was drawn, and never a new one: a new one would compare the list with itself.
    ///   - draftID: The draft that says later if the message has gone out.
    func press(_ line: TalkLine, draftID: String?) -> Press {
        let answer = check(line)
        guard case .goesOut = answer else { return answer }
        lastSent = (line.receiverIDs, draftID, Set(messages.compactMap(\.id)))
        lastDraftID = draftID
        hasContent = false
        mode = .rule
        draftIDs = nil
        openedIDs = nil
        readIDs = nil
        hasStoppedForReading = false
        follow()
        return answer
    }

    /// All that can stop an answer. Nothing goes out before this has said `goesOut`, from the talk and from the page of a letter.
    func check(_ line: TalkLine) -> Press {
        let shown = line.receiverIDs
        guard canSend, hasContent, shown == ids, !isNameMissing else { return .stopped }
        // Before the names: the list with them would cover this line.
        if !warnings.isSubset(of: heardWarnings) {
            heardWarnings.formUnion(warnings)
            hasStoppedForReading = true
            return .stopped
        }
        if families != .one, openedIDs != shown, readIDs != shown { return .readNamesFirst }
        if openedIDs == shown { readIDs = shown }
        return .goesOut(receiverIDs: people.map(\.id))
    }

    /// The page has closed, or another person uses the app. Nothing goes out any more, and nobody asks.
    func end() {
        isEnded = true
        asking = nil
        askingForLogins = nil
        loginWait = nil
        askingForText = nil
        people = []
    }

    // MARK: - The rule

    private func choose(_ mode: Mode) {
        self.mode = mode
        choice = makeChoice(mode)
        hasChoice = true
        draftIDs = nil
        newIDs = []
        isStrong = false
        show()
    }

    private func makeChoice(_ mode: Mode) -> Choice {
        switch mode {
        case .rule: choiceOfRule()
        // Without a message of another person, "Reply" goes to the people of the own one, as today.
        case .reply: events.first { $0.authorID != myID }.map(choiceOfReply) ?? choiceOfRule()
        case .all: Choice(ids: audience.map(\.id))
        }
    }

    /// The list follows the messages as long as nothing is written. After that only the people of the old choice can still come or go.
    private func follow() {
        if mode != .all, !hasContent || !hasChoice {
            choice = makeChoice(mode)
            hasChoice = !events.isEmpty
        }
        let oldIDs = ids
        show()
        if hasContent {
            newIDs.formUnion(oldIDs.isEmpty ? [] : ids.subtracting(oldIDs))
            newIDs.formIntersection(ids)
            if !oldIDs.isSubset(of: ids) { isStrong = true }
            if let draftIDs, !audience.isEmpty {
                isStrong = draftIDs != ids
                self.draftIDs = nil
            }
        } else {
            newIDs = []
            isStrong = mode == .rule && events.first.map { $0.authorID == myID && isKnown($0.receiverIDs) && Set($0.receiverIDs) != ids } == true
        }
    }

    /// Puts the choice and the answer of Canvas together. This is the only place that writes the list.
    private func show() {
        guard !isEnded else { return }
        let ids = receiverIDs(of: choice)
        people = (audience + guests).filter { ids.contains($0.id) }
        leftOut = choice.isFamily ? audience.filter { !ids.contains($0.id) && !$0.isOnlyTeacher } : []
        findWhoCanRead()
    }

    private func receiverIDs(of choice: Choice) -> Set<String> {
        let confirmedIDs = choice.guardiansToCheck.filter { id in
            guard case .known(let guardians) = reach?.guardians else { return false }
            return guardians.values.contains { $0.contains(id) }
        }
        return Set(choice.ids + confirmedIDs)
    }

    /// The same when the page opens, when it opens again, and after each message.
    private func choiceOfRule() -> Choice {
        guard let newest = events.first else { return Choice() }
        guard newest.authorID == myID else { return choiceOfReply(to: newest) }
        // An own message to one person or one family: its people stay.
        let reply = events.first { $0.authorID != myID }.map(choiceOfReply)
        if isKnown(newest.receiverIDs), familiesBehind(Set(newest.receiverIDs)) == .one {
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
    private func familiesBehind(_ receiverIDs: Set<String>) -> Families {
        let people = (audience + guests).filter { receiverIDs.contains($0.id) && !$0.isOnlyTeacher }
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
        case .student: return people.allSatisfy { [.guardian, .teacher].contains(part(of: $0)) } ? .one : .notKnown
        case .parent:
            let isOne = people.filter { part(of: $0) == .pupil }.count < 2 && !people.contains { part(of: $0) == .unknown }
            return isOne ? .one : .notKnown
        case .horizon, nil: return .notKnown
        }
    }

    /// The newest one first.
    ///
    /// An answer of an earlier page is there with the clock of the phone. If that one is wrong by minutes, the order can be wrong too. The line
    /// still names those who get the next message.
    private var events: [Event] {
        let onTheirWay = answers.compactMap { answer -> Event? in
            guard answer.state == .waiting || answer.state == .maybeSent, let date = answer.sentAt, answer.id != lastSent?.draftID else { return nil }
            return Event(date: date, authorID: myID, receiverIDs: answer.recipients.flatMap(\.ids), message: nil)
        }
        let sent = lastSent.map { Event(date: .distantFuture, authorID: myID, receiverIDs: Array($0.receiverIDs), message: nil) }
        return [sent].compactMap { $0 } + (messages + onTheirWay).sorted { $0.date > $1.date }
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
        if reach?.isSameQuestion(as: new) != true { forgetLogins() }
        reach = new
        asking = nil
        guard reader == .teacher, case .loading = new.guardians, let course = new.course else { return question = .none }
        guard !isBusy() else { return question = .failed }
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
            // A no can belong to the other account that the app works for in the background.
            question = error.isRefusalOfTheServer && !isBusy() ? .refused : .failed
        }
        follow()
    }

    // MARK: - Who can read it

    /// Only for a teacher. A small child without a login reads a message only with a guardian.
    private func findWhoCanRead() {
        let pupils = reader == .teacher ? people.filter { canBePupil($0) && !canBeReadFor($0) } : []
        let withoutLogin = pupils.filter { logins?[$0.id] == false }
        // Somebody outside the family can read it too, but not for this child.
        let isReadByNobody = !withoutLogin.isEmpty && withoutLogin.count == people.count
        unreached = isReadByNobody ? withoutLogin : []
        self.withoutLogin = isReadByNobody ? [] : withoutLogin
        let unknown = pupils.filter { logins?[$0.id] == nil }
        maybeUnread = logins == nil ? [] : unknown
        if !unknown.isEmpty, logins == nil { askForLogins() }
        findGuardiansForTheText()
    }

    /// Nobody can say whose guardian a guest is. Canvas names only pupils in its answer about the logins.
    private func part(of person: Person) -> FamilyAnswer.Part {
        guard guests.contains(person) else { return person.part }
        return person.part == .pupil || logins?[person.id] != nil ? .pupil : .unknown
    }

    /// A guest whom neither the address book nor Canvas knows can be a child without a login. So the first press stops for them too.
    private func canBePupil(_ person: Person) -> Bool {
        part(of: person) == .pupil || person.part == .unknown && guests.contains(person)
    }

    /// Only the own guardian counts, and a brother or sister with the same guardian. Who has written here can read here too.
    private func canBeReadFor(_ pupil: Person) -> Bool {
        let guardians: [String: Set<String>]? = if case .known(let guardians) = reach?.guardians { guardians } else { nil }
        let ownIDs = guardians?[pupil.id] ?? []
        return people.contains { person in
            switch part(of: person) {
            // Without the answer of Canvas, nobody can say that it is not the own one.
            case .guardian: guardians == nil || ownIDs.contains(person.id)
            case .pupil: (person.id == pupil.id || !ownIDs.isDisjoint(with: guardians?[person.id] ?? [])) && canRead(person)
            case .teacher, .unknown: ownIDs.contains(person.id)
            }
        }
    }

    private func canRead(_ pupil: Person) -> Bool {
        logins?[pupil.id] == true || messages.contains { $0.authorID == pupil.id }
    }

    private func forgetLogins() {
        logins = nil
        askingForLogins = nil
        loginWait = nil
        isAskingForLogins = false
    }

    private func askForLogins() {
        guard askingForLogins == nil else { return }
        // Without a class nobody can say it.
        guard let reach, let course = reach.course else { return didAnswerLogins([:], isMissing: false) }
        guard !isBusy() else { return didAnswerLogins([:], isMissing: true) }
        isAskingForLogins = true
        var hasAnswer = false
        askingForLogins = interactor
            .logins(ofPupils: reach.pupilIDs + guests.map(\.id), in: course)
            .first()
            .map(Optional.some)
            // The message can go out without this answer. The line then says that nobody knows it.
            .replaceError(with: nil)
            .receive(on: scheduler)
            .sink { [weak self] logins in
                hasAnswer = true
                self?.didAnswerLogins(logins ?? [:], isMissing: logins == nil)
            }
        // The answer can come at once, before the line above has stored the question.
        guard !hasAnswer else { return askingForLogins = nil }
        // Nobody waits longer for a question that only adds a word. The question goes on, and a late answer still counts.
        loginWait = Just(())
            .delay(for: Self.longestLoginWait, scheduler: scheduler)
            .sink { [weak self] in
                self?.isAskingForLogins = false
                self?.logins = [:]
                self?.findWhoCanRead()
            }
    }

    private func didAnswerLogins(_ logins: [String: Bool], isMissing: Bool) {
        isLoginAnswerMissing = isMissing
        askingForLogins = nil
        loginWait = nil
        isAskingForLogins = false
        self.logins = logins
        findWhoCanRead()
    }

    /// Nobody comes into the list by this answer. It only decides if the line proposes a new message to the guardians.
    private func findGuardiansForTheText() {
        guard unreached.count == 1, let childID = unreached.first?.id, let course = reach?.course else {
            canWriteToGuardians = false
            askedChildID = nil
            askingForText = nil
            return
        }
        if case .known(let guardians) = reach?.guardians { return canWriteToGuardians = guardians[childID]?.isEmpty == false }
        guard askedChildID != childID, !isBusy() else { return }
        askedChildID = childID
        canWriteToGuardians = false
        askingForText = interactor
            .guardianIDs(ofPupils: [childID], in: course)
            .first()
            .replaceError(with: [:])
            .receive(on: scheduler)
            .sink { [weak self] guardians in self?.canWriteToGuardians = guardians[childID]?.isEmpty == false }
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
