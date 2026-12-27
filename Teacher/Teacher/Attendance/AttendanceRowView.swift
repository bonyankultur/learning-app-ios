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

import Core
import SwiftUI

struct AttendanceRowView: View {
    @ObservedObject var row: AttendanceRowViewModel
    /// Not used in the body: it draws the row again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: row.didTap) {
            HStack(spacing: 12) {
                Avatar(name: row.name, url: row.avatarURL, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.name)
                        .font(.semibold16)
                        .foregroundStyle(Color.textDarkest)
                    // It is always there and always one line, so that the rows below do not jump when a mark changes.
                    Text(row.stateText)
                        .font(.regular13)
                        .foregroundStyle(row.stateColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .changesInOneStep()
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                row.mark.icon
                    .scaledIcon()
                    .foregroundStyle(row.mark.iconColor)
                    // Pale until the server has the mark.
                    .opacity(row.waiting == nil ? 1 : 0.35)
                    .changesInOneStep()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle(didTouch: row.didTouch))
        .overlay(alignment: .bottom) {
            Color.borderMedium
                .frame(height: 0.5)
                .padding(.leading, 64)
                // As far as the button below the list.
                .padding(.trailing, 16)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text(row.name))
        .accessibilityValue(Text(accessibilityValue))
        .accessibilityAction { row.didTap() }
        .identifier("Attendance.row.\(row.id)")
        // No full swipe: the buttons fill most of the row, so a normal drag would already choose the first one and close the row.
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            ForEach(row.mark.swipeOptions, id: \.self) { mark in
                Button {
                    row.choose(mark)
                } label: {
                    Label {
                        Text(mark.actionLabel)
                    } icon: {
                        mark.icon
                    }
                }
                .tint(mark.attendance == nil ? Color.backgroundDark : mark.color)
            }
        }
    }

    private var accessibilityValue: String {
        let state: String? = if row.hasFailed {
            String(localized: "Not saved", bundle: .teacher)
        } else if row.waiting != nil {
            String(localized: "Saving", bundle: .teacher)
        } else {
            nil
        }
        return [row.mark.label, state].compactMap { $0 }.joined(separator: ", ")
    }
}

private extension View {
    /// The mark changes when the finger leaves the row, and iOS animates that moment for the grey of the row.
    /// Without this, the old and the new word fade over each other and nobody can read them.
    func changesInOneStep() -> some View {
        contentTransition(.identity)
            .transaction { $0.animation = nil }
    }
}

/// Grey while the finger is on the row, as a row of iOS.
private struct RowButtonStyle: ButtonStyle {
    let didTouch: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.backgroundLight : Color.clear)
            .onChange(of: configuration.isPressed) { _, isPressed in
                if isPressed { didTouch() }
            }
    }
}

extension AttendanceRowViewModel {
    /// The line under the name. A mark that was not saved is more important than the mark that is there again.
    var stateText: String {
        hasFailed ? String(localized: "Not saved", bundle: .teacher) : mark.label
    }

    var stateColor: Color {
        hasFailed ? .textDanger : mark.attendance?.textColor ?? .textDark
    }
}

extension AttendanceMark {
    var label: String {
        attendance?.label ?? String(localized: "Unmarked", bundle: .teacher)
    }

    var actionLabel: String {
        attendance?.label ?? String(localized: "Unmark", bundle: .teacher)
    }

    var icon: Image {
        attendance?.icon ?? .emptyLine
    }

    var color: Color {
        attendance?.color ?? .borderDark
    }

    /// The same colour as the word in the row.
    var iconColor: Color {
        attendance?.textColor ?? color
    }
}
