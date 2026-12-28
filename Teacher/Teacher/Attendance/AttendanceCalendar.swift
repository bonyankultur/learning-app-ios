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
import UIKit

/// One month, in which only some days can be chosen. The date picker of the system cannot switch off single days.
struct AttendanceCalendar: UIViewRepresentable {
    static let width: CGFloat = 320

    /// Nil before the first lesson: no day is open then.
    let chosenDay: AttendanceDay?
    let today: AttendanceDay
    let activeDays: ActiveDays
    let choose: (AttendanceDay) -> Void

    /// Nobody can be present on a day that has not come. But the open day must be inside, or the system stops the app: with another time zone
    /// it can be later than today.
    var range: DateInterval {
        DateInterval(start: .distantPast, end: max(today, chosenDay ?? today).date)
    }

    /// Always the same kind, also if the phone has one with other years, and always with weeks from Monday. That moves the days to other places
    /// on the page, and the server still gets the day that the teacher has tapped.
    static func calendar(locale: Locale) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        return calendar.startingOnMonday
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Self.Context) -> UICalendarView {
        let view = UICalendarView()
        view.calendar = Self.calendar(locale: .current)
        view.availableDateRange = range
        let selection = UICalendarSelectionSingleDate(delegate: context.coordinator)
        view.selectionBehavior = selection
        selection.setSelected(chosenDay?.components, animated: false)
        view.setVisibleDateComponents((chosenDay ?? today).components, animated: false)
        view.setContentHuggingPriority(.required, for: .vertical)
        return view
    }

    func updateUIView(_ view: UICalendarView, context: Self.Context) {
        let old = context.coordinator.parent
        context.coordinator.parent = self
        guard let selection = view.selectionBehavior as? UICalendarSelectionSingleDate else { return }
        // First, because a new day can be chosen in the lines below. It never gets shorter while the old day is still chosen.
        if range.end > view.availableDateRange.end { view.availableDateRange = range }
        // A late answer can come while the calendar is open.
        if old.activeDays != activeDays { selection.updateSelectableDates() }
        if old.chosenDay != chosenDay { selection.setSelected(chosenDay?.components, animated: false) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: UICalendarView, context: Self.Context) -> CGSize? {
        view.systemLayoutSizeFitting(
            CGSize(width: Self.width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
    }

    final class Coordinator: NSObject, UICalendarSelectionSingleDateDelegate {
        var parent: AttendanceCalendar

        init(_ parent: AttendanceCalendar) {
            self.parent = parent
        }

        /// Without a day, the person would take away the choice. The open day stays chosen.
        func dateSelection(_ selection: UICalendarSelectionSingleDate, canSelectDate components: DateComponents?) -> Bool {
            guard let day = day(of: components) else { return false }
            return day == parent.chosenDay || parent.activeDays.contains(day, today: parent.today)
        }

        func dateSelection(_ selection: UICalendarSelectionSingleDate, didSelectDate components: DateComponents?) {
            if let day = day(of: components) { parent.choose(day) }
        }

        /// As it stands on the page. A moment of that day could be on the day before, if the phone has come to another time zone meanwhile.
        private func day(of components: DateComponents?) -> AttendanceDay? {
            guard let year = components?.year, let month = components?.month, let day = components?.day else { return nil }
            return AttendanceDay(year: year, month: month, day: day)
        }
    }
}
