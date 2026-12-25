//
// This file is part of Canvas.
// Copyright (C) 2024-present  Instructure, Inc.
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
@testable import Core
import XCTest

class ComposeMessageOptionsTests: CoreTestCase {
    func testNewMessageOptions() {
        let options: ComposeMessageOptions = .init(fromType: .new)

        let disabledFields = options.disabledFields
        XCTAssertFalse(disabledFields.contextDisabled)
        XCTAssertFalse(disabledFields.subjectDisabled)
        XCTAssertFalse(disabledFields.messageDisabled)
        XCTAssertFalse(disabledFields.recipientsDisabled)

        let fieldContents = options.fieldContents
        XCTAssertEqual(fieldContents.subjectText, "")
        XCTAssertEqual(fieldContents.bodyText, "")
        XCTAssertEqual(fieldContents.selectedRecipients, [])
        XCTAssertNil(fieldContents.selectedContext)

        XCTAssertEqual(options.messageType, .new)

    }

    func testReplyMessageOptions() {
        let conversation: Conversation = .make()
        let message: ConversationMessage = .make()
        let options: ComposeMessageOptions = .init(fromType: .reply(conversation: conversation, message: message))

        let disabledFields = options.disabledFields
        XCTAssertTrue(disabledFields.contextDisabled)
        XCTAssertTrue(disabledFields.subjectDisabled)
        XCTAssertFalse(disabledFields.messageDisabled)
        XCTAssertFalse(disabledFields.recipientsDisabled)

        let fieldContents = options.fieldContents
        XCTAssertEqual(fieldContents.subjectText, conversation.subject)
        XCTAssertEqual(fieldContents.bodyText, "")
        XCTAssertEqual(fieldContents.selectedRecipients.first?.ids.first, message.authorID)
        XCTAssertEqual(fieldContents.selectedContext?.context.canvasContextID, conversation.contextCode)

        XCTAssertEqual(options.messageType, .reply(conversation: conversation, message: message))
    }

    func test_reply_whenTheConversationIsAboutOnePupil_shouldGoToTheWholeFamily() {
        let conversation = Conversation.make(from: .make(
            participants: [
                .make(id: "1", common_courses: ["42": ["StudentEnrollment"]]),
                .make(id: "4", common_courses: ["42": ["ObserverEnrollment"]])
            ],
            audience: ["1", "4"],
            context_code: "course_42",
            messages: [.make(author_id: "1", participating_user_ids: ["1", "4", "7"])]
        ))

        var testee = ComposeMessageOptions(fromType: .reply(conversation: conversation), reader: .teacher)
        XCTAssertEqual(testee.fieldContents.selectedRecipients.flatMap(\.ids), ["1", "4"])

        testee = ComposeMessageOptions(fromType: .reply(conversation: conversation), reader: nil)
        XCTAssertEqual(testee.fieldContents.selectedRecipients.flatMap(\.ids), ["1"])
    }

    func testReplyAllMessageOptions() {
        let conversation: Conversation = .make()
        let message: ConversationMessage = .make()
        let options: ComposeMessageOptions = .init(fromType: .replyAll(conversation: conversation, message: message))

        let disabledFields = options.disabledFields
        XCTAssertTrue(disabledFields.contextDisabled)
        XCTAssertTrue(disabledFields.subjectDisabled)
        XCTAssertFalse(disabledFields.messageDisabled)
        XCTAssertFalse(disabledFields.recipientsDisabled)

        let fieldContents = options.fieldContents
        XCTAssertEqual(fieldContents.subjectText, conversation.subject)
        XCTAssertEqual(fieldContents.bodyText, "")
        XCTAssertEqual(fieldContents.selectedRecipients, conversation.audience.map { Recipient(conversationParticipant: $0) })
        XCTAssertEqual(fieldContents.selectedContext?.context.canvasContextID, conversation.contextCode)

        XCTAssertEqual(options.messageType, .replyAll(conversation: conversation, message: message))
    }

    func testForwardOptions() {
        let conversation: Conversation = .make()
        let message: ConversationMessage = .make()
        let options: ComposeMessageOptions = .init(fromType: .forward(conversation: conversation, message: message))

        let disabledFields = options.disabledFields
        XCTAssertTrue(disabledFields.contextDisabled)
        XCTAssertTrue(disabledFields.subjectDisabled)
        XCTAssertFalse(disabledFields.messageDisabled)
        XCTAssertFalse(disabledFields.recipientsDisabled)

        let fieldContents = options.fieldContents
        XCTAssertEqual(fieldContents.subjectText, "Fw: \(conversation.subject)")
        XCTAssertEqual(fieldContents.bodyText, "")
        XCTAssertEqual(fieldContents.selectedRecipients, [] )
        XCTAssertEqual(fieldContents.selectedContext?.context.canvasContextID, conversation.contextCode)

        XCTAssertEqual(options.messageType, .forward(conversation: conversation, message: message))
    }

    func test_subjectText_whenMessageWasForwardedBefore_shouldStay() {
        for subject in ["VB: some subject", "Fw: some subject", "FWD: some subject"] {
            let conversation = Conversation.make(from: .make(subject: subject))

            let testee = ComposeMessageOptions(fromType: .forward(conversation: conversation, message: nil))

            XCTAssertEqual(testee.fieldContents.subjectText, subject)
        }
    }

    func test_contextDisabled_whenConversationHasNoCourse_shouldBeFalseOnlyForForward() {
        let conversation = Conversation.make(from: .make(context_name: nil, context_code: nil))

        var testee = ComposeMessageOptions(fromType: .forward(conversation: conversation, message: nil))
        XCTAssertEqual(testee.disabledFields.contextDisabled, false)
        XCTAssertNil(testee.fieldContents.selectedContext)

        testee = ComposeMessageOptions(fromType: .reply(conversation: conversation, message: nil))
        XCTAssertEqual(testee.disabledFields.contextDisabled, true)
    }
}
