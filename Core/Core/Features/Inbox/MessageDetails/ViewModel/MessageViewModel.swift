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

import SwiftUI

public class MessageViewModel: Identifiable {

    public let id: String
    public let body: String
    public let author: String
    public let date: String
    public let avatarName: String
    public let avatarURL: URL?
    public let attachments: [File]
    public let mediaComment: MediaComment?
    public let showAttachments: Bool
    public let conversationMessage: ConversationMessage?
    /// The messages of another conversation that this one forwards, the oldest first.
    let forwarded: [MessageViewModel]
    /// Set for an answer that did not go out. It stands in place of the date.
    var failedState: InboxMessageListItemViewModel.DraftState?

    private let router: Router
    public var controller: WeakViewController?

    public init(
        id: String,
        body: String,
        author: String,
        date: String,
        avatarName: String,
        avatarURL: URL? = nil
    ) {
        self.id = id
        self.body = body
        self.author = author
        self.date = date
        self.avatarName = avatarName

        self.avatarURL = avatarURL
        self.attachments = []
        self.mediaComment = nil
        self.showAttachments = false
        self.conversationMessage = nil
        self.forwarded = []

        self.router = AppEnvironment.shared.router
    }

    public convenience init(item: ConversationMessage, myID: String, userMap: [String: ConversationParticipant], router: Router) {
        let from = userMap[ item.authorID ]?.displayName ?? ""
        let to = item.localizedAudience(myID: myID, userMap: userMap)
        self.init(item: item, author: from + " " + to, userMap: userMap, router: router)
    }

    /// A message inside another one. Its receivers are not in this conversation, so it names only its author.
    convenience init(forwarded item: ConversationMessage, userMap: [String: ConversationParticipant], router: Router) {
        self.init(item: item, author: userMap[item.authorID]?.displayName ?? "", userMap: userMap, router: router)
    }

    private init(item: ConversationMessage, author: String, userMap: [String: ConversationParticipant], router: Router) {
        self.id = item.id
        self.body = item.body
        self.router = router
        self.author = author

        self.date = item.createdAt?.relativeDateTimeString ?? ""
        self.avatarURL = userMap[ item.authorID ]?.avatarURL
        self.avatarName = userMap[ item.authorID ]?.name ?? ""

        self.attachments = item.attachments
        self.mediaComment = item.mediaComment
        self.showAttachments = !attachments.isEmpty || mediaComment != nil

        self.conversationMessage = item
        self.forwarded = item.forwarded
            .sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
            .map { MessageViewModel(forwarded: $0, userMap: userMap, router: router) }
    }

    public func handleURL(_ url: URL) -> OpenURLAction.Result {
        if let top = controller {
            router.route(to: url, from: top, options: .modal(isDismissable: true, embedInNav: true, addDoneButton: true))
        }
        return .handled
    }

    public func handleFileNavigation(url: URL?, controller: WeakViewController) {
        guard let url else { return }
        router.route(
            to: url.appendingQueryItems(
                .init(name: "canEdit", value: "false")
            ),
            from: controller,
            options: .modal(embedInNav: true, addDoneButton: true)
        )
    }
}

extension String {
    public func toAttributedStringWithLinks(type: NSTextCheckingResult.CheckingType = .allTypes) -> AttributedString {

        var attributedString = AttributedString(self)

        guard let detector = try? NSDataDetector(types: type.rawValue) else {
            return attributedString
        }

        // The detector counts an emoji as two or more. With a count of the letters, the link would stand on the wrong ones after it.
        let matches = detector.matches(in: self, options: [], range: NSRange(startIndex..., in: self))

        for match in matches {
            guard match.resultType == .link, let url = match.url, let range = Range(match.range, in: self),
                  let start = AttributedString.Index(range.lowerBound, within: attributedString),
                  let end = AttributedString.Index(range.upperBound, within: attributedString)
            else { continue }
            attributedString[start..<end].link = url
        }
        return attributedString
    }
}
