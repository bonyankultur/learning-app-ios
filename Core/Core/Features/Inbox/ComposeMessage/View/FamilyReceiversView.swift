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

/// What the teacher must know about the guardians before the message goes out.
struct FamilyStatusView: View {
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @ObservedObject var model: FamilyReceiversViewModel
    var showUnreached: () -> Void = {}

    var body: some View {
        SwiftUI.Group {
            switch model.state {
            case .notNeeded:
                if model.isOutsideCourse {
                    Text("Guardians do not get messages to a group.", bundle: .core)
                        .foregroundStyle(Color.textDark)
                }
            case .loading:
                Text("Finding the guardians…", bundle: .core)
                    .foregroundStyle(Color.textDark)
            case .failed:
                VStack(alignment: .leading, spacing: 0) {
                    Text("The guardians could not be found. The message waits until they are.", bundle: .core)
                        .foregroundStyle(Color.textDanger)
                    Button {
                        model.retry()
                    } label: {
                        Text("Retry", bundle: .core)
                            .font(.semibold14)
                            .foregroundStyle(Color.accentColor)
                            .frame(minHeight: 44)
                    }
                }
            case .ready:
                VStack(alignment: .leading, spacing: 4) {
                    if let text = model.emptyGroupText {
                        Text(text)
                            .foregroundStyle(Color.textDanger)
                    }
                    if let text = model.unreachableText {
                        if model.hasManyUnreached {
                            Button(action: showUnreached) {
                                Text(text)
                                    .underline()
                                    .foregroundStyle(Color.textDanger)
                                    .frame(minHeight: 44)
                            }
                            .accessibilityHint(Text("Shows who gets the message", bundle: .core))
                        } else {
                            Text(text)
                                .foregroundStyle(Color.textDanger)
                        }
                    }
                    if let text = model.maybeUnreadText {
                        Text(text)
                            .foregroundStyle(Color.textDark)
                    }
                }
            }
        }
        .font(.regular14)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("ComposeMessage.guardians")
    }
}

/// The guardians of one pupil.
struct FamilyNamesView: View {
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @ObservedObject var model: FamilyReceiversViewModel
    let family: PupilFamily

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(family.guardians, id: \.self) { guardian in
                        HStack(spacing: 12) {
                            Avatar(name: guardian.displayName, url: guardian.avatarURL, size: 36, isAccessible: false)
                            Text(guardian.displayName)
                                .font(.regular16)
                                .foregroundStyle(Color.textDarkest)
                            Spacer()
                            if model.removal(of: guardian, in: family) != .notPossible { removeButton(guardian) }
                        }
                    }
                } header: {
                    if !family.guardians.isEmpty {
                        Text("Guardians", bundle: .core)
                            .font(.regular14)
                            .foregroundStyle(Color.textDark)
                            .textCase(nil)
                    }
                } footer: {
                    footer
                }
            }
            .navigationTitle(Text(family.pupil.displayName))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        model.openedFamily = nil
                    } label: {
                        Text("Done", bundle: .core)
                            .font(.regular16)
                            .toolbarItemForegroundStyle(Color.accentColor)
                    }
                }
            }
            .alert(
                Text("Remove the guardian?", bundle: .core),
                isPresented: Binding { model.guardianToConfirm != nil } set: { if !$0 { model.guardianToConfirm = nil } },
                presenting: model.guardianToConfirm
            ) { guardian in
                Button(role: .cancel) {} label: { Text("Keep", bundle: .core) }
                Button(role: .destructive) {
                    model.remove(guardian)
                } label: {
                    Text("Remove Anyway", bundle: .core)
                }
            } message: { _ in
                Text("The student may have no login of their own. Then nobody can read the message.", bundle: .core)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func removeButton(_ guardian: Recipient) -> some View {
        Button {
            model.removeButtonDidTap(guardian)
        } label: {
            Image.xLine
                .foregroundStyle(Color.textDark)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text("Remove \(guardian.displayName)", bundle: .core))
    }

    @ViewBuilder
    private var footer: some View {
        if family.guardians.isEmpty {
            Text("No guardian gets this message.", bundle: .core)
        } else if family.removal == .notPossible {
            Text("The student has no login of their own, so the guardians always get the message.", bundle: .core)
        }
    }
}
