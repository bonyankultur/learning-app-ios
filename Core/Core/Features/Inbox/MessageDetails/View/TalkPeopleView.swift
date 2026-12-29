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

import SwiftUI

/// Everybody in the conversation with their role: first those who get the message, then those who do not.
struct TalkPeopleView: View {
    @ObservedObject var field: TalkFieldViewModel
    @ObservedObject var receivers: TalkReceivers
    let purpose: TalkFieldViewModel.OpenedNames
    let canReplyAll: Bool
    let send: (TalkLine) -> Void

    /// It also draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var listID = UUID.string

    var body: some View {
        // The names below and the button belong to the same line.
        let line = TalkLine(of: receivers)
        let others = receivers.everybody.filter { !line.receiverIDs.contains($0.id) }
        NavigationStack {
            List {
                section(receivers.people, title: Text("Gets the message", bundle: .core), isIncluded: true)
                section(others, title: Text("Does not get the message", bundle: .core), isIncluded: false)
                if purpose == .toRead, receivers.everybody.count > 1 { choice }
            }
            .scrollContentBackground(.hidden)
            .background(Color.backgroundGrouped)
            .safeAreaInset(edge: .bottom) {
                if purpose == .toSend { sendButton(line) }
            }
            .navigationTitle(Text("Recipients", bundle: .core))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        field.openedNames = nil
                    } label: {
                        (purpose == .toSend ? Text("Cancel", bundle: .core) : Text("Done", bundle: .core))
                            .font(.regular16)
                            .toolbarItemForegroundStyle(Color.accentColor)
                    }
                    .accessibilityIdentifier("TalkPeople.close")
                }
            }
        }
        // At half height the last name would lie behind the button, or "Reply All" below the edge.
        .presentationDetents(needsFullHeight(others: others.count) ? [.large] : [.medium, .large])
        // At half height iOS lets the page shine through, and then the names are hard to read.
        .presentationBackground(Color.backgroundGrouped)
        .onChange(of: line, initial: true) { _, line in
            receivers.didShow(line)
            receivers.didOpenNames(line, in: listID)
        }
        .onDisappear { receivers.didCloseNames(in: listID) }
    }

    private func needsFullHeight(others: Int) -> Bool {
        dynamicTypeSize.isAccessibilitySize || field.needsFullHeight(receivers: receivers.people.count, others: others)
    }

    @ViewBuilder
    private func section(_ people: [TalkReceivers.Person], title: Text, isIncluded: Bool) -> some View {
        if !people.isEmpty {
            Section {
                ForEach(people) { person in
                    HStack(spacing: 12) {
                        // A very large text needs the width: without it the word for the role breaks in the middle.
                        if !dynamicTypeSize.isAccessibilitySize {
                            Avatar(name: person.name, url: nil, size: 36, isAccessible: false)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(person.name)
                                .font(.regular16)
                                .foregroundStyle(Color.textDarkest)
                            if let role = person.roleText {
                                Text(role)
                                    .font(.regular14)
                                    .foregroundStyle(Color.textDark)
                            }
                            if !isIncluded, let text = receivers.refusalText(of: person) {
                                Text(text)
                                    .font(.regular14)
                                    .foregroundStyle(Color.textDark)
                            }
                        }
                        .multilineTextAlignment(.leading)
                    }
                    .accessibilityElement(children: .combine)
                }
                .listRowBackground(Color.backgroundGroupedCell)
            } header: {
                title
                    .font(.regular14)
                    .foregroundStyle(Color.textDark)
                    .textCase(nil)
            }
        }
    }

    private var choice: some View {
        Section {
            choiceButton(Text("Reply", bundle: .core), isActive: receivers.activeAnswer == .reply, action: receivers.chooseReply)
                .accessibilityIdentifier("TalkPeople.reply")
            if canReplyAll {
                choiceButton(Text("Reply All", bundle: .core), isActive: receivers.activeAnswer == .replyAll, action: receivers.chooseReplyAll)
                    .accessibilityIdentifier("TalkPeople.replyAll")
            }
        }
        .listRowBackground(Color.backgroundGroupedCell)
    }

    private func choiceButton(_ title: Text, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            field.openedNames = nil
        } label: {
            HStack {
                title
                    .font(.regular16)
                Spacer()
                if isActive {
                    Image(systemName: "checkmark")
                        .font(.semibold16)
                        .accessibilityHidden(true)
                }
            }
            // A sheet does not get the accent colour of the page.
            .foregroundStyle(Color(Brand.shared.linkColor))
        }
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private func sendButton(_ line: TalkLine) -> some View {
        Button {
            send(line)
        } label: {
            Text("Send", bundle: .core)
                .font(.semibold16)
                .foregroundStyle(Color(Brand.shared.buttonPrimaryText))
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(Brand.shared.buttonPrimaryBackground))
                )
        }
        .buttonStyle(.plain)
        .disabled(!receivers.canSend)
        .opacity(receivers.canSend ? 1 : 0.4)
        .padding(16)
        .background(Color.backgroundLightest)
        .accessibilityIdentifier("TalkPeople.send")
    }
}
