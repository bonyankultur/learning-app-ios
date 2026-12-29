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
    /// False if the receivers can not change any more.
    var canAdd = true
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
                    if let text = model.grownGroupText {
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
                            .foregroundStyle(model.hasStoppedForUnknown ? Color.textDanger : .textDark)
                    }
                    if let text = model.unknownLoginText {
                        Text(text)
                            .foregroundStyle(model.hasStoppedForUnknown ? Color.textDanger : .textDark)
                        if canAdd { AddGuardiansButton(action: model.addGuardiansOfUnknown) }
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

/// Right below the receivers, where the teacher sees it without opening the name of the pupil.
struct AddGuardiansButton: View {
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Add guardians", bundle: .core)
                .font(.semibold14)
                .foregroundStyle(Color.accentColor)
                .multilineTextAlignment(.leading)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier("ComposeMessage.addGuardians")
    }
}

/// The guardians of one pupil, also those who do not get the message.
struct FamilyNamesView: View {
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @ObservedObject var model: FamilyReceiversViewModel
    let family: PupilFamily

    var body: some View {
        NavigationStack {
            List {
                if family.guardians.isEmpty, family.hasLogin != false {
                    Text("Only the student gets this message.", bundle: .core)
                        .font(.regular16)
                        .foregroundStyle(Color.textDarkest)
                        .listRowBackground(Color.backgroundGroupedCell)
                        .accessibilityIdentifier("FamilyNames.onlyPupil")
                }
                Section {
                    ForEach(guardians, id: \.self) { guardian in
                        HStack(spacing: 12) {
                            Avatar(name: guardian.displayName, url: guardian.avatarURL, size: 36, isAccessible: false)
                            Text(guardian.displayName)
                                .font(.regular16)
                                .foregroundStyle(Color.textDarkest)
                            Spacer()
                            if model.canChange(guardian, of: family) {
                                if family.guardians.contains(guardian) { removeButton(guardian) } else { addButton(guardian) }
                            }
                        }
                    }
                    .listRowBackground(Color.backgroundGroupedCell)
                } header: {
                    if !guardians.isEmpty {
                        Text("Guardians", bundle: .core)
                            .font(.regular14)
                            .foregroundStyle(Color.textDark)
                            .textCase(nil)
                    }
                } footer: {
                    footer
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.backgroundGrouped)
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
        }
        .presentationDetents([.medium, .large])
        // At half height iOS lets the page shine through, and then the names are hard to read.
        .presentationBackground(Color.backgroundGrouped)
    }

    private var guardians: [Recipient] { model.guardians(of: family) }

    private func addButton(_ guardian: Recipient) -> some View {
        Button {
            model.add(guardian)
        } label: {
            Text("Add", bundle: .core)
                .font(.regular16)
                // A sheet does not get the accent colour of the page.
                .foregroundStyle(Color(Brand.shared.linkColor))
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text("Add \(guardian.displayName)", bundle: .core))
    }

    private func removeButton(_ guardian: Recipient) -> some View {
        Button {
            model.remove(guardian)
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
        if family.hasLogin == false, family.guardians.isEmpty {
            Text("No guardian gets this message.", bundle: .core)
        } else if family.hasLogin == false {
            Text("The student has no login of their own, so the guardians always get the message.", bundle: .core)
        }
    }
}
