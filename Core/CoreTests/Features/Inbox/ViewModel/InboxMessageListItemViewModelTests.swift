//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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

@testable import Core
import XCTest

class InboxMessageListItemViewModelTests: CoreTestCase {

    func testA11yLabel() {
        let entity: InboxMessageListItem = databaseClient.insert()
        entity.title = "new assignment"
        entity.message = "check your todo list"
        entity.participantName = "math teacher"
        entity.dateRaw = Date.distantPast
        entity.isStarred = true
        entity.stateRaw = ConversationWorkflowState.unread.rawValue
        entity.hasAttachment = true

        let testee = InboxMessageListItemViewModel(message: entity)
        XCTAssertEqual(testee.a11yLabel, """
        new assignment,\
        check your todo list,\
        math teacher,\
        \(entity.date),\
        Starred,\
        Unread,\
        Attachments available
        """)
    }

    // MARK: - Draft

    func test_draft_shouldSayItsStateReceiversAndText() {
        let date = Date.make(year: 2025, month: 9, day: 15)
        var draft = MessageDraft.make(session: currentSession, changedAt: date)
        draft.content.text = "some text"
        draft.content.subject = "some subject"
        draft.content.recipients = [
            Recipient(id: "1", name: "name 1", avatarURL: nil),
            Recipient(id: "2", name: "name 2", avatarURL: nil)
        ]

        // WHEN the person has never sent it
        var testee = InboxMessageListItemViewModel(draft: draft)
        // THEN
        XCTAssertEqual(testee.draftState, .draft)
        XCTAssertEqual(testee.participantName, "name 1, name 2")
        XCTAssertEqual(testee.avatar, .group)
        XCTAssertEqual(testee.a11yLabel, "Draft, name 1, name 2, some subject, some text, \(date.relativeDateOnlyString)")

        // WHEN it did not go out
        draft.isSendFailed = true
        testee = InboxMessageListItemViewModel(draft: draft)
        // THEN
        XCTAssertEqual(testee.draftState, .notSent)
        XCTAssertEqual(testee.draftState?.title, "Not Sent")

        // WHEN it can still arrive
        draft.sentContent = draft.content
        draft.lastSentAt = Clock.now
        draft.attempts = [SendAttempt(
            parameters: .init(subject: "some subject", body: "some text", recipientIDs: ["1", "2"], bulkMessage: false),
            isAnswer: false,
            startedAt: Clock.now
        )]
        testee = InboxMessageListItemViewModel(draft: draft)
        // THEN
        XCTAssertEqual(testee.draftState, .waiting)
        XCTAssertEqual(testee.draftState?.title, "Waiting for an answer")
    }

    func test_draft_toManyFamilies_shouldSayHowFarItIs() {
        var draft = MessageDraft.make(session: currentSession)
        draft.isSendFailed = true
        var deliveries = ["1", "2", "3"].map { MessageDelivery(target: .init(name: "name \($0)", receiverIDs: [$0], isFamily: true)) }
        deliveries[0].startSend(.init(subject: "", body: "some text", recipientIDs: ["1"], bulkMessage: false))
        deliveries[0].didArrive()
        draft.deliveries = deliveries

        // WHEN the app sends it now
        var testee = InboxMessageListItemViewModel(draft: draft, isSending: true)
        // THEN
        XCTAssertEqual(testee.draftState?.title, "Sending 2 of 3")

        // WHEN it does not, for example after the app was killed
        testee = InboxMessageListItemViewModel(draft: draft)
        // THEN
        XCTAssertEqual(testee.draftState?.title, "Sent to 1 of 3")
    }

    func test_draft_whenItHasOnlyAText_shouldSayWhatIsMissing() {
        let testee = InboxMessageListItemViewModel(draft: .make(session: currentSession))

        XCTAssertEqual(testee.participantName, "No recipients")
        XCTAssertEqual(testee.title, "[No Subject]")
    }
}
