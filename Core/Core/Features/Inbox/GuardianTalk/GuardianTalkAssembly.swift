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

import UIKit

/// The way from the contacts of a pupil to a conversation with one of the guardians.
public enum GuardianTalkAssembly {

    /// Over all that is on the screen, also over a sheet. The page has a button to go back.
    /// - returns: Nil if there is nothing to show it on.
    public static func show(_ talk: GuardianTalk, env: AppEnvironment) -> UIViewController? {
        guard let top = env.window?.rootViewController?.topMostViewController() else { return nil }
        let page = makePage(talk, env: env)
        env.router.show(
            page,
            from: top,
            options: .modal(.fullScreen, isDismissable: false, embedInNav: true, addDoneButton: false, animated: true)
        )
        return page
    }

    static func makePage(_ talk: GuardianTalk, env: AppEnvironment, store: MessageDraftStore = MessageDraftStore()) -> UIViewController {
        let session = env.sessionOfNewPage
        let draft = session.flatMap { store.firstMessage(to: talk.guardian, of: $0) }
        let isPerhapsSent = draft.map { [.waiting, .maybeSent].contains($0.state) } ?? false
        // The conversation shows if the message is there. Files cannot move into its field, so a draft with files opens as it is.
        if let id = talk.conversationID, isPerhapsSent || draft?.attachments.isEmpty != false {
            var earlierText: TalkFieldViewModel.EarlierText?
            if let draft, let session, !isPerhapsSent {
                earlierText = .init(text: draft.content.text) { store.remove(draft.id, of: session) }
            }
            return makeTalk(id, of: talk, earlierText: earlierText, env: env)
        }
        if let draft, isPerhapsSent {
            // It is perhaps there. An empty field would invite the teacher to write it a second time, and this page says what is known.
            return ComposeMessageAssembly.makeComposeMessageViewController(options: ComposeMessageOptions(draft: draft), env: env)
        }

        let receivers = TalkReceivers(myID: env.currentSession?.userID ?? "", reader: env.app, interactor: FamilyInteractorLive(env: env))
        let model = NewTalkViewModel(
            talk: talk,
            draft: draft,
            field: TalkFieldViewModel(
                receivers: receivers,
                lastDraft: { _ in nil },
                makeCompose: { ComposeMessageAssembly.makeViewModel(options: $0, draftStore: store, env: env) },
                didSend: {}
            )
        )
        let page = CoreHostingController(NewTalkView(model: model), env: env)
        page.startWithoutRoomForKeyboard()
        // The teacher has come to write.
        model.opening = page.didAppearPublisher
            .first()
            .sink { [weak page] in _ = page?.view.findAllSubviews(ofType: UITextView.self).first?.becomeFirstResponder() }
        model.didEnd = { [weak page] in
            if let page { newTalk(talk, on: page, didEnd: $0, env: env) }
        }
        return page
    }

    private static func newTalk(_ talk: GuardianTalk, on page: UIViewController, didEnd end: TalkFieldViewModel.NewTalkEnd, env: AppEnvironment) {
        if case .sent(let id?) = end, let navigation = page.navigationController {
            var talk = talk
            talk.hasWritten = true
            return navigation.setViewControllers([makeTalk(id, of: talk, env: env)], animated: false)
        }
        let below = page.presentingViewController
        env.router.dismiss(page) {
            if case .sent = end { below?.snackBarOnScreen().showSent(FamilySender.textOfSuccess([], conversationCount: 1), leftOutCount: 0) }
        }
    }

    private static func makeTalk(
        _ id: String,
        of talk: GuardianTalk,
        earlierText: TalkFieldViewModel.EarlierText? = nil,
        env: AppEnvironment
    ) -> UIViewController {
        MessageDetailsAssembly.makeViewController(conversationID: id, allowArchive: true, openedFrom: talk, earlierText: earlierText, env: env)
    }
}
