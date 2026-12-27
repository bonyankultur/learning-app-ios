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
import Foundation

/// One student in the list. It shows a new mark as waiting until the server has it, and goes back to the old mark if that fails.
final class AttendanceRowViewModel: ObservableObject, Identifiable {

    // MARK: - Outputs

    let id: String
    let key: AttendanceMarkKey
    /// What the server has.
    @Published private(set) var saved: Status
    /// What the teacher chose, until the server has answered.
    @Published private(set) var waiting: AttendanceMark?
    @Published private(set) var hasFailed: Bool

    var name: String { saved.student?.name ?? "" }
    var avatarURL: URL? { saved.student?.avatarURL }
    var mark: AttendanceMark { waiting ?? AttendanceMark(attendance: saved.attendance) }
    var isBusy: Bool { waiting != nil || isSending }
    var isMarked: Bool { saved.attendance != nil }

    // MARK: - Private state

    private let session: RollCallSession
    private let haptics: AttendanceHaptics
    /// A teacher can tap several times to reach a mark. Only the last one goes to the server.
    private let delay: TimeInterval = 1
    private(set) var timer: Timer?
    private var isSending = false

    init(status: Status, key: AttendanceMarkKey, session: RollCallSession, haptics: AttendanceHaptics) {
        self.id = key.studentID
        self.key = key
        self.saved = status
        self.session = session
        self.haptics = haptics
        // The mark can have failed after the teacher left the page, and nobody has said it yet.
        self.hasFailed = session.hasUnsavedMark(key)
    }

    // MARK: - Inputs

    /// The finger is on the row, and a tap can follow.
    func didTouch() {
        haptics.prepare()
    }

    func didTap() {
        choose(mark.next)
    }

    func choose(_ mark: AttendanceMark) {
        let isNew = mark != self.mark
        hasFailed = false
        waiting = mark
        session.rowWillSend(self)
        if isNew { haptics.markDidChange(to: mark) }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [self] _ in
            sendWaitingMark()
        }
    }

    func sendWaitingMark() {
        timer?.invalidate()
        timer = nil
        guard let mark = waiting, !isSending else { return }
        // The server can have a mark although its answer was lost. So after a failure `saved` is no reason to leave out the next choice.
        guard session.lostMarks[key] != nil || mark.attendance != saved.attendance else {
            waiting = nil
            return session.rowDidFinish(self)
        }

        isSending = true
        var status = saved
        status.attendance = mark.attendance
        // The list can be from a time when the phone was in another time zone.
        if let day = AttendanceDay(text: key.day) { status.date = day.date }
        session.updateStatus(status, lost: session.lostMarks[key] ?? []) { [self] result in
            isSending = false
            switch result {
            case .success(let answer):
                session.lostMarks[key] = nil
                saved.id = answer.id
                saved.attendance = answer.attendance
                if waiting == mark {
                    waiting = nil
                } else if timer == nil {
                    // The teacher chose another mark in the meantime, and its time is over already.
                    return sendWaitingMark()
                }
            case .failure:
                let unsaved = waiting ?? mark
                timer?.invalidate()
                timer = nil
                waiting = nil
                hasFailed = true
                session.lostMarks[key, default: []].insert(mark)
                session.report(.attendanceMark)
                return session.rowDidFinish(self, unsaved: unsaved)
            }
            session.rowDidFinish(self)
        }
    }

    /// Takes a newer answer of the server, but not over a mark that is on its way.
    func update(_ status: Status) {
        guard !isBusy else { return }
        saved = status
        hasFailed = session.hasUnsavedMark(key)
    }
}
