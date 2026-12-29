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

/// Who gets the message, and first who does not. Only for reading.
struct ReceiverListView: View {
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @ObservedObject var model: ComposeMessageViewModel
    let opened: ComposeMessageViewModel.OpenedList

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle(Text(opened.title))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            model.openedList = nil
                        } label: {
                            Text("Done", bundle: .core)
                                .font(.regular16)
                                .toolbarItemForegroundStyle(Color.accentColor)
                        }
                        .accessibilityIdentifier("ReceiverList.done")
                    }
                }
        }
        .presentationDetents([.medium, .large])
        // At half height iOS lets the page shine through, and then the names are hard to read.
        .presentationBackground(Color.backgroundGrouped)
    }

    @ViewBuilder
    private var content: some View {
        if !model.hasFixedReceivers, model.families.isReading {
            ProgressView()
                .progressViewStyle(.indeterminateCircle())
                .accessibilityLabel(Text("Finding the guardians…", bundle: .core))
        } else if !model.hasFixedReceivers, model.families.state == .failed {
            FamilyStatusView(model: model.families)
                .padding(16)
        } else if let list = model.list(of: opened.recipient) {
            people(list)
        }
    }

    private func people(_ list: ReceiverList) -> some View {
        List {
            if !list.unreached.isEmpty {
                Section {
                    ForEach(list.unreached) { person in
                        row(person.name, detail: String(localized: "There is no guardian.", bundle: .core), detailColor: .textDanger)
                    }
                } header: {
                    header(Text("Does not get the message", bundle: .core))
                }
            }
            section(list.pupils + list.others, title: Text("Gets the message", bundle: .core))
            section(list.teachers, title: Text("Teachers", bundle: .core))
            section(list.otherGuardians, title: Text("Guardians", bundle: .core))
            if list.isEmpty {
                Text("There are no students in the group right now.", bundle: .core)
                    .font(.regular16)
                    .foregroundStyle(Color.textDark)
            }
        }
    }

    @ViewBuilder
    private func section(_ people: [ReceiverList.Person], title: Text) -> some View {
        if !people.isEmpty {
            Section {
                ForEach(people) { person in
                    row(person.name, detail: person.detail, detailColor: .textDark)
                }
            } header: {
                header(title)
            }
        }
    }

    private func header(_ text: Text) -> some View {
        text
            .font(.regular14)
            .foregroundStyle(Color.textDark)
            .textCase(nil)
    }

    private func row(_ name: String, detail: String?, detailColor: Color) -> some View {
        HStack(spacing: 12) {
            Avatar(name: name, url: nil, size: 36, isAccessible: false)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.regular16)
                    .foregroundStyle(Color.textDarkest)
                if let detail {
                    Text(detail)
                        .font(.regular14)
                        .foregroundStyle(detailColor)
                }
            }
            .multilineTextAlignment(.leading)
        }
        .accessibilityElement(children: .combine)
    }
}
