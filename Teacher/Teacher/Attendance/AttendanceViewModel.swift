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
import Core
import Foundation

/// The attendance of a class on one day. There is one mark for each student and day.
final class AttendanceViewModel: ObservableObject {

    enum State: Equatable {
        case loading, data, empty, failed
        /// The teacher has no right to mark this group.
        case refused
    }

    enum Problem {
        /// Some marks did not reach the server, so it is not known who the rest are.
        case unsavedMarks
        case restNotSaved
    }

    // MARK: - Outputs

    @Published private(set) var state = State.loading
    @Published private(set) var rows: [AttendanceRowViewModel] = []
    @Published private(set) var className = ""
    @Published private(set) var groups: [AttendanceGroup] = []
    @Published private(set) var group: AttendanceGroup?
    @Published private(set) var date = Clock.now
    @Published private(set) var isMarkingRest = false
    @Published private(set) var problem: Problem?
    let snackBarViewModel = SnackBarViewModel()

    var markedCount: Int { rows.filter { $0.isMarked }.count }
    var hasUnmarked: Bool { rows.contains { $0.mark.attendance == nil } }
    var isToday: Bool { Calendar.current.isDate(date, inSameDayAs: Clock.now) }

    private var groupName: String? { groups.count > 1 ? group?.name : nil }

    // MARK: - Call home

    var hasCallHomeButton: Bool { SchoolLogin.offersCallHome }
    var classAndGroup: String { [className, groupName].compactMap { $0 }.joined(separator: " · ") }
    var receptionPhone: PhoneNumber? { session.env.userDefaults?.receptionPhone.map { PhoneNumber($0) } }

    /// Nil if the list is there, or on its way.
    var callHomeProblem: CallHomeProblem? {
        switch state {
        case .loading, .data: nil
        case .empty: .noPupils
        case .failed, .refused: isOffline() ? .offline : .failed
        }
    }

    func makeContacts(of pupil: CallHomePupil) -> EmergencyContactsViewModel {
        EmergencyContactsViewModel(pupil: pupil, session: session, isOffline: isOffline)
    }

    /// The group only if there is a choice, and the day only if it is not today.
    var subtitle: String {
        let day = isToday ? nil : date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return [groupName, day].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: - Private state

    private let session: RollCallSession
    private let haptics: AttendanceHaptics
    private let isOffline: () -> Bool
    /// The screen can stay open over night. It then goes on to the new day, but not away from a day that the teacher chose.
    private var followsToday = true
    private var loadCount = 0
    private var hasStarted = false
    private var isRestOnItsWay = false
    /// Goes up with each new list, so that the answer for an old one is known.
    private var listCount = 0
    private var subscriptions = Set<AnyCancellable>()
    private var day: String { Status.dateFormatter.string(from: date) }

    private lazy var course = session.env.subscribe(GetCourse(courseID: session.context.id)) { [weak self] in
        self?.update()
    }

    init(
        session: RollCallSession,
        haptics: AttendanceHaptics = AttendanceHapticsLive(),
        isOffline: @escaping () -> Bool = { OfflineModeAssembly.make().isNetworkOffline() }
    ) {
        self.session = session
        self.haptics = haptics
        self.isOffline = isOffline
        session.finishedRows
            .sink { [weak self] in self?.rowDidFinishSaving($0) }
            .store(in: &subscriptions)
    }

    // MARK: - Inputs

    func viewDidAppear() {
        haptics.prepare()
        guard !hasStarted else {
            didBecomeActive()
            // Two fast taps can open the page two times. Then the marks of the upper one are not in this list yet.
            if state == .data, !isMarkingRest { fetchTrueMarks() }
            return
        }
        hasStarted = true
        // The name is known from the page before, so it does not wait for an answer.
        update()
        course.refresh()
        loadGroups()
    }

    func didBecomeActive() {
        guard followsToday, !isToday, !isMarkingRest else { return }
        show(group: group, date: Clock.now)
    }

    func select(_ group: AttendanceGroup) {
        // The buttons are off then, but a menu or the calendar can be open already.
        guard !isMarkingRest, group != self.group else { return }
        show(group: group, date: date)
    }

    func select(_ date: Date) {
        guard !isMarkingRest, !Calendar.current.isDate(date, inSameDayAs: self.date) else { return }
        followsToday = Calendar.current.isDate(date, inSameDayAs: Clock.now)
        show(group: group, date: date)
    }

    func retry() {
        guard group == nil else { return load() }
        course.refresh(force: true)
        loadGroups()
    }

    func refresh(completed: @escaping () -> Void) {
        fetchRows { [weak self] result in
            if case .success = result {
                self?.rows.forEach { $0.forgetFailure() }
                self?.problem = nil
            }
            self?.apply(result)
            completed()
        }
    }

    /// For the moment when the teacher leaves the screen or the app.
    func sendWaitingMarks() {
        rows.forEach { $0.sendWaitingMark() }
    }

    func markRestAsPresent() {
        guard !isMarkingRest else { return }
        isMarkingRest = true
        problem = nil
        // The server must know the waiting marks first, also those of an earlier list. Without them it takes these students for the rest.
        session.rowsOnTheirWay(onDay: day).forEach { $0.sendWaitingMark() }
        markRestWhenAllAreSaved()
    }

    // MARK: - Groups

    private func loadGroups() {
        state = .loading
        // The list does not wait for the groups if the session knows them. They are asked again all the same, because they can change.
        if let groups = session.knownGroups { show(groups) }
        session.fetchGroups { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let groups): show(groups)
            case .failure(.refused): showFailure(.refused)
            case .failure(let error): if groups.isEmpty { showFailure(error) }
            }
        }
    }

    private func show(_ groups: [AttendanceGroup]) {
        self.groups = groups
        if groups.isEmpty, state != .refused { showFailure(.refused) }
        if let group { self.group = groups.first { $0.id == group.id } }
        update()
    }

    private func update() {
        if let name = course.first?.name { className = name }
        // A teacher can mark all groups of the class, but the group that the teacher belongs to opens first.
        let ownIDs = Set(course.first?.sections.map { $0.id } ?? [])
        let hasAnswer = course.requested && !course.pending
        guard group == nil, !groups.isEmpty, hasAnswer || !ownIDs.isEmpty else { return }

        show(group: groups.first { ownIDs.contains($0.id) } ?? groups.first, date: date)
    }

    private func show(group: AttendanceGroup?, date: Date) {
        sendWaitingMarks()
        // The group can be gone while its rest is marked. The answer must not come into the new list, and the page must not wait for it.
        listCount += 1
        isMarkingRest = false
        isRestOnItsWay = false
        self.group = group
        self.date = date
        if group != nil { load() }
    }

    // MARK: - Loading

    private func load() {
        rows = []
        problem = nil
        state = .loading
        fetchRows { [weak self] in self?.apply($0) }
    }

    /// Gives no answer if the teacher went on to another group or day in the meantime.
    private func fetchRows(completed: @escaping (Result<[Status], RollCallError>?) -> Void) {
        guard let group else { return completed(nil) }
        loadCount += 1
        let load = loadCount
        session.fetchStatuses(section: group.id, date: date) { [weak self] result in
            completed(self?.loadCount == load ? result : nil)
        }
    }

    private func apply(_ result: Result<[Status], RollCallError>?) {
        switch result {
        case .success(let statuses): apply(statuses)
        case .failure(.refused): showFailure(.refused)
        case .failure(let error):
            // A list that is there already stays. It has only marks that the server had.
            if rows.isEmpty { showFailure(error) }
        case nil: break
        }
    }

    private func showFailure(_ error: RollCallError) {
        state = error == .refused ? .refused : .failed
        session.report(error == .refused ? .attendanceRight : .attendanceList)
    }

    /// Keeps the order of the server, and the rows that have a mark on its way, also if that mark is from an earlier list.
    private func apply(_ statuses: [Status]) {
        rows = statuses.map { status in
            let key = AttendanceMarkKey(studentID: status.studentID.value, day: day)
            session.serverHas(status.attendance, for: key)
            guard let row = session.rowOnItsWay(key) ?? rows.first(where: { $0.key == key }) else {
                return AttendanceRowViewModel(status: status, key: key, session: session, haptics: haptics)
            }
            row.update(status)
            return row
        }
        state = rows.isEmpty ? .empty : .data
    }

    // MARK: - Saving

    private func rowDidFinishSaving(_ row: AttendanceRowViewModel) {
        if row.hasFailed { haptics.savingDidFail() }
        guard rows.contains(where: { $0 === row }) else {
            // The teacher is on another group or day already, so the row can not tell it.
            if row.hasFailed {
                snackBarViewModel.showSnack(String(localized: "The mark for \(row.name) was not saved.", bundle: .teacher))
            }
            readAgain(after: row)
            if isMarkingRest { markRestWhenAllAreSaved() }
            return
        }
        // The rows are their own objects, so the counts do not change without this.
        objectWillChange.send()

        if !row.hasFailed {
            problem = nil
            // A list that is on its way now can be older than this mark.
            loadCount += 1
        }
        if isMarkingRest {
            markRestWhenAllAreSaved()
        } else if row.hasFailed {
            fetchTrueMarks()
        }
    }

    /// The mark is from an earlier list or from another page of the same class. The list here can be older than the mark.
    private func readAgain(after row: AttendanceRowViewModel) {
        guard row.key.day == day else { return }
        if state == .loading {
            fetchRows { [weak self] in self?.apply($0) }
        } else if rows.contains(where: { $0.key == row.key }) {
            fetchTrueMarks()
        }
    }

    /// An answer can be lost although the server has the mark. A new list shows what is true.
    private func fetchTrueMarks() {
        fetchRows { [weak self] result in
            guard case .success = result else { return }
            self?.apply(result)
        }
    }

    private func markRestWhenAllAreSaved() {
        guard isMarkingRest, !isRestOnItsWay, session.rowsOnTheirWay(onDay: day).isEmpty, let group else { return }
        // A student who was marked absent must not become present because the mark did not arrive. The server marks only the students of this
        // group, so a mark that failed in another group does not count here.
        guard !rows.contains(where: { session.hasUnsavedMark($0.key) && !$0.isMarked }) else {
            isMarkingRest = false
            problem = .unsavedMarks
            return
        }

        loadCount += 1
        isRestOnItsWay = true
        let list = listCount
        session.markRestAsPresent(section: group.id, date: date) { [weak self] result in
            guard let self else { return }
            guard listCount == list else {
                if case .failure = result { snackBarViewModel.showSnack(String(localized: "Could not save. Try again.", bundle: .teacher)) }
                return
            }
            isRestOnItsWay = false
            isMarkingRest = false
            guard case .success(let statuses) = result else {
                problem = .restNotSaved
                haptics.savingDidFail()
                session.report(.attendanceRest)
                return fetchTrueMarks()
            }
            apply(statuses)
            haptics.restWasSaved()
            snackBarViewModel.showSnack(String(localized: "Attendance saved", bundle: .teacher))
        }
    }
}
