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

@testable import Core
@testable import Teacher
import Foundation
import SwiftUI
import TestsFoundation
import XCTest

final class AttendanceViewModelTests: TeacherTestCase {

    private static let testData = (
        today: Date.make(year: 2026, month: 10, day: 5),
        tomorrow: Date.make(year: 2026, month: 10, day: 6),
        yesterday: Date.make(year: 2026, month: 10, day: 4)
    )
    private lazy var testData = Self.testData

    private var testee: AttendanceViewModel!
    private var session: RollCallSession!
    private var receiver: TelemetryReceiverMock!
    private var haptics: AttendanceHapticsMock!
    private var linesOnOtherPages: [String] = []
    /// For each group. Canvas gives them all in one answer.
    private var lessons: [String: [APICalendarEvent]] = [:]

    override func setUp() {
        super.setUp()
        Clock.mockNow(testData.today)
        receiver = .init()
        SchoolTelemetry.receiver = receiver
        SchoolTelemetry.forgetWhatHappened()
        session = .init(context: .course("42"), toolID: "7", env: environment)
        session.baseURL = .make("https://some.domain.com")
        session.finishOpening(.success(API()))
        linesOnOtherPages = []
        lessons = [:]
        session.showOnOtherPage = { [weak self] in self?.linesOnOtherPages.append($0) }
        haptics = .init()
        testee = .init(session: session, haptics: haptics)

        api.mock(GetCourse(courseID: "42"), value: .make(id: "42", name: "some class", sections: [
            .init(end_at: nil, id: "14", name: "group 2", start_at: nil)
        ]))
        mock("/courses/42/sections", data: Data("[{\"id\": \"13\", \"name\": \"group 1\"}, {\"id\": \"14\", \"name\": \"group 2\"}]".utf8))
        mockList(section: "14", listWithOneMark)
    }

    override func tearDown() {
        // A mark waits one second before it goes to the server, also when the screen is gone. Without this, the mark of
        // one test goes out in a later test, fails there and is counted as an error of that test.
        testee?.rows.forEach { $0.timer?.invalidate() }
        testee = nil
        session = nil
        haptics = nil
        SchoolTelemetry.forgetWhatHappened()
        SchoolTelemetry.receiver = nil
        receiver = nil
        Clock.reset()
        super.tearDown()
    }

    // MARK: - Call home

    func test_hasCallHomeButton_shouldFollowTheSettingsOfTheSchool() {
        XCTAssertEqual(testee.hasCallHomeButton, true)

        // WHEN only the teachers have a login
        useSchool(["pupils": false])
        // THEN
        XCTAssertEqual(testee.hasCallHomeButton, false)

        // WHEN
        useSchool(["pupils": false, "callHome": true])
        // THEN
        XCTAssertEqual(testee.hasCallHomeButton, true)
    }

    func test_callHome_shouldNameTheClassAndTheGroupButNotTheDay() {
        appear()
        XCTAssertEqual(testee.classAndGroup, "some class · group 2")

        testee.select(testData.yesterday)
        XCTAssertEqual(testee.classAndGroup, "some class · group 2")
    }

    func test_titleLine_shouldNameTheClassTheGroupAndTheDay() {
        appear()
        XCTAssertEqual(testee.titleLine, "some class · group 2")

        testee.select(testData.yesterday)
        let day = testData.yesterday.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        XCTAssertEqual(testee.titleLine, "some class · group 2 · \(day)")
    }

    func test_callHomeProblem() {
        var isOffline = false
        testee = .init(session: session, haptics: haptics) { isOffline }

        // WHEN the list is on its way
        XCTAssertEqual(testee.callHomeProblem, nil)
        // WHEN it is there
        appear()
        XCTAssertEqual(testee.callHomeProblem, nil)

        // WHEN nobody is in the group
        mockList(section: "13", [])
        testee.select(.init(id: "13", name: "group 1"))
        XCTAssertEqual(testee.callHomeProblem, .noPupils)

        // WHEN the list does not come
        mock(listPath(section: "14"), data: nil, code: 500)
        testee.select(.init(id: "14", name: "group 2"))
        XCTAssertEqual(testee.callHomeProblem, .failed)
        isOffline = true
        XCTAssertEqual(testee.callHomeProblem, .offline)
    }

    func test_receptionPhone_shouldStayOnThePhoneForATimeWithoutTheInternet() {
        XCTAssertEqual(testee.receptionPhone, nil)
        mock("/courses/42/sections", data: Data("[{\"id\": \"14\", \"name\": \"group 2\", \"reception_phone\": \"+46701740699\"}]".utf8))
        appear()
        XCTAssertEqual(testee.receptionPhone?.text, "070-174 06 99")

        // WHEN the app starts again without the internet: the tool does not open
        session = .init(context: .course("42"), toolID: "7", env: environment)
        testee = .init(session: session, haptics: haptics) { true }
        appear()
        // THEN
        XCTAssertEqual(testee.state, .failed)
        XCTAssertEqual(testee.callHomeProblem, .offline)
        XCTAssertEqual(testee.receptionPhone?.text, "070-174 06 99")

        // WHEN another person logs in
        environment.userDefaults = SessionDefaults(sessionID: "some other session")
        // THEN
        XCTAssertEqual(testee.receptionPhone, nil)
    }

    // MARK: - Loading

    func test_viewDidAppear_shouldShowTheTeachersOwnGroupToday() {
        appear()

        XCTAssertEqual(testee.state, .data)
        XCTAssertEqual(testee.className, "some class")
        XCTAssertEqual(testee.group?.id, "14")
        XCTAssertEqual(testee.subtitle, "group 2")
        XCTAssertEqual(testee.rows.map(\.name), ["name 1", "name 2"])
        XCTAssertEqual(testee.markedCount, 1)
        XCTAssertEqual(testee.hasUnmarked, true)
    }

    func test_viewDidAppear_whenThereIsOneGroup_shouldNotNameIt() {
        mock("/courses/42/sections", data: Data("[{\"id\": \"14\", \"name\": \"group 2\"}]".utf8))

        appear()

        XCTAssertEqual(testee.subtitle, "")
    }

    func test_viewDidAppear_whenTheSessionKnowsTheGroups_shouldNotWaitForThem() {
        appear()
        let groups = mock("/courses/42/sections", data: Data("[{\"id\": \"13\", \"name\": \"new name\"}]".utf8))
        groups.suspend()
        mockList(section: "13", [.make(id: nil, studentID: "3", student: .make(name: "name 3"))])
        testee = .init(session: session)

        // WHEN the groups are on their way
        appear()
        // THEN
        XCTAssertEqual(testee.className, "some class")
        XCTAssertEqual(testee.rows.map(\.name), ["name 1", "name 2"])

        // WHEN the group of the list is gone
        groups.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.group?.name, "new name")
        XCTAssertEqual(testee.rows.map(\.name), ["name 3"])
    }

    func test_state_whenGroupsDoNotCome() {
        // WHEN the server has a fault
        mock("/courses/42/sections", data: nil, code: 500)
        appear()
        // THEN
        XCTAssertEqual(testee.state, .failed)

        // WHEN the teacher tries again, but has no right
        mock("/courses/42/sections", data: Data("{}".utf8), code: 403)
        testee.retry()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.state, .refused)
    }

    func test_refresh_whenItFails_shouldKeepTheList() {
        appear()
        mock(listPath(section: "14"), data: nil, code: 500)

        let completed = expectation(description: "completed")
        testee.refresh { completed.fulfill() }
        wait(for: [completed], timeout: 1)

        XCTAssertEqual(testee.state, .data)
        XCTAssertEqual(testee.rows.count, 2)
    }

    // MARK: - Another group or day

    func test_selectGroup_shouldLoadItsList() {
        mockList(section: "13", [.make(id: nil, studentID: "3", student: .make(name: "name 3"))])
        appear()

        testee.select(testee.groups[0])
        drainMainQueue()

        XCTAssertEqual(testee.rows.map(\.name), ["name 3"])
    }

    func test_selectDate_shouldLoadThatDayAndNameIt() {
        mockList(section: "14", day: "2026-10-04", [.make(id: "92", studentID: "1", attendance: .late)])
        appear()

        testee.select(testData.yesterday)
        drainMainQueue()

        XCTAssertEqual(testee.rows.map(\.mark.attendance), [.late])
        XCTAssertEqual(testee.isToday, false)
        XCTAssertEqual(testee.subtitle.hasPrefix("group 2 · "), true)
    }

    func test_selectDate_whenOldAnswerComesLate_shouldKeepTheListOfTheChosenDay() {
        let oldList = mockList(section: "14", [.make(id: "91", studentID: "1", attendance: .present)])
        mockList(section: "14", day: "2026-10-04", [.make(id: "92", studentID: "1", attendance: .late)])
        oldList.suspend()
        testee.viewDidAppear()
        waitUntil(5, shouldFail: true) { !oldList.queue.isEmpty }

        testee.select(testData.yesterday)
        drainMainQueue()
        oldList.resume()
        drainMainQueue()

        XCTAssertEqual(testee.chosenDay, AttendanceDay(testData.yesterday, in: .current))
        XCTAssertEqual(testee.rows.map(\.mark.attendance), [.late])
    }

    func test_didBecomeActive_onTheNextDay() {
        mockList(section: "14", day: "2026-10-06", [.make(id: nil, studentID: "1")])
        appear()

        // WHEN the screen showed the day of today
        Clock.mockNow(testData.tomorrow)
        testee.didBecomeActive()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.chosenDay, AttendanceDay(testData.tomorrow, in: .current))
        XCTAssertEqual(testee.markedCount, 0)

        // WHEN the teacher chose a day
        testee.select(testData.yesterday)
        testee.didBecomeActive()
        // THEN
        XCTAssertEqual(testee.chosenDay, AttendanceDay(testData.yesterday, in: .current))
    }

    // MARK: - Only days with a lesson

    func test_viewDidAppear_whenTodayHasALesson_shouldOpenToday() {
        mockDays(lessons: ["2026-10-04", "2026-10-05"])

        appear()

        XCTAssertEqual(testee.isToday, true)
        XCTAssertEqual(testee.state, .data)
        XCTAssertEqual(testee.canChoose(.init(year: 2026, month: 10, day: 3)), false)
    }

    func test_viewDidAppear_whenTodayHasNoLesson_shouldOpenTheLatestLesson() {
        mockList(section: "14", day: "2026-10-03", [.make(id: "92", studentID: "1", attendance: .late)])
        mockDays(lessons: ["2026-10-03", "2026-10-11"], marked: ["2026-10-04"])

        appear()

        XCTAssertEqual(testee.chosenDay.text, "2026-10-03")
        XCTAssertEqual(testee.rows.map(\.mark.attendance), [.late])
        XCTAssertEqual(testee.subtitle.hasPrefix("group 2 · "), true)
        // It has marks.
        XCTAssertEqual(testee.canChoose(.init(year: 2026, month: 10, day: 4)), true)
        XCTAssertEqual(testee.canChoose(.init(year: 2026, month: 10, day: 2)), false)
        XCTAssertEqual(testee.canChoose(.init(year: 2026, month: 10, day: 11)), false)
    }

    func test_select_whenTheDayHasNoLesson_shouldStay() {
        mockDays(lessons: ["2026-10-05"])
        appear()

        testee.select(testData.yesterday)

        XCTAssertEqual(testee.isToday, true)
    }

    func test_viewDidAppear_whenTheServerDoesNotKnowMarkedDays_shouldWorkAsWithoutTheRule() {
        mockDays(lessons: ["2026-10-04"])
        mock("/sections/14/marked_days", data: Data("{}".utf8), code: 404)

        appear()

        XCTAssertEqual(testee.isToday, true)
        XCTAssertEqual(testee.state, .data)
        XCTAssertEqual(testee.activeDays, .all)
    }

    func test_viewDidAppear_whenTheDaysComeTooLate_shouldOpenTodayAndKeepIt() {
        testee = .init(session: session, haptics: haptics, longestWaitForDays: 0.1)
        let marked = mockDays(lessons: ["2026-10-04"])
        marked.suspend()

        // WHEN
        appear()
        // THEN
        XCTAssertEqual(testee.isToday, true)
        XCTAssertEqual(testee.state, .data)
        XCTAssertEqual(testee.canChoose(.init(year: 2026, month: 10, day: 3)), true)

        // WHEN the teacher works on the list
        marked.resume()
        drainMainQueue()
        // THEN only the calendar changes
        XCTAssertEqual(testee.isToday, true)
        XCTAssertEqual(testee.rows.count, 2)
        XCTAssertEqual(testee.canChoose(.init(year: 2026, month: 10, day: 3)), false)
        XCTAssertEqual(testee.canChoose(testee.today), false)

        // WHEN the teacher looks at another day
        testee.select(testData.yesterday)
        // THEN there is a way back to the marks of today
        XCTAssertEqual(testee.chosenDay, AttendanceDay(testData.yesterday, in: .current))
        XCTAssertEqual(testee.canChoose(testee.today), true)
    }

    func test_refresh_shouldAskForTheDaysAgainAndKeepTheOpenDay() {
        mockDays(lessons: ["2026-10-05"])
        appear()

        // WHEN the lesson was moved
        mockDays(lessons: ["2026-10-04"])
        refresh()
        // THEN
        XCTAssertEqual(testee.isToday, true)
        XCTAssertEqual(testee.canChoose(.init(year: 2026, month: 10, day: 4)), true)
        XCTAssertEqual(testee.canChoose(testee.today), false)

        // WHEN there is no answer
        mock("/sections/14/marked_days", data: nil, code: 500)
        refresh()
        // THEN nobody is locked out
        XCTAssertEqual(testee.activeDays, .all)
    }

    func test_selectGroup_whenItHasOtherDays_shouldOpenItsOwnDay() {
        mockDays(lessons: ["2026-10-05"])
        mockDays(group: "13", lessons: ["2026-10-04"])
        mockList(section: "13", day: "2026-10-04", [.make(id: nil, studentID: "3", student: .make(name: "name 3"))])
        appear()

        testee.select(testee.groups[0])
        drainMainQueue()

        XCTAssertEqual(testee.chosenDay, AttendanceDay(testData.yesterday, in: .current))
        XCTAssertEqual(testee.rows.map(\.name), ["name 3"])
    }

    func test_selectGroup_whenTheTeacherHasChosenADay_shouldKeepItIfItIsActive() {
        mockDays(lessons: ["2026-10-04", "2026-10-05"])
        mockDays(group: "13", lessons: ["2026-10-04", "2026-10-05"])
        mockList(section: "14", day: "2026-10-04", [.make(id: "92", studentID: "1", attendance: .late)])
        mockList(section: "13", day: "2026-10-04", [.make(id: nil, studentID: "3", student: .make(name: "name 3"))])
        appear()
        testee.select(testData.yesterday)

        testee.select(testee.groups[0])
        drainMainQueue()

        XCTAssertEqual(testee.chosenDay, AttendanceDay(testData.yesterday, in: .current))
        XCTAssertEqual(testee.rows.map(\.name), ["name 3"])
    }

    func test_didBecomeActive_onTheNextDay_shouldGoOnOnlyToAnActiveDay() {
        mockList(section: "14", day: "2026-10-07", [.make(id: nil, studentID: "1")])
        mockDays(lessons: ["2026-10-05", "2026-10-07"])
        appear()

        // WHEN
        Clock.mockNow(testData.tomorrow)
        testee.didBecomeActive()
        // THEN
        XCTAssertEqual(testee.chosenDay, AttendanceDay(testData.today, in: .current))

        // WHEN
        Clock.mockNow(testData.tomorrow.addDays(1))
        testee.didBecomeActive()
        // THEN
        XCTAssertEqual(testee.isToday, true)
    }

    func test_didBecomeActive_whenAllDaysAreActiveAgain_shouldKeepAnEarlierLesson() {
        mockList(section: "14", day: "2026-10-04", listWithOneMark)
        mockDays(lessons: ["2026-10-04"])
        appear()

        // WHEN the days can not be loaded any more
        mock("/sections/14/marked_days", data: nil, code: 500)
        refresh()
        testee.didBecomeActive()
        // THEN
        XCTAssertEqual(testee.canChoose(testee.today), true)
        XCTAssertEqual(testee.chosenDay, AttendanceDay(testData.yesterday, in: .current))

        // WHEN a new day begins
        Clock.mockNow(testData.tomorrow)
        testee.didBecomeActive()
        // THEN
        XCTAssertEqual(testee.chosenDay, AttendanceDay(testData.yesterday, in: .current))
    }

    func test_didBecomeActive_whenAllDaysAreActiveBeforeTheFirstLesson_shouldGoOnOnlyToThatLesson() {
        mockDays(lessons: ["2026-10-07"])
        appear()
        mock("/sections/14/marked_days", data: nil, code: 500)
        testee.viewDidAppear()
        drainMainQueue()
        XCTAssertEqual(testee.activeDays, .all)

        // WHEN
        Clock.mockNow(testData.tomorrow)
        testee.didBecomeActive()
        // THEN
        XCTAssertEqual(testee.firstLesson?.text, "2026-10-07")

        // WHEN
        Clock.mockNow(.make(year: 2026, month: 10, day: 8))
        testee.didBecomeActive()
        // THEN
        XCTAssertEqual(testee.firstLesson, nil)
        XCTAssertEqual(testee.chosenDay.text, "2026-10-07")
    }

    // MARK: - No marks on a wrong day

    func test_selectGroup_whenItsDaysDoNotCome_shouldKeepTheDayThatOpenedByItself() {
        mockDays(lessons: ["2026-10-04"])
        mockList(section: "13", day: "2026-10-04", [.make(id: nil, studentID: "3", student: .make(name: "name 3"))])
        mock("/sections/13/marked_days", data: nil, code: 500)
        appear()

        testee.select(testee.groups[0])
        drainMainQueue()

        XCTAssertEqual(testee.chosenDay.text, "2026-10-04")
        XCTAssertEqual(testee.rows.map(\.name), ["name 3"])
    }

    func test_selectGroup_whenItsDaysComeTooLate_shouldKeepTheDayThatOpenedByItself() {
        testee = .init(session: session, haptics: haptics, longestWaitForDays: 0.1)
        mockDays(lessons: ["2026-10-04"])
        mockList(section: "13", day: "2026-10-04", [.make(id: nil, studentID: "3", student: .make(name: "name 3"))])
        appear()
        let marked = mockDays(group: "13", lessons: ["2026-10-05"])
        marked.suspend()

        // WHEN
        testee.select(testee.groups[0])
        waitUntil(5, shouldFail: true) { testee.state != .loading }
        // THEN
        XCTAssertEqual(testee.chosenDay.text, "2026-10-04")

        // WHEN
        marked.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.chosenDay.text, "2026-10-04")
        XCTAssertEqual(testee.canChoose(testee.today), true)
    }

    func test_didBecomeActive_afterAWeek_shouldGoOnToTheNewestLesson() {
        mockDays(lessons: ["2026-10-04", "2026-10-11"])
        appear()
        XCTAssertEqual(testee.chosenDay.text, "2026-10-04")

        // WHEN it is Monday again
        Clock.mockNow(.make(year: 2026, month: 10, day: 12))
        testee.didBecomeActive()
        // THEN
        XCTAssertEqual(testee.chosenDay.text, "2026-10-11")
    }

    func test_didBecomeActive_onANewDayWithoutALesson_shouldNotGoBack() {
        mockDays(lessons: ["2026-10-04"])
        appear()
        testee.openExtraLesson(askedOn: testee.today)

        Clock.mockNow(testData.tomorrow)
        testee.didBecomeActive()

        XCTAssertEqual(testee.chosenDay.text, "2026-10-05")
    }

    func test_didBecomeActive_afterTheFirstLesson_shouldOpenIt() {
        mockDays(lessons: ["2026-10-07"])
        appear()

        // WHEN it is still to come
        Clock.mockNow(testData.tomorrow)
        testee.didBecomeActive()
        // THEN
        XCTAssertEqual(testee.firstLesson?.text, "2026-10-07")
        XCTAssertEqual(testee.subtitle, "group 2")

        // WHEN it was yesterday
        Clock.mockNow(.make(year: 2026, month: 10, day: 8))
        testee.didBecomeActive()
        // THEN
        XCTAssertEqual(testee.firstLesson, nil)
        XCTAssertEqual(testee.chosenDay.text, "2026-10-07")
    }

    func test_canChoose_whenTheOnlyMarkDidNotArrive_shouldShowTheWayBack() {
        mockList(section: "14", [.make(id: nil, studentID: "1", sectionID: "14")])
        mockDays(lessons: ["2026-10-04"])
        mock("/statuses", method: "POST", data: nil, code: 500)
        appear()
        testee.openExtraLesson(askedOn: testee.today)
        testee.rows[0].choose(.init(attendance: .absent))
        testee.sendWaitingMarks()
        drainMainQueue()

        // WHEN the page opens again, and the server knows nothing of the mark
        testee.viewDidDisappear()
        testee = .init(session: session, haptics: haptics)
        appear()
        // THEN
        XCTAssertEqual(testee.canChoose(testee.today), true)
        XCTAssertEqual(testee.offersExtraLesson, false)
    }

    func test_markRestAsPresent_whenItFailsOnAnEarlierDayAfterThePageIsClosed_shouldNameTheDay() {
        mockList(section: "14", day: "2026-10-04", listWithOneMark)
        mockDays(lessons: ["2026-10-04"])
        appear()
        let rest = mock("/statuses/mark_rest", method: "POST", data: nil, code: 500)
        rest.suspend()
        testee.markRestAsPresent()
        testee.viewDidDisappear()

        rest.resume()
        drainMainQueue()

        let day = AttendanceDay(year: 2026, month: 10, day: 4).longText
        XCTAssertEqual(linesOnOtherPages, ["Attendance, some class, \(day): the rest was not saved. Open Attendance again."])
    }

    func test_openExtraLesson_whenTheDayOfTheQuestionIsOver_shouldAskAgain() {
        mockDays(lessons: ["2026-10-04"])
        appear()
        let askedDay = testee.today

        // WHEN
        Clock.mockNow(testData.tomorrow)
        // THEN
        XCTAssertEqual(testee.openExtraLesson(askedOn: askedDay), false)
        XCTAssertEqual(testee.chosenDay.text, "2026-10-04")

        // WHEN
        XCTAssertEqual(testee.openExtraLesson(askedOn: testee.today), true)
        // THEN
        XCTAssertEqual(testee.chosenDay.text, "2026-10-06")
    }

    func test_sendWaitingMark_shouldSendTheDayOfTheList() {
        // The phone has come to another time zone since the list was loaded.
        let status = Status.make(id: nil, studentID: "2", date: testData.yesterday)
        let row = AttendanceRowViewModel(status: status, key: .init(studentID: "2", day: "2026-10-05"), session: session, haptics: haptics)
        var body: [String: Any]?
        api.mock(withData: request("/statuses", method: "POST")) { request in
            body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            return (nil, nil, nil)
        }

        row.choose(.init(attendance: .absent))
        row.sendWaitingMark()
        drainMainQueue()

        XCTAssertEqual(body?["class_date"] as? String, "2026-10-05")
    }

    func test_mark_whenItArrivesWhileTheDayOfAnotherGroupIsNotKnown_shouldNotOpenAList() {
        appear()
        let mark = mockAbsentMark {}
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))
        let marked = mockDays(group: "13", lessons: ["2026-10-04"])
        marked.suspend()
        testee.select(testee.groups[0])

        mark.resume()
        drainMainQueue()

        XCTAssertEqual(testee.state, .loading)
        XCTAssertEqual(testee.rows.count, 0)
    }

    // MARK: - Before the first lesson

    func test_viewDidAppear_beforeTheFirstLesson_shouldSayWhenItIs() {
        mockList(section: "14", day: "2026-10-04", listWithOneMark)
        mockDays(lessons: ["2026-10-18", "2026-10-11"], marked: ["2026-10-04"])

        // WHEN
        appear()
        // THEN
        XCTAssertEqual(testee.firstLesson?.text, "2026-10-11")
        // The page has its own button.
        XCTAssertEqual(testee.offersExtraLesson, false)
        // The students are there for "call home".
        XCTAssertEqual(testee.callHomeProblem, nil)
        XCTAssertEqual(testee.rows.count, 2)

        // WHEN the teacher chooses the old day with marks
        testee.select(testData.yesterday)
        // THEN
        XCTAssertEqual(testee.firstLesson, nil)
        XCTAssertEqual(testee.chosenDay, AttendanceDay(testData.yesterday, in: .current))
    }

    func test_didBecomeActive_onTheDayOfTheFirstLesson_shouldOpenIt() {
        mockDays(lessons: ["2026-10-06"])
        appear()
        XCTAssertEqual(testee.firstLesson?.text, "2026-10-06")

        Clock.mockNow(testData.tomorrow)
        testee.didBecomeActive()

        XCTAssertEqual(testee.firstLesson, nil)
        XCTAssertEqual(testee.chosenDay, AttendanceDay(testData.tomorrow, in: .current))
    }

    func test_viewDidAppear_whenTheFirstLessonWasMoved_shouldFollowIt() {
        mockDays(lessons: ["2026-10-11"])
        appear()

        // WHEN
        mockDays(lessons: ["2026-10-12"])
        testee.viewDidAppear()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.firstLesson?.text, "2026-10-12")

        // WHEN there is no answer
        mock("/sections/14/marked_days", data: nil, code: 500)
        testee.viewDidAppear()
        drainMainQueue()
        // THEN the page stays
        XCTAssertEqual(testee.firstLesson?.text, "2026-10-12")

        // WHEN
        mockDays(lessons: ["2026-10-05"])
        testee.viewDidAppear()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.firstLesson, nil)
        XCTAssertEqual(testee.isToday, true)
        XCTAssertEqual(testee.state, .data)
    }

    // MARK: - Extra lesson

    func test_offersExtraLesson_shouldBeOnlyWithoutALessonToday() {
        // WHEN
        mockDays(lessons: ["2026-10-04"])
        appear()
        // THEN
        XCTAssertEqual(testee.offersExtraLesson, true)

        // WHEN the group has no lessons in the calendar
        mockDays(lessons: [])
        refresh()
        // THEN
        XCTAssertEqual(testee.offersExtraLesson, false)

        // WHEN
        mockDays(lessons: ["2026-10-04", "2026-10-05"])
        refresh()
        // THEN
        XCTAssertEqual(testee.offersExtraLesson, false)
    }

    func test_openExtraLesson_whenNobodyIsMarked_shouldCountOnlyWhileThePageIsOpen() {
        mockList(section: "14", [.make(id: nil, studentID: "1")])
        mockDays(lessons: ["2026-10-04"])
        appear()

        // WHEN
        testee.openExtraLesson(askedOn: testee.today)
        // THEN
        XCTAssertEqual(testee.isToday, true)
        XCTAssertEqual(testee.state, .data)
        XCTAssertEqual(testee.offersExtraLesson, false)

        // WHEN the teacher goes to another day
        testee.select(testData.yesterday)
        // THEN
        XCTAssertEqual(testee.canChoose(testee.today), true)
        XCTAssertEqual(testee.offersExtraLesson, false)

        // WHEN the page opens again
        testee = .init(session: session, haptics: haptics)
        appear()
        // THEN
        XCTAssertEqual(testee.chosenDay, AttendanceDay(testData.yesterday, in: .current))
        XCTAssertEqual(testee.canChoose(testee.today), false)
        XCTAssertEqual(testee.offersExtraLesson, true)
    }

    func test_openExtraLesson_onTheNextDay_shouldCountOnlyWithMarks() {
        mockDays(lessons: ["2026-10-04"])

        // WHEN nobody was marked
        mockList(section: "14", [.make(id: nil, studentID: "1")])
        appear()
        testee.openExtraLesson(askedOn: testee.today)
        testee.select(testData.yesterday)
        Clock.mockNow(testData.tomorrow)
        // THEN
        XCTAssertEqual(testee.canChoose(.init(testData.today, in: .current)), false)
        XCTAssertEqual(testee.offersExtraLesson, true)

        // WHEN somebody was marked
        Clock.mockNow(testData.today)
        mockList(section: "14", listWithOneMark)
        testee = .init(session: session, haptics: haptics)
        appear()
        testee.openExtraLesson(askedOn: testee.today)
        testee.select(testData.yesterday)
        Clock.mockNow(testData.tomorrow)
        // THEN
        XCTAssertEqual(testee.canChoose(.init(testData.today, in: .current)), true)
    }

    func test_openExtraLesson_whenTheGroupChanges_shouldKeepToday() {
        mockDays(lessons: ["2026-10-04"])
        mockDays(group: "13", lessons: ["2026-10-04"])
        mockList(section: "13", [.make(id: nil, studentID: "3", student: .make(name: "name 3"))])
        appear()
        testee.openExtraLesson(askedOn: testee.today)

        // WHEN
        testee.select(testee.groups[0])
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.isToday, true)
        XCTAssertEqual(testee.rows.map(\.name), ["name 3"])

        // WHEN
        testee.select(testData.yesterday)
        // THEN there is a way back
        XCTAssertEqual(testee.canChoose(testee.today), true)
    }

    func test_openExtraLesson_beforeTheFirstLesson_shouldOpenToday() {
        mockDays(lessons: ["2026-10-11"])
        appear()

        testee.openExtraLesson(askedOn: testee.today)

        XCTAssertEqual(testee.firstLesson, nil)
        XCTAssertEqual(testee.isToday, true)
        XCTAssertEqual(testee.rows.count, 2)
    }

    // MARK: - One mark

    func test_tap_shouldWaitForTheServer() {
        appear()
        mock("/statuses", method: "POST", data: encoded(Status.make(id: "92", studentID: "2", attendance: .present)))
        let row = testee.rows[1]

        row.didTap()
        XCTAssertEqual(row.mark.attendance, .present)
        XCTAssertEqual(row.waiting?.attendance, .present)
        XCTAssertEqual(testee.markedCount, 1)

        row.timer?.fire()
        drainMainQueue()
        XCTAssertEqual(row.waiting, nil)
        XCTAssertEqual(row.saved.id, "92")
        XCTAssertEqual(testee.markedCount, 2)
        XCTAssertEqual(testee.hasUnmarked, false)
    }

    func test_choose_whenSavingFails_shouldKeepTheOldMarkAndSayIt() {
        appear()
        mock("/statuses/91", method: "PUT", data: nil, code: 500)
        let row = testee.rows[0]

        row.choose(.init(attendance: .absent))
        row.timer?.fire()
        drainMainQueue()

        XCTAssertEqual(row.mark.attendance, .present)
        XCTAssertEqual(row.hasFailed, true)

        row.didTap()
        XCTAssertEqual(row.hasFailed, false)
    }

    func test_choose_whenFirstMarkIsNotSaved_shouldShowTheEmptyCircle() {
        appear()
        mock("/statuses", method: "POST", data: nil, code: 500)
        let row = testee.rows[1]

        row.choose(.init(attendance: .absent))
        row.timer?.fire()
        drainMainQueue()

        XCTAssertEqual(row.hasFailed, true)
        XCTAssertEqual(row.waiting, nil)
        XCTAssertEqual(row.mark.attendance, nil)
        XCTAssertEqual(row.mark.icon, .emptyLine)
        XCTAssertEqual(row.mark.iconColor, .borderDark)
    }

    func test_choose_whenMarkIsTakenAway_shouldHaveNoMark() {
        appear()
        mock("/statuses/91", method: "DELETE", data: Data("{}".utf8))
        let row = testee.rows[0]

        row.choose(.init(attendance: nil))
        testee.sendWaitingMarks()
        drainMainQueue()

        XCTAssertEqual(row.saved.id, nil)
        XCTAssertEqual(testee.markedCount, 0)
    }

    // MARK: - The rest

    func test_markRestAsPresent_shouldSendWaitingMarksFirst() {
        appear()
        var calls: [String] = []
        let mark = encoded(Status.make(id: "92", studentID: "2", attendance: .absent))
        api.mock(withData: request("/statuses", method: "POST")) { _ in
            calls.append("mark")
            return (mark, nil, nil)
        }
        let list = encoded([
            Status.make(id: "91", studentID: "1", attendance: .present),
            Status.make(id: "92", studentID: "2", attendance: .absent)
        ])
        api.mock(withData: request("/statuses/mark_rest", method: "POST")) { _ in
            calls.append("rest")
            return (list, nil, nil)
        }

        testee.rows[1].choose(.init(attendance: .absent))
        testee.markRestAsPresent()
        drainMainQueue()

        XCTAssertEqual(calls, ["mark", "rest"])
        XCTAssertEqual(testee.rows.map(\.mark.attendance), [.present, .absent])
        XCTAssertEqual(testee.isMarkingRest, false)
        XCTAssertEqual(testee.snackBarViewModel.visibleSnack, "Attendance saved")
    }

    func test_markRestAsPresent_whenAMarkDidNotArrive_shouldNotRun() {
        appear()
        mock("/statuses", method: "POST", data: nil, code: 500)
        var didMarkRest = false
        api.mock(withData: request("/statuses/mark_rest", method: "POST")) { _ in
            didMarkRest = true
            return (nil, nil, nil)
        }

        testee.rows[1].choose(.init(attendance: .absent))
        testee.markRestAsPresent()
        drainMainQueue()

        XCTAssertEqual(didMarkRest, false)
        XCTAssertEqual(testee.problem, .unsavedMarks)
        XCTAssertEqual(testee.isMarkingRest, false)
    }

    func test_markRestAsPresent_whenItFails_shouldKeepTheMarksAndSayIt() {
        appear()
        mock("/statuses/mark_rest", method: "POST", data: nil, code: 500)

        testee.markRestAsPresent()
        drainMainQueue()

        XCTAssertEqual(testee.rows.map(\.mark.attendance), [.present, nil])
        XCTAssertEqual(testee.problem, .restNotSaved)
    }

    // MARK: - The rest, and marks from an earlier list

    func test_markRestAsPresent_whenAMarkOfAnEarlierListIsOnItsWay_shouldWaitForIt() {
        appear()
        var calls: [String] = []
        let mark = mockAbsentMark { calls.append("mark") }
        mockRest { calls.append("rest") }
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))

        // WHEN the teacher goes to another group and back before the mark arrives
        goToTheOtherGroupAndBack()
        // THEN the new list knows it
        XCTAssertEqual(testee.rows.map(\.mark.attendance), [.present, .absent])
        XCTAssertEqual(testee.rows[1].saved.attendance, nil)

        // WHEN
        testee.markRestAsPresent()
        drainMainQueue()
        // THEN
        XCTAssertEqual(calls, [])
        XCTAssertEqual(testee.isMarkingRest, true)

        // WHEN
        mark.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(calls, ["mark", "rest"])
        XCTAssertEqual(testee.rows.map(\.saved.attendance), [.present, .absent])
        XCTAssertEqual(testee.isMarkingRest, false)
    }

    func test_markRestAsPresent_whenAMarkOfAnEarlierListFails_shouldNotRun() {
        appear()
        var didMarkRest = false
        mockRest { didMarkRest = true }
        let mark = mock("/statuses", method: "POST", data: nil, code: 500)
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))
        goToTheOtherGroupAndBack()

        testee.markRestAsPresent()
        mark.resume()
        drainMainQueue()

        XCTAssertEqual(didMarkRest, false)
        XCTAssertEqual(testee.problem, .unsavedMarks)
        XCTAssertEqual(testee.isMarkingRest, false)
        XCTAssertEqual(testee.rows[1].hasFailed, true)
    }

    func test_markRestAsPresent_whenThePageWasClosedInTheMeantime_shouldWaitForItsMark() {
        appear()
        var calls: [String] = []
        let mark = mockAbsentMark { calls.append("mark") }
        mockRest { calls.append("rest") }
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))
        testee.sendWaitingMarks()

        // WHEN
        testee = .init(session: session, haptics: haptics)
        appear()
        testee.markRestAsPresent()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.rows.map(\.mark.attendance), [.present, .absent])
        XCTAssertEqual(calls, [])

        // WHEN
        mark.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(calls, ["mark", "rest"])
        XCTAssertEqual(testee.isMarkingRest, false)
    }

    func test_markRestAsPresent_whenAMarkFailedWhileThePageWasClosed_shouldNotRunUntilTheTeacherTriesAgain() {
        appear()
        var didMarkRest = false
        mockRest { didMarkRest = true }
        let mark = mock("/statuses", method: "POST", data: nil, code: 500)
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))
        testee.sendWaitingMarks()
        testee = nil
        mark.resume()
        drainMainQueue()

        // WHEN
        testee = .init(session: session, haptics: haptics)
        appear()
        testee.markRestAsPresent()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.rows[1].hasFailed, true)
        XCTAssertEqual(testee.problem, .unsavedMarks)
        XCTAssertEqual(didMarkRest, false)

        // WHEN
        mockAbsentMark {}
        testee.rows[1].choose(.init(attendance: .absent))
        testee.markRestAsPresent()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.rows[1].hasFailed, false)
        XCTAssertEqual(didMarkRest, true)
    }

    func test_markRestAsPresent_whenAMarkOfAnotherGroupFails_shouldRunForThisGroup() {
        mockList(section: "13", [.make(id: nil, studentID: "3", student: .make(name: "name 3"))])
        appear()
        let mark = mock("/statuses", method: "POST", data: nil, code: 500)
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))
        testee.select(testee.groups[0])
        drainMainQueue()
        var didMarkRest = false
        api.mock(withData: request("/statuses/mark_rest", method: "POST")) { [list = encoded([Status.make(id: "93", studentID: "3", attendance: .present)])] _ in
            didMarkRest = true
            return (list, nil, nil)
        }

        testee.markRestAsPresent()
        XCTAssertEqual(didMarkRest, false)
        mark.resume()
        drainMainQueue()

        XCTAssertEqual(didMarkRest, true)
        XCTAssertEqual(testee.problem, nil)
        XCTAssertEqual(testee.rows.map(\.saved.attendance), [.present])
    }

    func test_markOfAnEarlierList_whenItArrivesWhileTheNewListIsOnItsWay_shouldBeInTheList() {
        appear()
        let mark = mockAbsentMark {}
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))
        mockList(section: "13", [])
        testee.select(testee.groups[0])
        drainMainQueue()

        // WHEN the server has made the list before it has the mark
        let oldList = mockList(section: "14", [.make(id: "91", studentID: "1", attendance: .present), .make(id: nil, studentID: "2")])
        oldList.suspend()
        testee.select(testee.groups[1])
        drainMainQueue()
        mockList(section: "14", [.make(id: "91", studentID: "1", attendance: .present), .make(id: "92", studentID: "2", attendance: .absent)])
        mark.resume()
        drainMainQueue()
        oldList.resume()
        drainMainQueue()

        // THEN
        XCTAssertEqual(testee.state, .data)
        XCTAssertEqual(testee.rows.map(\.saved.attendance), [.present, .absent])
    }

    func test_mark_whenOnlyTheAnswerIsLost_shouldNotBeCalledUnsaved() {
        appear()
        mock("/statuses", method: "POST", data: nil, code: 500)
        mockList(section: "14", [.make(id: "91", studentID: "1", attendance: .present), .make(id: "92", studentID: "2", attendance: .absent)])

        testee.rows[1].choose(.init(attendance: .absent))
        testee.sendWaitingMarks()
        drainMainQueue()

        XCTAssertEqual(testee.rows[1].saved.attendance, .absent)
        XCTAssertEqual(testee.rows[1].hasFailed, false)
    }

    func test_viewDidAppear_whenThePageComesBack_shouldReadTheMarksAgain() {
        appear()
        mockList(section: "14", [.make(id: "91", studentID: "1", attendance: .present), .make(id: "92", studentID: "2", attendance: .absent)])

        testee.viewDidAppear()
        drainMainQueue()

        XCTAssertEqual(testee.rows.map(\.saved.attendance), [.present, .absent])
    }

    // MARK: - After a mark that was not saved

    func test_refresh_whenAMarkWasNotSaved_shouldStillKeepTheRestFromRunning() {
        appear()
        mock("/statuses", method: "POST", data: nil, code: 500)
        var didMarkRest = false
        mockRest { didMarkRest = true }
        testee.rows[1].choose(.init(attendance: .absent))
        testee.sendWaitingMarks()
        drainMainQueue()

        // WHEN
        refresh()
        // THEN
        XCTAssertEqual(testee.rows[1].hasFailed, true)

        // WHEN
        testee.markRestAsPresent()
        drainMainQueue()
        // THEN
        XCTAssertEqual(didMarkRest, false)
        XCTAssertEqual(testee.problem, .unsavedMarks)

        // WHEN the list is asked again
        refresh()
        // THEN
        XCTAssertEqual(testee.problem, .unsavedMarks)

        // WHEN it shows that the mark did arrive
        mockListWithBothMarks()
        refresh()
        // THEN
        XCTAssertEqual(testee.rows[1].hasFailed, false)
        XCTAssertEqual(testee.problem, nil)
    }

    func test_refresh_whenAMarkFailsInTheMeantime_shouldStillKeepTheRestFromRunning() {
        appear()
        var didMarkRest = false
        mockRest { didMarkRest = true }
        let mark = mock("/statuses", method: "POST", data: nil, code: 500)
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))
        testee.sendWaitingMarks()
        let list = mockList(section: "14", listWithOneMark)
        list.suspend()
        testee.refresh {}
        testee.markRestAsPresent()

        // WHEN the mark fails first, and the list comes then
        mark.resume()
        drainMainQueue()
        list.resume()
        drainMainQueue()
        testee.markRestAsPresent()
        drainMainQueue()

        // THEN
        XCTAssertEqual(testee.rows[1].hasFailed, true)
        XCTAssertEqual(testee.problem, .unsavedMarks)
        XCTAssertEqual(didMarkRest, false)
    }

    func test_refresh_whenTheRestWasNotSaved_shouldTakeTheLineAway() {
        appear()
        mock("/statuses/mark_rest", method: "POST", data: nil, code: 500)
        testee.markRestAsPresent()
        drainMainQueue()
        XCTAssertEqual(testee.problem, .restNotSaved)

        refresh()

        XCTAssertEqual(testee.problem, nil)
    }

    func test_choose_afterALostAnswer_shouldAlsoSendTheMarkThatWasThereBefore() {
        appear()
        mock("/statuses/91", method: "PUT", data: nil, code: 500)
        testee.rows[0].choose(.init(attendance: .absent))
        testee.sendWaitingMarks()
        drainMainQueue()
        var sendCount = 0
        let mark = encoded(Status.make(id: "91", studentID: "1", attendance: .present))
        api.mock(withData: request("/statuses/91", method: "PUT")) { _ in
            sendCount += 1
            return (mark, nil, nil)
        }

        // WHEN
        testee.rows[0].choose(.init(attendance: .present))
        testee.sendWaitingMarks()
        drainMainQueue()
        // THEN
        XCTAssertEqual(sendCount, 1)

        // WHEN the server has answered, and the same mark is chosen again
        testee.rows[0].choose(.init(attendance: .present))
        testee.sendWaitingMarks()
        drainMainQueue()
        // THEN
        XCTAssertEqual(sendCount, 1)
    }

    func test_choose_afterALostAnswer_shouldTakeAwayTheMarkThatNobodyKnows() {
        let day = testData.today
        mockList(section: "14", [.make(id: nil, studentID: "2", sectionID: "14", date: day)])
        appear()
        mock("/statuses", method: "POST", data: nil, code: 500)
        testee.rows[0].choose(.init(attendance: .absent))
        testee.sendWaitingMarks()
        drainMainQueue()
        mockList(section: "14", [.make(id: "92", studentID: "2", sectionID: "14", date: day, attendance: .absent)])
        var deleteCount = 0
        api.mock(withData: request("/statuses/92", method: "DELETE")) { _ in
            deleteCount += 1
            return (Data("{}".utf8), nil, nil)
        }

        testee.rows[0].choose(.init(attendance: nil))
        testee.sendWaitingMarks()
        drainMainQueue()

        XCTAssertEqual(deleteCount, 1)
        XCTAssertEqual(testee.rows[0].saved.attendance, nil)
        XCTAssertEqual(testee.rows[0].hasFailed, false)
    }

    func test_choose_afterALostAnswer_shouldNotTakeAwayTheMarkOfAnotherTeacher() {
        let day = testData.today
        mockList(section: "14", [.make(id: nil, studentID: "2", sectionID: "14", date: day)])
        appear()
        mock("/statuses", method: "POST", data: nil, code: 500)
        testee.rows[0].choose(.init(attendance: .absent))
        testee.sendWaitingMarks()
        drainMainQueue()
        mockList(section: "14", [.make(id: "92", studentID: "2", sectionID: "14", date: day, attendance: .late)])
        var deleteCount = 0
        api.mock(withData: request("/statuses/92", method: "DELETE")) { _ in
            deleteCount += 1
            return (Data("{}".utf8), nil, nil)
        }

        testee.rows[0].choose(.init(attendance: nil))
        testee.sendWaitingMarks()
        drainMainQueue()

        XCTAssertEqual(deleteCount, 0)
        XCTAssertEqual(testee.rows[0].mark.attendance, .late)
        XCTAssertEqual(testee.rows[0].saved.id, "92")
    }

    func test_lostMark_whenAListShowsIt_shouldBeForgotten() {
        appear()
        let key = AttendanceMarkKey(studentID: "2", day: "2026-10-05")
        mock("/statuses", method: "POST", data: nil, code: 500)
        testee.rows[1].choose(.init(attendance: .absent))
        testee.sendWaitingMarks()
        drainMainQueue()
        XCTAssertEqual(session.lostMarks[key], [.init(attendance: .absent)])

        // WHEN the list has another mark
        mockList(section: "14", [.make(id: "91", studentID: "1", attendance: .present), .make(id: "92", studentID: "2", attendance: .late)])
        refresh()
        // THEN the lost one can still come
        XCTAssertEqual(session.lostMarks[key], [.init(attendance: .absent)])

        // WHEN
        mockList(section: "14", [.make(id: "91", studentID: "1", attendance: .present), .make(id: "92", studentID: "2", attendance: .absent)])
        refresh()
        // THEN
        XCTAssertEqual(session.lostMarks[key], nil)
        XCTAssertEqual(testee.rows[1].saved.id, "92")
    }

    func test_lostMark_whenAListComesWhileANewerChoiceWaits_shouldStillBeKnown() {
        let day = testData.today
        mockList(section: "14", [.make(id: nil, studentID: "2", sectionID: "14", date: day)])
        appear()
        mock("/statuses", method: "POST", data: nil, code: 500)
        testee.rows[0].choose(.init(attendance: .absent))
        testee.sendWaitingMarks()
        drainMainQueue()
        var deleteCount = 0
        api.mock(withData: request("/statuses/92", method: "DELETE")) { _ in
            deleteCount += 1
            return (Data("{}".utf8), nil, nil)
        }

        // WHEN the row does not take the mark of the list, because the teacher has just taken it away
        testee.rows[0].choose(.init(attendance: nil))
        mockList(section: "14", [.make(id: "92", studentID: "2", sectionID: "14", date: day, attendance: .absent)])
        refresh()
        testee.sendWaitingMarks()
        drainMainQueue()

        // THEN
        XCTAssertEqual(deleteCount, 1)
        XCTAssertEqual(testee.rows[0].saved.attendance, nil)
    }

    // MARK: - After the page is closed

    func test_markRestAsPresent_whenThePageIsClosed_shouldGoOnToTheEnd() {
        appear()
        var calls: [String] = []
        let mark = mockAbsentMark { calls.append("mark") }
        mockRest { calls.append("rest") }
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))
        testee.markRestAsPresent()

        // WHEN
        testee.viewDidDisappear()
        testee = nil
        // THEN a teacher who opens the class again sees the page that is at work
        XCTAssertEqual(AttendanceViewModel.page(of: session).isMarkingRest, true)

        // WHEN
        mark.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(calls, ["mark", "rest"])
        XCTAssertEqual(linesOnOtherPages, [])
        XCTAssertEqual(session.pagesAtWork.count, 0)
        XCTAssertEqual(AttendanceViewModel.page(of: session).isMarkingRest, false)
    }

    func test_markRestAsPresent_whenItFailsAfterThePageIsClosed_shouldSayItWhereTheTeacherIs() {
        appear()
        let rest = mock("/statuses/mark_rest", method: "POST", data: nil, code: 500)
        rest.suspend()
        testee.markRestAsPresent()
        drainMainQueue()

        testee.viewDidDisappear()
        testee = nil
        rest.resume()
        drainMainQueue()

        XCTAssertEqual(linesOnOtherPages, ["Attendance, some class: the rest was not saved. Open Attendance again."])
        XCTAssertEqual(session.pagesAtWork.count, 0)
        XCTAssertEqual(haptics.calls, [])
    }

    func test_mark_whenItFailsAfterThePageIsClosed_shouldSayItWhereTheTeacherIs() {
        appear()
        var didMarkRest = false
        mockRest { didMarkRest = true }
        let mark = mock("/statuses", method: "POST", data: nil, code: 500)
        mark.suspend()

        // WHEN only the mark is on its way
        testee.rows[1].choose(.init(attendance: .absent))
        testee.viewDidDisappear()
        testee = nil
        mark.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(linesOnOtherPages, ["Attendance, some class: the mark for name 2 was not saved."])

        // WHEN the rest waits for it
        linesOnOtherPages = []
        testee = .init(session: session, haptics: haptics)
        appear()
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))
        testee.markRestAsPresent()
        testee.viewDidDisappear()
        testee = nil
        mark.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(linesOnOtherPages, [
            "Attendance, some class: the mark for name 2 was not saved.",
            "Attendance, some class: some marks were not saved. Open Attendance again."
        ])
        XCTAssertEqual(didMarkRest, false)
        XCTAssertEqual(session.pagesAtWork.count, 0)
    }

    func test_mark_whenItFailsWhileThePageIsOpen_shouldBeSaidOnThatPage() {
        appear()
        let mark = mock("/statuses", method: "POST", data: nil, code: 500)
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))
        mockList(section: "13", [])
        testee.select(testee.groups[0])
        mark.resume()
        drainMainQueue()

        XCTAssertEqual(testee.snackBarViewModel.visibleSnack, "The mark for name 2 was not saved.")
        XCTAssertEqual(linesOnOtherPages, [])
    }

    func test_mark_whenItFailsUnderTheSheet_shouldBeSaidAboveIt() {
        appear()
        let mark = mock("/statuses", method: "POST", data: nil, code: 500)
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))
        mockList(section: "13", [])
        testee.select(testee.groups[0])

        testee.isUnderSheet = true
        mark.resume()
        drainMainQueue()

        XCTAssertEqual(testee.snackBarViewModel.visibleSnack, nil)
        XCTAssertEqual(linesOnOtherPages, ["Attendance, some class: the mark for name 2 was not saved."])
    }

    func test_mark_whenItFailsAfterAnotherPersonCame_shouldNotTellThemTheName() {
        appear()
        let mark = mock("/statuses", method: "POST", data: nil, code: 500)
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))
        testee.viewDidDisappear()
        testee = nil

        environment.currentSession = .make(userID: "some other id")
        mark.resume()
        drainMainQueue()

        XCTAssertEqual(session.hasUnsavedMark(.init(studentID: "2", day: "2026-10-05")), true)
        XCTAssertEqual(linesOnOtherPages, [])
    }

    func test_unsavedMark_whenThePageIsClosed_shouldCountBeforeAnotherPersonComes() {
        environment.keptForPerson["some name"] = session
        appear()
        mock("/statuses", method: "POST", data: nil, code: 500)
        testee.rows[1].choose(.init(attendance: .absent))
        testee.viewDidDisappear()
        drainMainQueue()
        testee = nil
        // THEN
        XCTAssertEqual(UnsentPages.loss(env: environment), .unknown)

        // WHEN the teacher marks the student again, and that arrives
        mockAbsentMark {}
        testee = .init(session: session, haptics: haptics)
        appear()
        testee.rows[1].choose(.init(attendance: .absent))
        testee.sendWaitingMarks()
        drainMainQueue()
        // THEN
        XCTAssertEqual(UnsentPages.loss(env: environment), .nothing)
    }

    /// It was so before the session knew the marks on their way. The test keeps it: a change of person does not stop a mark.
    func test_mark_whenAnotherPersonComesInTheMeantime_shouldStillArrive() {
        appear()
        var didArrive = false
        let mark = mockAbsentMark { didArrive = true }
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))
        testee.sendWaitingMarks()

        environment.currentSession = .make(userID: "some other id")
        testee = nil
        mark.resume()
        drainMainQueue()

        XCTAssertEqual(didArrive, true)
        XCTAssertEqual(session.hasUnsavedMark(.init(studentID: "2", day: "2026-10-05")), false)
        XCTAssertEqual(session.rowsOnTheirWay(onDay: "2026-10-05").count, 0)
    }

    // MARK: - Two pages of one class

    func test_viewDidAppear_whenTheUpperPageHasAMarkOnItsWay_shouldShowItAtOnce() {
        appear()
        let lower: AttendanceViewModel = testee
        testee = .init(session: session, haptics: haptics)
        appear()
        let mark = mockAbsentMark {}
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))
        testee.viewDidDisappear()
        let list = mockList(section: "14", listWithOneMark)
        list.suspend()

        // WHEN
        lower.viewDidAppear()
        // THEN
        XCTAssertEqual(lower.rows.map(\.mark.attendance), [.present, .absent])
        XCTAssertEqual(lower.rows[1] === testee.rows[1], true)

        mockListWithBothMarks()
        mark.resume()
        list.resume()
        drainMainQueue()
        XCTAssertEqual(lower.rows.map(\.saved.attendance), [.present, .absent])
    }

    func test_mark_whenItArrivesFromAnotherPage_shouldComeIntoTheListHere() {
        appear()
        let lower: AttendanceViewModel = testee
        testee = .init(session: session, haptics: haptics)
        appear()
        mockAbsentMark {}
        mockListWithBothMarks()

        testee.rows[1].choose(.init(attendance: .absent))
        testee.sendWaitingMarks()
        drainMainQueue()

        XCTAssertEqual(lower.rows.map(\.saved.attendance), [.present, .absent])
    }

    func test_markRestAsPresent_whenAnotherPageIsOnTheScreen_shouldComeIntoTheListThere() {
        appear()
        let lower: AttendanceViewModel = testee
        testee = .init(session: session, haptics: haptics)
        appear()
        let rest = mockRest {}
        rest.suspend()
        testee.markRestAsPresent()
        drainMainQueue()
        testee.viewDidDisappear()
        lower.viewDidAppear()
        drainMainQueue()
        XCTAssertEqual(lower.rows.map(\.saved.attendance), [.present, nil])

        mockListWithBothMarks()
        rest.resume()
        drainMainQueue()

        XCTAssertEqual(lower.rows.map(\.saved.attendance), [.present, .absent])
    }

    func test_list_whenAMarkIsSavedWhileItIsRead_shouldBeReadAgain() {
        appear()
        mock("/statuses/91", method: "PUT", data: encoded(Status.make(id: "91", studentID: "1", attendance: .late)))
        let oldList = mockList(section: "14", listWithOneMark)
        oldList.suspend()
        testee.viewDidAppear()

        // WHEN the server also has a mark of another phone
        mockList(section: "14", [.make(id: "91", studentID: "1", attendance: .late), .make(id: "92", studentID: "2", attendance: .absent)])
        testee.rows[0].choose(.init(attendance: .late))
        testee.sendWaitingMarks()
        drainMainQueue()
        oldList.resume()
        drainMainQueue()

        // THEN
        XCTAssertEqual(testee.rows.map(\.saved.attendance), [.late, .absent])
    }

    // MARK: - The rest, and another day or group

    func test_selectDate_whenAMarkIsOnItsWay_shouldShowItAgainOnTheFirstDay() {
        appear()
        var calls: [String] = []
        let mark = mockAbsentMark { calls.append("mark") }
        mockRest { calls.append("rest") }
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))
        mockList(section: "14", day: "2026-10-04", [.make(id: "95", studentID: "2", attendance: .late)])

        // WHEN
        testee.select(testData.yesterday)
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.rows.map(\.mark.attendance), [.late])

        // WHEN
        testee.select(testData.today)
        drainMainQueue()
        testee.markRestAsPresent()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.rows.map(\.mark.attendance), [.present, .absent])
        XCTAssertEqual(calls, [])

        // WHEN
        mark.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(calls, ["mark", "rest"])
        XCTAssertEqual(testee.rows.map(\.saved.attendance), [.present, .absent])
    }

    func test_markRestAsPresent_whenTheGroupIsGoneBeforeItGoesOut_shouldSayIt() {
        appear()
        let groups = mock("/courses/42/sections", data: Data("[{\"id\": \"13\", \"name\": \"group 1\"}]".utf8))
        groups.suspend()
        mockList(section: "13", [])
        testee = .init(session: session, haptics: haptics)
        appear()
        var didMarkRest = false
        mockRest { didMarkRest = true }
        let mark = mockAbsentMark {}
        mark.suspend()
        testee.rows[1].choose(.init(attendance: .absent))
        testee.markRestAsPresent()

        // WHEN
        groups.resume()
        drainMainQueue()
        // THEN
        let line = "Attendance, some class: the rest was not saved. Open Attendance again."
        XCTAssertEqual(testee.snackBarViewModel.visibleSnack, line)
        XCTAssertEqual(testee.isMarkingRest, false)
        XCTAssertEqual(linesOnOtherPages, [])

        // WHEN
        mark.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(didMarkRest, false)
    }

    func test_markRestAsPresent_whenAllGroupsAreGoneInTheMeantime_shouldNotKeepThePageBusy() {
        appear()
        let groups = mock("/courses/42/sections", data: Data("[]".utf8))
        groups.suspend()
        testee = .init(session: session, haptics: haptics)
        appear()
        let rest = mockRest {}
        rest.suspend()
        testee.markRestAsPresent()
        drainMainQueue()

        // WHEN
        groups.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.state, .refused)
        XCTAssertEqual(testee.isMarkingRest, false)

        // WHEN
        rest.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.state, .refused)
        XCTAssertEqual(testee.rows.count, 0)
        XCTAssertEqual(session.pagesAtWork.count, 0)
    }

    func test_select_whenTheRestIsOnItsWay_shouldKeepTheDayAndTheGroup() {
        appear()
        let rest = mockRest {}
        rest.suspend()
        testee.markRestAsPresent()
        drainMainQueue()

        // WHEN the calendar and the menu were open already
        testee.select(testData.yesterday)
        testee.select(testee.groups[0])
        // THEN
        XCTAssertEqual(testee.chosenDay, AttendanceDay(testData.today, in: .current))
        XCTAssertEqual(testee.group?.id, "14")

        // WHEN
        rest.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.isMarkingRest, false)
        XCTAssertEqual(testee.rows.map(\.name), ["name 1", "name 2"])

        // WHEN
        mockList(section: "14", day: "2026-10-04", [.make(id: "95", studentID: "1", attendance: .late)])
        testee.select(testData.yesterday)
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.rows.map(\.mark.attendance), [.late])
    }

    func test_markRestAsPresent_whenTheGroupIsGoneInTheMeantime_shouldNotFillTheNewList() {
        appear()
        let groups = mock("/courses/42/sections", data: Data("[{\"id\": \"13\", \"name\": \"group 1\"}]".utf8))
        groups.suspend()
        mockList(section: "13", [.make(id: nil, studentID: "3", student: .make(name: "name 3"))])
        testee = .init(session: session, haptics: haptics)
        appear()
        let rest = mockRest {}
        rest.suspend()
        testee.markRestAsPresent()
        drainMainQueue()

        // WHEN
        groups.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.group?.id, "13")
        XCTAssertEqual(testee.isMarkingRest, false)

        // WHEN
        rest.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.rows.map(\.name), ["name 3"])
        XCTAssertEqual(testee.isMarkingRest, false)
    }

    /// The server gets "absent" for the second student.
    @discardableResult
    private func mockAbsentMark(didArrive: @escaping () -> Void) -> APIMock {
        let mark = encoded(Status.make(id: "92", studentID: "2", attendance: .absent))
        return api.mock(withData: request("/statuses", method: "POST")) { _ in
            didArrive()
            return (mark, nil, nil)
        }
    }

    /// The server keeps the mark of the second student.
    @discardableResult
    private func mockRest(didRun: @escaping () -> Void) -> APIMock {
        let list = encoded([
            Status.make(id: "91", studentID: "1", student: .make(name: "name 1"), attendance: .present),
            Status.make(id: "92", studentID: "2", student: .make(name: "name 2"), attendance: .absent)
        ])
        return api.mock(withData: request("/statuses/mark_rest", method: "POST")) { _ in
            didRun()
            return (list, nil, nil)
        }
    }

    private var listWithOneMark: [Status] {
        [
            .make(id: "91", studentID: "1", student: .make(name: "name 1"), attendance: .present),
            .make(id: nil, studentID: "2", student: .make(name: "name 2"))
        ]
    }

    private func mockListWithBothMarks() {
        mockList(section: "14", [
            .make(id: "91", studentID: "1", student: .make(name: "name 1"), attendance: .present),
            .make(id: "92", studentID: "2", student: .make(name: "name 2"), attendance: .absent)
        ])
    }

    private func refresh() {
        let completed = expectation(description: "completed")
        testee.refresh { completed.fulfill() }
        wait(for: [completed], timeout: 1)
        drainMainQueue()
    }

    private func goToTheOtherGroupAndBack() {
        mockList(section: "13", [.make(id: nil, studentID: "3", student: .make(name: "name 3"))])
        testee.select(testee.groups[0])
        drainMainQueue()
        testee.select(testee.groups[1])
        drainMainQueue()
    }

    // MARK: - Haptics

    func test_haptics_whenListsCome_shouldOnlyPrepare() {
        appear()
        XCTAssertEqual(haptics.prepareCount, 1)

        // WHEN a newer answer has other marks
        mockList(section: "14", [.make(id: "91", studentID: "1", attendance: .absent), .make(id: "92", studentID: "2", attendance: .late)])
        let completed = expectation(description: "completed")
        testee.refresh { completed.fulfill() }
        wait(for: [completed], timeout: 1)
        // THEN
        XCTAssertEqual(testee.rows.map(\.mark.attendance), [.absent, .late])
        XCTAssertEqual(haptics.calls, [])
    }

    func test_haptics_whenTeacherTapsFast_shouldGiveOneForEachNewMark() {
        appear()
        let row = testee.rows[1]

        for _ in 1...4 { row.didTap() }

        XCTAssertEqual(haptics.calls, [.mark(.present), .mark(.absent), .mark(.late), .mark(nil)])
    }

    func test_haptics_whenTeacherChoosesAfterASwipe_shouldBeTheSameAndNotWaitForTheServer() {
        appear()
        let answer = mock("/statuses/91", method: "PUT", data: encoded(Status.make(id: "91", studentID: "1", attendance: .late)))
        answer.suspend()

        testee.rows[0].choose(.init(attendance: .late))
        XCTAssertEqual(haptics.calls, [.mark(.late)])

        // WHEN the same mark is chosen again, and the server has it
        testee.rows[0].choose(.init(attendance: .late))
        testee.sendWaitingMarks()
        answer.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.rows[0].saved.attendance, .late)
        XCTAssertEqual(haptics.calls, [.mark(.late)])
    }

    func test_haptics_whenMarkIsNotSaved_shouldSayItWhenTheRowGoesBack() {
        appear()
        mock("/statuses/91", method: "PUT", data: nil, code: 500)

        testee.rows[0].choose(.init(attendance: .absent))
        XCTAssertEqual(haptics.calls, [.mark(.absent)])

        testee.sendWaitingMarks()
        drainMainQueue()
        XCTAssertEqual(testee.rows[0].hasFailed, true)
        XCTAssertEqual(haptics.calls, [.mark(.absent), .notSaved])
    }

    func test_haptics_whenTheRestIsMarked_shouldBeOneSuccessAfterTheAnswer() {
        appear()
        let answer = mock("/statuses/mark_rest", method: "POST", data: encoded([
            Status.make(id: "91", studentID: "1", attendance: .present),
            Status.make(id: "92", studentID: "2", attendance: .present)
        ]))
        answer.suspend()

        testee.markRestAsPresent()
        drainMainQueue()
        XCTAssertEqual(haptics.calls, [])

        answer.resume()
        drainMainQueue()
        XCTAssertEqual(testee.rows.map(\.mark.attendance), [.present, .present])
        XCTAssertEqual(haptics.calls, [.restSaved])
    }

    func test_haptics_whenTheRestIsNotSaved_shouldBeOneErrorAfterTheAnswer() {
        appear()
        let answer = mock("/statuses/mark_rest", method: "POST", data: nil, code: 500)
        answer.suspend()

        testee.markRestAsPresent()
        drainMainQueue()
        XCTAssertEqual(haptics.calls, [])

        answer.resume()
        drainMainQueue()
        XCTAssertEqual(testee.problem, .restNotSaved)
        XCTAssertEqual(haptics.calls, [.notSaved])
    }

    func test_didTouch_shouldPrepareTheHaptics() {
        appear()

        testee.rows[0].didTouch()

        XCTAssertEqual(haptics.prepareCount, 2)
        XCTAssertEqual(haptics.calls, [])
    }

    // MARK: - The line under the name

    func test_stateText_shouldNameTheMarkAtOnce() {
        appear()
        let row = testee.rows[1]
        XCTAssertEqual(row.stateText, "Unmarked")
        XCTAssertEqual(row.stateColor, .textDark)

        for attendance in [Attendance.present, .absent, .late] {
            row.didTap()
            XCTAssertNotNil(row.waiting)
            XCTAssertEqual(row.stateText, attendance.label)
            XCTAssertEqual(row.stateColor, attendance.textColor)
        }
    }

    func test_stateText_whenMarkIsNotSaved_shouldSayThatInstead() {
        appear()
        mock("/statuses/91", method: "PUT", data: nil, code: 500)
        let row = testee.rows[0]

        row.choose(.init(attendance: .late))
        testee.sendWaitingMarks()
        drainMainQueue()
        XCTAssertEqual(row.stateText, "Not saved")
        XCTAssertEqual(row.stateColor, .textDanger)

        // WHEN the teacher tries again
        row.choose(.init(attendance: .late))
        // THEN
        XCTAssertEqual(row.stateText, "Late")
    }

    // MARK: - Errors that the teacher sees

    func test_telemetry_whenTheListDoesNotCome() {
        // WHEN the server has a fault
        mock("/courses/42/sections", data: nil, code: 500)
        appear()
        // THEN
        XCTAssertEqual(receiver.errors.map(\.name), ["screen.failed"])
        assertLastError(step: "attendance list", code: "HTTP 500", source: "AttendanceViewModel")

        // WHEN the teacher has no right
        mock("/courses/42/sections", data: Data("{}".utf8), code: 403)
        testee.retry()
        drainMainQueue()
        // THEN
        XCTAssertEqual(receiver.errors.count, 2)
        assertLastError(step: "attendance right", code: "HTTP 403", source: "AttendanceViewModel")
    }

    func test_telemetry_whenTheToolDoesNotOpen_shouldReportTheStepWithoutTheRequest() {
        session.finishOpening(.failure(.failed))
        api.mock(GetCourseNavigationToolsRequest(courseContextsCodes: ["course_42"]), value: [])

        testee.viewDidAppear()
        waitUntil(5, shouldFail: true) { testee.state == .failed }

        XCTAssertEqual(receiver.errors.count, 1)
        let fields = receiver.errors.last?.fields ?? [:]
        XCTAssertEqual(fields["step"]?.hasPrefix("attendance "), true)
        XCTAssertNotEqual(fields["step"], "attendance list")
        XCTAssertEqual(fields["request"], nil)
        XCTAssertEqual(fields["method"], nil)
    }

    func test_telemetry_whenAMarkIsNotSaved_shouldReportItOnce() {
        appear()
        mock("/statuses/91", method: "PUT", data: nil, code: 500)

        testee.rows[0].choose(.init(attendance: .absent))
        testee.sendWaitingMarks()
        drainMainQueue()

        XCTAssertEqual(receiver.errors.map { $0.fields["step"] }, ["attendance mark"])
        assertLastError(step: "attendance mark", code: "HTTP 500", source: "AttendanceRowViewModel")
    }

    func test_telemetry_whenTheRestIsNotSaved_shouldReportItOnce() {
        appear()
        mock("/statuses/mark_rest", method: "POST", data: nil, code: 500)

        testee.markRestAsPresent()
        drainMainQueue()

        XCTAssertEqual(receiver.errors.map { $0.fields["step"] }, ["attendance rest"])
        assertLastError(step: "attendance rest", code: "HTTP 500", source: "AttendanceViewModel")
    }

    // MARK: - Private helpers

    /// The report has the place and the code, and nothing about a student, a mark or the server.
    private func assertLastError(step: String, code: String, source: String, file: StaticString = #filePath, line: UInt = #line) {
        let fields = receiver.errors.last?.fields ?? [:]
        XCTAssertEqual(fields["step"], step, file: file, line: line)
        XCTAssertEqual(fields["code"], code, file: file, line: line)
        XCTAssertEqual(fields["source"], source, file: file, line: line)
        let known: Set = ["step", "code", "source", "reason", "method", "request", "status", "screen", "role"]
        XCTAssertEqual(Set(fields.keys).subtracting(known), [], file: file, line: line)
        for secret in ["name 1", "name 2", "absent", "some.domain.com", "91", "2026"] {
            XCTAssertEqual(fields.values.contains { $0.contains(secret) }, false, secret, file: file, line: line)
        }
    }

    private func appear() {
        testee.viewDidAppear()
        waitUntil(5, shouldFail: true) { testee.state != .loading }
        drainMainQueue()
    }

    /// - returns: The answer about the days with marks.
    @discardableResult
    private func mockDays(group: String = "14", lessons days: [String], marked: [String] = []) -> APIMock {
        api.mock(GetCourseRequest(courseID: "42", include: []), value: .make(id: "42", time_zone: "Europe/Stockholm"))
        lessons[group] = days.map {
            APICalendarEvent.make(start_at: ISO8601DateFormatter().date(from: "\($0)T10:00:00Z"), context_code: "course_section_\(group)")
        }
        // As the page asks. Then the test does not depend on the way in which the period is written.
        api.mock(GetCalendarEventsRequest(
            contexts: [.course("42")],
            startDate: Clock.now.addYears(-1),
            endDate: Clock.now.addYears(1)
        ), value: lessons.values.flatMap { $0 })
        return mock("/sections/\(group)/marked_days", data: try? JSONEncoder().encode(marked))
    }

    private func listPath(section: String, day: String = "2026-10-05") -> String {
        "/statuses?section_id=\(section)&class_date=\(day)"
    }

    @discardableResult
    private func mockList(section: String, day: String = "2026-10-05", _ statuses: [Status]) -> APIMock {
        mock(listPath(section: section, day: day), data: encoded(statuses))
    }

    private func request(_ path: String, method: String = "GET") -> URLRequest {
        var request = URLRequest(url: URL(string: path, relativeTo: session.baseURL)!)
        request.httpMethod = method
        return request
    }

    @discardableResult
    private func mock(_ path: String, method: String = "GET", data: Data?, code: Int = 200) -> APIMock {
        let request = request(path, method: method)
        return api.mock(request, data: data, response: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil))
    }

    private func encoded<T: Encodable>(_ value: T) -> Data? {
        try? session.encoder.encode(value)
    }
}

private final class AttendanceHapticsMock: AttendanceHaptics {
    enum Call: Equatable {
        case mark(Attendance?)
        case notSaved
        case restSaved
    }

    var prepareCount = 0
    var calls: [Call] = []

    func prepare() { prepareCount += 1 }
    func markDidChange(to mark: AttendanceMark) { calls.append(.mark(mark.attendance)) }
    func savingDidFail() { calls.append(.notSaved) }
    func restWasSaved() { calls.append(.restSaved) }
}

final class TelemetryReceiverMock: TelemetryReceiver {
    var errors: [(name: String, fields: [String: String])] = []
    var logs: [(name: String, fields: [String: String])] = []

    func seen(_ place: String, _ fields: [String: String]) {
        errors.append((place, fields))
    }

    func log(_ name: String, _ fields: [String: String]) {
        logs.append((name, fields))
    }

    func metric(_ name: String, number: Double?, _ fields: [String: String]) {}
}
