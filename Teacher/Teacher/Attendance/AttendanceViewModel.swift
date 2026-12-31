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

    // MARK: - Outputs

    @Published private(set) var state = State.loading
    @Published private(set) var rows: [AttendanceRowViewModel] = []
    @Published private(set) var className = ""
    @Published private(set) var groups: [AttendanceGroup] = []
    @Published private(set) var group: AttendanceGroup?
    /// A day and not a moment, so that it stays the same when the phone comes to another time zone.
    @Published private(set) var chosenDay: AttendanceDay
    /// Of the open group, as the server gave them, with the marks that were made here since then.
    @Published private var knownDays = ActiveDays.all
    /// Is there while no lesson has taken place yet. The page then says when the first one is. The list of today is loaded all the same: it
    /// has the students for "call home", and it opens for an extra lesson.
    @Published private(set) var firstLesson: AttendanceDay?
    @Published private(set) var isMarkingRest = false {
        didSet {
            session.pagesAtWork.removeAll { $0 === self }
            if isMarkingRest { session.pagesAtWork.append(self) }
        }
    }
    @Published private(set) var problem: AttendanceProblem?
    let snackBarViewModel = SnackBarViewModel()
    /// The sheet with the people to call covers the page, and with it the lines of `snackBarViewModel`.
    var isUnderSheet = false

    var markedCount: Int { rows.filter { $0.isMarked }.count }
    var hasUnmarked: Bool { rows.contains { $0.mark.attendance == nil } }
    var isToday: Bool { chosenDay == today }
    var today: AttendanceDay { session.today }
    var date: Date { chosenDay.date }

    /// The yes to an extra lesson is for the whole class, so it counts in each group.
    var activeDays: ActiveDays { extraDay == today ? knownDays.withMarks(on: [today]) : knownDays }

    func canChoose(_ day: AttendanceDay) -> Bool { activeDays.contains(day, today: today) }

    /// Under the calendar. Not while the list of today is open, and not before the first lesson: that page has its own button.
    var offersExtraLesson: Bool {
        activeDays.offersExtraLesson(today: today) && firstLesson == nil && !isToday
    }

    func shows(_ row: AttendanceRowViewModel) -> Bool { rows.contains { $0 === row } }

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
        EmergencyContactsViewModel(pupil: pupil, session: session, className: className, isOffline: isOffline)
    }

    /// The group only if there is a choice, and the day only if it is not today.
    var subtitle: String {
        let day = isToday || firstLesson != nil ? nil : date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return [groupName, day].compactMap { $0 }.joined(separator: " · ")
    }

    /// Everything in one line, for a page whose bar has no place for the title.
    var titleLine: String { [className, subtitle].filter { $0.isNotEmpty }.joined(separator: " · ") }

    var isOnScreen: Bool { session.pageOnScreen === self }

    // MARK: - Private state

    private let session: RollCallSession
    private let haptics: AttendanceHaptics
    private let isOffline: () -> Bool
    /// The screen can stay open over night. It then goes on to the new day, but not away from a day that the teacher chose.
    private var followsToday = true
    /// False until the first day opens, and before the first lesson.
    private var hasOpenDay = false
    private var loadCount = 0
    private var isReading = false
    private var hasStarted = false
    private var isRestOnItsWay = false
    /// The list of the new group is not asked for yet, because it is not known which day opens.
    private var waitsForDays = false
    private let longestWaitForDays: TimeInterval
    private var daysCount = 0
    /// The day on which the teacher said yes to an extra lesson. Only this page knows it: the next one asks the server which days have marks.
    private var extraDay: AttendanceDay?
    /// Shows that a new day has begun.
    private var lastToday: AttendanceDay
    /// Goes up with each new list, so that the answer for an old one is known.
    private var listCount = 0
    private var subscriptions = Set<AnyCancellable>()
    private var day: String { chosenDay.text }

    private lazy var course = session.env.subscribe(GetCourse(courseID: session.context.id)) { [weak self] in
        self?.update()
    }

    init(
        session: RollCallSession,
        haptics: AttendanceHaptics = AttendanceHapticsLive(),
        longestWaitForDays: TimeInterval = 5,
        isOffline: @escaping () -> Bool = { OfflineModeAssembly.make().isNetworkOffline() }
    ) {
        self.session = session
        self.haptics = haptics
        self.longestWaitForDays = longestWaitForDays
        self.isOffline = isOffline
        chosenDay = session.today
        lastToday = session.today
        session.finishedRows
            .sink { [weak self] in self?.rowDidFinishSaving($0) }
            .store(in: &subscriptions)
    }

    /// While the rest is marked, a teacher who went back and opens the class again gets the same page. A new one would not know of the rest.
    static func page(of session: RollCallSession) -> AttendanceViewModel {
        session.pagesAtWork.last ?? AttendanceViewModel(session: session)
    }

    // MARK: - Inputs

    func viewDidAppear() {
        session.pageOnScreen = self
        haptics.prepare()
        guard !hasStarted else {
            didBecomeActive()
            rows = rows.map { session.rowOnItsWay($0.key) ?? $0 }
            if !waitsForDays { fetchActiveDays() }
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

    func viewDidDisappear() {
        if isOnScreen { session.pageOnScreen = nil }
        sendWaitingMarks()
    }

    func didBecomeActive() {
        guard !isMarkingRest, !waitsForDays, lastToday != today else { return }
        let nextDay = dayToGoOnTo(from: lastToday)
        lastToday = today
        // The texts can depend on today.
        objectWillChange.send()
        // The page never goes back.
        guard followsToday, let nextDay, nextDay > chosenDay else { return }
        show(group: group, day: nextDay)
    }

    /// The phone can have been away for a week, and then there is a newer lesson, although today has none.
    private func dayToGoOnTo(from lastToday: AttendanceDay) -> AttendanceDay? {
        guard activeDays == .all else {
            return if case .day(let day) = activeDays.opening(today: today) { day } else { nil }
        }
        // Nobody knows now if today has a lesson. The one that the page has named does count.
        if let firstLesson { return firstLesson <= today ? firstLesson : nil }
        // A page that has opened an earlier lesson stays there: the teacher would not see that today is a day without one.
        return chosenDay == lastToday ? today : nil
    }

    func select(_ group: AttendanceGroup) {
        // The buttons are off then, but a menu or the calendar can be open already.
        guard !isMarkingRest, group != self.group else { return }
        open(group)
    }

    func select(_ date: Date) {
        select(AttendanceDay(date, in: .current))
    }

    func select(_ day: AttendanceDay) {
        guard !isMarkingRest, day != chosenDay || firstLesson != nil, canChoose(day) else { return }
        followsToday = day == today
        show(group: group, day: day)
    }

    /// Opens the list of today although today has no lesson. Today then stays active in all groups while this page is open. After that, only
    /// marks keep it active.
    /// - parameter day: The one in the question to the teacher.
    /// - returns: False if that day is over. The teacher has not said yes to the new one, so the question must come again.
    @discardableResult
    func openExtraLesson(askedOn day: AttendanceDay) -> Bool {
        guard day == today else {
            didBecomeActive()
            return canChoose(today)
        }
        guard !isMarkingRest, firstLesson != nil || !isToday else { return true }
        extraDay = day
        followsToday = true
        show(group: group, day: today)
        return true
    }

    func retry() {
        guard group == nil else { return load() }
        course.refresh(force: true)
        loadGroups()
    }

    func refresh(completed: @escaping () -> Void) {
        fetchActiveDays()
        fetchRows { [weak self] result in
            self?.apply(result)
            // The list shows who has no mark. But a mark that did not arrive stays unsaved: nobody but the teacher knows what it was.
            if case .success = result, self?.problem == .restNotSaved { self?.problem = nil }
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
        if groups.isEmpty {
            leaveList()
            rows = []
            if state != .refused { showFailure(.refused) }
        }
        if let group { self.group = groups.first { $0.id == group.id } }
        update()
    }

    private func update() {
        if let name = course.first?.name {
            className = name
            session.className = name
        }
        // A teacher can mark all groups of the class, but the group that the teacher belongs to opens first.
        let ownIDs = Set(course.first?.sections.map { $0.id } ?? [])
        let hasAnswer = course.requested && !course.pending
        guard group == nil, !groups.isEmpty, hasAnswer || !ownIDs.isEmpty else { return }

        if let first = groups.first(where: { ownIDs.contains($0.id) }) ?? groups.first { open(first) }
    }

    private func show(group: AttendanceGroup?, day: AttendanceDay, firstLesson: AttendanceDay? = nil) {
        // The answer with the active days can be older than the marks of this list.
        let markedDays: Set<AttendanceDay> = rows.contains { $0.mark.attendance != nil } ? [chosenDay] : []
        leaveList()
        if let group { knownDays = session.adding(marksOnThePhoneOf: group.id, to: knownDays.withMarks(on: markedDays)) }
        self.group = group
        chosenDay = day
        self.firstLesson = firstLesson
        hasOpenDay = group != nil && firstLesson == nil
        if group != nil { load() }
    }

    // MARK: - Which day opens

    /// The days of the group say which one opens. But the teacher never waits long for them: without them, the page works as if there was no
    /// rule. An answer that comes later changes only the calendar, and not the day on which the teacher works by then.
    private func open(_ group: AttendanceGroup) {
        leaveList()
        self.group = group
        rows = []
        problem = nil
        state = .loading
        knownDays = .all
        firstLesson = nil
        waitsForDays = true
        let list = listCount
        let openDay = { [weak self] in
            guard let self, waitsForDays, listCount == list else { return }
            waitsForDays = false
            // Without an answer, another group must not take the teacher from the last lesson to today, which can be a day without one.
            if hasOpenDay, activeDays == .all || (!followsToday && canChoose(chosenDay)) {
                show(group: group, day: chosenDay)
            } else {
                openDayByItself()
            }
        }
        fetchActiveDays(then: openDay)
        if waitsForDays { DispatchQueue.main.asyncAfter(deadline: .now() + longestWaitForDays, execute: openDay) }
    }

    private func openDayByItself() {
        followsToday = true
        lastToday = today
        switch activeDays.opening(today: today) {
        case .day(let day): show(group: group, day: day)
        case .waitsForFirstLesson(let lesson): show(group: group, day: today, firstLesson: lesson)
        }
    }

    private func fetchActiveDays(then done: @escaping () -> Void = {}) {
        guard let group else { return }
        daysCount += 1
        let count = daysCount
        session.fetchActiveDays(groupID: group.id) { [weak self] days in
            // Only the newest question counts, and only for this group.
            guard let self, daysCount == count, self.group?.id == group.id else { return }
            knownDays = days
            // Before the first lesson no list is open, so a lesson that was moved can change the page. A missing answer does not.
            if let firstLesson, days != .all, days.opening(today: today) != .waitsForFirstLesson(firstLesson) { openDayByItself() }
            done()
        }
    }

    private func leaveList() {
        sendWaitingMarks()
        throwAwayRead()
        // Nothing has gone out for the rest yet, and now it never does.
        if isMarkingRest, !isRestOnItsWay { session.tell(.restNotSaved, day: chosenDay, inFull: true) }
        // The group can be gone while its rest is marked. The answer must not come into the new list, and the page must not wait for it.
        listCount += 1
        waitsForDays = false
        isMarkingRest = false
        isRestOnItsWay = false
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
        throwAwayRead()
        isReading = true
        let load = loadCount
        session.fetchStatuses(section: group.id, date: date) { [weak self] result in
            guard let self, loadCount == load else { return completed(nil) }
            isReading = false
            completed(result)
        }
    }

    private func throwAwayRead() {
        loadCount += 1
        isReading = false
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
        if problem == .unsavedMarks, !rows.contains(where: \.hasFailed) { problem = nil }
    }

    // MARK: - Saving

    private func rowDidFinishSaving(_ row: AttendanceRowViewModel) {
        if row.hasFailed, isOnScreen { haptics.savingDidFail() }
        guard shows(row) else {
            // It is from an earlier list or from another page of the same class. The list here can be older than the mark.
            if row.key.day == day, state == .loading || rows.contains(where: { $0.key == row.key }) { readAgain() }
            if isMarkingRest { markRestWhenAllAreSaved() }
            return
        }
        // The rows are their own objects, so the counts do not change without this.
        objectWillChange.send()

        if !row.hasFailed { problem = nil }
        if isMarkingRest { markRestWhenAllAreSaved() }
        // A list that is on its way now can be older than this mark. The answer to the rest is a new list anyway.
        if row.hasFailed || isReading, !isRestOnItsWay { fetchTrueMarks() }
    }

    private func readAgain() {
        // The right list comes when the day is known.
        guard !waitsForDays else { return }
        if state == .loading {
            fetchRows { [weak self] in self?.apply($0) }
        } else if state == .data {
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
            return stopRest(.unsavedMarks)
        }

        throwAwayRead()
        isRestOnItsWay = true
        let list = listCount
        let restDay = chosenDay
        session.markRestAsPresent(section: group.id, date: date) { [weak self] result in
            guard let self else { return }
            guard listCount == list else {
                if case .failure = result { session.tell(.restNotSaved, day: restDay, inFull: true) }
                return
            }
            isRestOnItsWay = false
            guard case .success(let statuses) = result else {
                stopRest(.restNotSaved)
                if isOnScreen { haptics.savingDidFail() }
                session.report(.attendanceRest)
                return fetchTrueMarks()
            }
            isMarkingRest = false
            apply(statuses)
            guard isOnScreen else {
                // Two fast taps can open the page two times. The one that the teacher sees now does not have these marks yet.
                if let page = session.pageOnScreen, page.day == day, !page.isMarkingRest { page.readAgain() }
                return
            }
            haptics.restWasSaved()
            snackBarViewModel.showSnack(String(localized: "Attendance saved", bundle: .teacher))
        }
    }

    private func stopRest(_ problem: AttendanceProblem) {
        isMarkingRest = false
        self.problem = problem
        if !isOnScreen { session.tell(problem, day: chosenDay) }
    }
}
