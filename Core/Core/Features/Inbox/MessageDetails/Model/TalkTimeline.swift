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

import Foundation

/// The messages of a conversation as a talk: the oldest first, with a line for each day, and those that one person writes at one time together.
struct TalkTimeline: Equatable {

    struct Message: Equatable {
        let id: String
        let writerID: String
        let date: Date?
        /// Without the writer.
        let receiverIDs: [String]
    }

    struct Bubble: Equatable, Identifiable {
        let id: String
        let isOwn: Bool
        /// Only above the first bubble of another person, and nil if there are just two people in the conversation.
        let writerID: String?
        /// Only below the last bubble that one person writes at one time.
        let time: String?
        /// Set if the message did not go to all people of the conversation.
        let onlyTo: [String]?
    }

    struct Day: Equatable, Identifiable {
        var id: String { bubbles.first?.id ?? title }
        /// Empty for messages without a date.
        let title: String
        let bubbles: [Bubble]
    }

    let days: [Day]

    /// Two messages of one person with a longer break between them have a time each.
    private static let longestBreak: TimeInterval = 300

    /// - parameters:
    ///   - messages: In any order.
    ///   - personIDs: Everybody in the conversation without the person who reads.
    init(messages: [Message], personIDs: Set<String>, myID: String) {
        let messages = messages.enumerated()
            .sorted { first, second in
                let dates = (first.element.date ?? .distantPast, second.element.date ?? .distantPast)
                // Canvas gives the newest one first, also if two have the same second.
                return dates.0 == dates.1 ? first.offset > second.offset : dates.0 < dates.1
            }
            .map(\.element)
        let calendar = Cal.currentCalendar
        let isSameDay = { (first: Message, second: Message) in
            guard let dates = first.date.flatMap({ date in second.date.map { (date, $0) } }) else { return first.date == second.date }
            return calendar.isDate(dates.0, inSameDayAs: dates.1)
        }
        let isTogether = { (first: Message, second: Message) in
            first.writerID == second.writerID && isSameDay(first, second)
                && (second.date ?? .distantPast).timeIntervalSince(first.date ?? .distantPast) <= Self.longestBreak
        }

        var days: [(first: Message, bubbles: [Bubble])] = []
        for (index, message) in messages.enumerated() {
            let before = index > 0 ? messages[index - 1] : nil
            let next = index + 1 < messages.count ? messages[index + 1] : nil
            let isFirstOfDay = before.map { !isSameDay($0, message) } ?? true
            let isOwn = message.writerID == myID
            let isNewWriter = isFirstOfDay || before?.writerID != message.writerID
            let everybody = personIDs.union([myID]).subtracting([message.writerID])
            let receiverIDs = message.receiverIDs.filter(everybody.contains)

            let bubble = Bubble(
                id: message.id,
                isOwn: isOwn,
                writerID: !isOwn && isNewWriter && personIDs.count > 1 ? message.writerID : nil,
                time: next.map { isTogether(message, $0) } == true ? nil : message.date?.timeOnlyString,
                // The server can leave out who got it. Then nobody knows, and the bubble says nothing.
                onlyTo: receiverIDs.isEmpty || Set(receiverIDs) == everybody ? nil : receiverIDs
            )
            if isFirstOfDay {
                days.append((message, [bubble]))
            } else {
                days[days.count - 1].bubbles.append(bubble)
            }
        }
        self.days = days.map { Day(title: Self.title(of: $0.first.date, in: calendar), bubbles: $0.bubbles) }
    }

    private static func title(of date: Date?, in calendar: Calendar) -> String {
        guard let date else { return "" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: Clock.now)).day ?? 0
        if days == 0 || days == 1 {
            // It stands alone in its line, and not inside a sentence.
            let text = date.relativeDateOnlyString
            return text.prefix(1).uppercased() + text.dropFirst()
        }
        return calendar.isDate(date, equalTo: Clock.now, toGranularity: .year) ? date.dayInMonth : date.dateOnlyString
    }
}
