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
import SwiftUI

/// A conversation that does not exist yet. The server hears of it only when the person sends the first message.
final class NewTalkViewModel: ObservableObject {
    let title: String
    let subtitle: String
    let accountText: String?
    let field: TalkFieldViewModel
    var didEnd: (TalkFieldViewModel.NewTalkEnd) -> Void = { _ in }
    var opening: AnyCancellable?

    /// - parameters:
    ///   - draft: What the person has written here before.
    init(talk: GuardianTalk, draft: MessageDraft?, field: TalkFieldViewModel) {
        title = talk.name
        subtitle = GuardianOfPupil.text(ofPupil: talk.guardian.pupilName)
        accountText = talk.accountText
        self.field = field
        field.openNewTalk(
            with: .init(id: talk.guardian.id, name: talk.name, part: .guardian, isOnlyTeacher: false),
            options: ComposeMessageOptions(inNewTalk: talk, draft: draft),
            didEnd: { [weak self] in self?.didEnd($0) }
        )
    }

    deinit {
        field.close()
    }

    /// The text stays as a draft. On a full phone the person decides.
    func goBack(from viewController: WeakViewController) {
        guard let compose = field.compose else { return didEnd(.closed) }
        guard compose.isSending else { return compose.saveDraftButtonDidTap(viewController) }
        // The message goes on without the page, and its row in the list of messages says how far it is.
        guard compose.isSavedAsDraft else { return compose.isShowingSaveErrorAlert = true }
        field.close()
        didEnd(.closed)
    }
}

struct NewTalkView: View {
    @ObservedObject private var model: NewTalkViewModel
    @ObservedObject private var field: TalkFieldViewModel
    @Environment(\.viewController) private var controller

    init(model: NewTalkViewModel) {
        self.model = model
        field = model.field
    }

    var body: some View {
        Color.backgroundLightest
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let compose = field.compose {
                    TalkFieldView(
                        field: field,
                        compose: compose,
                        receivers: field.receivers,
                        canReplyAll: false,
                        showsReceivers: false,
                        accountText: model.accountText
                    )
                }
            }
            .background(Color.backgroundLightest)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    BackToContactsButton { model.goBack(from: controller) }
                }
                ToolbarItem(placement: .principal) {
                    AUI.NavigationBarTitleView(title: model.title, subtitle: model.subtitle)
                }
            }
            .navigationTitle(Text(verbatim: model.title))
            .navigationBarTitleDisplayMode(.inline)
    }
}

extension NewTalkView: KeepsUnsentWorkView {
    var keepsUnsentWork: Bool { field.compose?.isSavedAsDraft != false }

    func willCloseForAnotherUser() {
        field.close()
    }
}

/// The first page over a sheet has no button of the system to go back.
struct BackToContactsButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.backward")
                .foregroundStyle(Color.textDarkest)
        }
        .accessibilityLabel(Text("Back", bundle: .core))
        .accessibilityIdentifier("Talk.back")
    }
}
