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

import Foundation

public struct Recipient: Codable, Equatable, Hashable {

    public let displayName: String
    public let avatarURL: URL?
    public let ids: [String]
    /// Set for a group of a course. `ids` are then the pupils who were in it when the teacher chose it. `FamilyInteractor` asks again who is in it.
    let groupID: String?

    public init(id: String, name: String, avatarURL: URL?) {
        self.ids = [id]
        self.groupID = nil
        self.displayName = name
        self.avatarURL = avatarURL
    }

    public init(ids: [String], name: String, avatarURL: URL?) {
        self.ids = ids
        self.groupID = nil
        self.displayName = name
        self.avatarURL = avatarURL
    }

    init(groupID: String, name: String, pupilIDs: [String]) {
        self.ids = pupilIDs
        self.groupID = groupID
        self.displayName = name
        self.avatarURL = nil
    }

    public init(searchRecipient: SearchRecipient) {
        self.ids = [searchRecipient.id]
        self.groupID = nil
        self.displayName = searchRecipient.displayName ?? searchRecipient.name
        self.avatarURL = searchRecipient.avatarURL
    }

    public init(searchRecipients: [SearchRecipient], displayName: String, avatarURL: URL? = nil) {
        self.ids = searchRecipients.map { $0.id }
        self.groupID = nil
        self.displayName = displayName
        self.avatarURL = avatarURL
    }

    public init(conversationParticipant: ConversationParticipant) {
        self.ids = [conversationParticipant.id]
        self.groupID = nil
        self.displayName = conversationParticipant.displayName
        self.avatarURL = conversationParticipant.avatarURL
    }

    public init(conversationParticipants: [ConversationParticipant], displayName: String, avatarURL: URL? = nil) {
        self.ids = conversationParticipants.map { $0.id }
        self.groupID = nil
        self.displayName = displayName
        self.avatarURL = avatarURL
    }

    /// More than one person, and the name does not say who.
    var isList: Bool { groupID != nil || ids.count > 1 }

    // MARK: - Same receiver

    /// A group stays the same one if a pupil comes or goes. Else a teacher could choose it two times.
    public static func == (lhs: Recipient, rhs: Recipient) -> Bool {
        if lhs.groupID != nil || rhs.groupID != nil { return lhs.groupID == rhs.groupID }
        return lhs.ids == rhs.ids && lhs.displayName == rhs.displayName && lhs.avatarURL == rhs.avatarURL
    }

    public func hash(into hasher: inout Hasher) {
        if let groupID {
            hasher.combine(groupID)
        } else {
            hasher.combine(ids)
            hasher.combine(displayName)
            hasher.combine(avatarURL)
        }
    }
}
