//
// This file is part of Canvas.
// Copyright (C) 2017-present  Instructure, Inc.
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
import UIKit

/// There is one mark for each student of a class and day, whatever group the teacher looks at.
struct AttendanceMarkKey: Hashable {
    let studentID: String
    /// As the server writes it, for example 2026-10-05.
    let day: String
}

enum RollCallError: Error, Equatable {
    /// The teacher has no right to mark this group. Asking again does not help.
    case refused
    /// Another phone cleared this mark a moment ago.
    case gone
    /// The tool did not open, or the server did not answer as expected.
    case failed
}

/// What did not arrive, and the line about it.
enum AttendanceProblem: Equatable {
    /// Some marks did not reach the server, so it is not known who the rest are.
    case unsavedMarks
    case restNotSaved
    /// The teacher does not see the row, so the line has the name.
    case markNotSaved(student: String)

    /// For the page of the class.
    var line: String {
        switch self {
        case .unsavedMarks: String(localized: "Some marks were not saved. Tap them again.", bundle: .teacher)
        case .restNotSaved: String(localized: "Could not save. Try again.", bundle: .teacher)
        case .markNotSaved(let student): String(localized: "The mark for \(student) was not saved.", bundle: .teacher)
        }
    }

    /// For another page. There, a teacher who has just sent a message would think that the short line is about the message.
    func line(about place: String) -> String {
        switch self {
        case .unsavedMarks: String(localized: "\(place): some marks were not saved. Open Attendance again.", bundle: .teacher)
        case .restNotSaved: String(localized: "\(place): the rest was not saved. Open Attendance again.", bundle: .teacher)
        case .markNotSaved(let student): String(localized: "\(place): the mark for \(student) was not saved.", bundle: .teacher)
        }
    }
}

/// The way to the attendance server. Canvas opens the tool for this person, and the login of the tool is then used for the requests.
///
/// The session opens at the first request, and once again when the server has forgotten it. All answers come on the main thread.
final class RollCallSession {
    enum State {
        case closed
        /// The API has its own cookies, as a browser would have.
        case opening(API)
        case active(API)
    }

    private(set) var state = State.closed

    let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .formatted(Status.dateFormatter)
        return decoder
    }()

    let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .formatted(Status.dateFormatter)
        return encoder
    }()

    /// Comes from the tool in Canvas. So the app does not need to know the address of the server.
    var baseURL: URL?
    /// The answer of `fetchGroups`, for the next time that the teacher opens the screen.
    private(set) var knownGroups: [AttendanceGroup]?
    let context: Context
    let env: AppEnvironment
    let toolID: String
    /// For a line on another page.
    var className = ""
    /// Of the class, not of the phone. It does not change while the app is open.
    private var timeZone: TimeZone?

    /// A session never opens for another person than the one it was made for.
    private let personID: String?
    private let launchTimeLimit: TimeInterval = 30
    private var launchTimer: Timer?
    private var openingStep = TelemetryScrubber.Step.attendanceLaunch
    /// The step at which the last opening stopped, or nil if the session opened.
    private(set) var failedOpening: TelemetryScrubber.Step?
    private var waitingForLaunch: [(Result<API, RollCallError>) -> Void] = []

    init(context: Context, toolID: String, env: AppEnvironment = .shared) {
        self.context = context
        self.toolID = toolID
        self.env = env
        personID = env.currentSession?.uniqueID
        showOnOtherPage = { env.topViewController?.snackBarOnScreen().showSnack($0, seconds: Self.secondsOfLongLine) }
    }

    /// The same session each time that this person opens this class. The server keeps it for hours, and to open a new one takes seconds.
    static func kept(context: Context, toolID: String, env: AppEnvironment = .shared) -> RollCallSession {
        let name = "attendance/\(context.canvasContextID)/\(toolID)"
        if let session = env.keptForPerson[name] as? RollCallSession { return session }
        let session = RollCallSession(context: context, toolID: toolID, env: env)
        env.keptForPerson[name] = session
        return session
    }

    /// Does the slow part while the teacher is still on the page of the class. If it fails, the screen tries again.
    func prepare(toolURL: URL?) {
        guard case .closed = state, knownGroups == nil else { return }
        baseURL = toolURL.flatMap(Self.serverAddress)
        fetchGroups { _ in }
    }

    // MARK: - Marks on their way

    /// The rows whose mark is not on the server yet. They stand here and not on the page, because the teacher can go to another group or day,
    /// or close the page and open it again, before a mark has arrived. The next list must know it all the same.
    private var rowsOnTheirWay: [AttendanceMarkKey: AttendanceRowViewModel] = [:]
    /// The marks that did not arrive, until the teacher tries again. They are never sent from here. The next list says "not saved" with them.
    private var unsavedMarks: [AttendanceMarkKey: (mark: AttendanceMark, groupID: String)] = [:]
    /// All marks that went out since the last answer about this student. The server can have one of them, because also an answer can be lost.
    var lostMarks: [AttendanceMarkKey: Set<AttendanceMark>] = [:]
    /// Each open page hears of each mark that has arrived or failed.
    let finishedRows = PassthroughSubject<AttendanceRowViewModel, Never>()
    /// The page of this class that the teacher sees now, if there is one.
    weak var pageOnScreen: AttendanceViewModel?
    /// Pages that still mark the rest. They stay to the end of that, also when the teacher goes back in the meantime.
    var pagesAtWork: [AttendanceViewModel] = []
    /// For a line about this class while the teacher is on a page of something else.
    var showOnOtherPage: (String) -> Void
    private static let secondsOfLongLine: CGFloat = 6

    func rowOnItsWay(_ key: AttendanceMarkKey) -> AttendanceRowViewModel? { rowsOnTheirWay[key] }

    func rowsOnTheirWay(onDay day: String) -> [AttendanceRowViewModel] {
        rowsOnTheirWay.filter { $0.key.day == day }.map(\.value)
    }

    func rowWillSend(_ row: AttendanceRowViewModel) {
        rowsOnTheirWay[row.key] = row
        unsavedMarks[row.key] = nil
    }

    /// - parameter unsaved: The mark that the teacher wanted, if it did not arrive.
    func rowDidFinish(_ row: AttendanceRowViewModel, unsaved: AttendanceMark? = nil) {
        // Two open pages can have a row each for one student. Then only the newer choice counts, and that one is still to come.
        guard rowsOnTheirWay[row.key] === row else { return }
        // The teacher can have chosen another mark in the meantime, and that one is still to be sent.
        if !row.isBusy { rowsOnTheirWay[row.key] = nil }
        if let unsaved {
            unsavedMarks[row.key] = (unsaved, row.saved.sectionID.value)
            // A row that the teacher sees says it itself.
            if pageOnScreen?.shows(row) != true { tell(.markNotSaved(student: row.name)) }
        }
        finishedRows.send(row)
    }

    func hasUnsavedMark(_ key: AttendanceMarkKey) -> Bool { unsavedMarks[key] != nil }

    /// The server does not know these marks yet, so it does not count their days.
    private func daysOfMarksOnThePhone(groupID: String) -> Set<AttendanceDay> {
        let onTheirWay = rowsOnTheirWay.values.filter { $0.saved.sectionID.value == groupID }.map(\.key)
        let unsaved = unsavedMarks.filter { $0.value.groupID == groupID }.map(\.key)
        return Set((onTheirWay + unsaved).compactMap { AttendanceDay(text: $0.day) })
    }

    func adding(marksOnThePhoneOf groupID: String, to days: ActiveDays) -> ActiveDays {
        days.withMarks(on: daysOfMarksOnThePhone(groupID: groupID))
    }

    /// Says it where the teacher is now. Another person who has logged in since then must not read the name of a student here.
    /// - parameters:
    ///   - day: The page can open on another day the next time. So the line names the day if it is not today.
    ///   - inFull: The page of the class shows something else already, so also there the short line would say too little.
    func tell(_ problem: AttendanceProblem, day: AttendanceDay? = nil, inFull: Bool = false) {
        let day = day == today ? nil : day?.longText
        let place = [String(localized: "Attendance", bundle: .teacher), className, day]
            .compactMap { $0 }
            .filter { $0.isNotEmpty }
            .joined(separator: ", ")
        if let pageOnScreen, !pageOnScreen.isUnderSheet {
            pageOnScreen.snackBarViewModel.showSnack(inFull ? problem.line(about: place) : problem.line, seconds: inFull ? Self.secondsOfLongLine : nil)
        } else if env.sessionOnScreen?.uniqueID == personID {
            showOnOtherPage(problem.line(about: place))
        }
    }

    /// The answer to a mark can be lost although the server has the mark. A list shows that it did arrive.
    func serverHas(_ attendance: Attendance?, for key: AttendanceMarkKey) {
        // A lost mark has arrived, and the row takes it with its number now. A row with a newer choice does not take it. Any other mark in the
        // list says nothing: on a slow server, the lost one can still come after the list.
        if let attendance, lostMarks[key]?.contains(AttendanceMark(attendance: attendance)) == true, rowsOnTheirWay[key] == nil {
            lostMarks[key] = nil
        }
        if let unsaved = unsavedMarks[key], unsaved.mark.attendance == attendance { unsavedMarks[key] = nil }
    }

    // MARK: - Requests

    /// Only the groups of the class that this teacher may mark.
    func fetchGroups(completed: @escaping (Result<[AttendanceGroup], RollCallError>) -> Void) {
        send(path: "/courses/\(context.id)/sections") { [self] result in
            let groups: Result<[AttendanceGroup], RollCallError> = result.decoded(by: decoder)
            if case .success(let groups) = groups {
                knownGroups = groups
                // The number is for all classes, and a class without groups says nothing about it.
                if !groups.isEmpty, env.currentSession?.uniqueID == personID {
                    env.userDefaults?.receptionPhone = groups.compactMap(\.receptionPhone).first
                }
            }
            completed(groups)
        }
    }

    /// The people to call when something has happened to a pupil. The server writes down who has asked, so ask only for one pupil, and only
    /// when the teacher wants to see them. Nothing of the answer stays on the phone.
    func fetchEmergencyContacts(studentID: String, completed: @escaping (Result<[EmergencyContact], RollCallError>) -> Void) {
        send(path: "/courses/\(context.id)/students/\(studentID)/emergency_contacts") { [decoder] result in
            let answer: Result<EmergencyContact.Answer, RollCallError> = result.decoded(by: decoder)
            completed(answer.map { $0.contacts.sorted { $0.order < $1.order } })
        }
    }

    func fetchStatuses(section: String, date: Date, completed: @escaping (Result<[Status], RollCallError>) -> Void) {
        let date = Status.dateFormatter.string(from: date)
        send(path: "/statuses?section_id=\(section)&class_date=\(date)") { [decoder] result in
            completed(result.decoded(by: decoder))
        }
    }

    // MARK: - Active days

    /// At the place of the class. Until Canvas has said where that is, at the place of the phone.
    var today: AttendanceDay { AttendanceDay(Clock.now, in: timeZone ?? .current) }

    /// Asks for the lessons in the calendar of Canvas and for the days that have marks, at the same time.
    ///
    /// The calendar of the class brings the events of its groups too. Canvas gives nothing for a group alone.
    func fetchActiveDays(groupID: String, completed: @escaping (ActiveDays) -> Void) {
        // The API of the environment belongs to the person who is logged in now.
        guard env.currentSession?.uniqueID == personID else { return completed(.all) }

        var events: [APICalendarEvent]?
        var marked: Set<AttendanceDay>?
        var missingAnswers = 3
        let didAnswer = { [self] in
            missingAnswers -= 1
            guard missingAnswers == 0 else { return }
            let lessons = events.flatMap { events in
                // Without the place of the class, a lesson could be on the wrong day.
                timeZone.map { ActiveDays.lessons(in: events, courseID: context.id, groupID: groupID, timeZone: $0) }
            }
            completed(adding(marksOnThePhoneOf: groupID, to: ActiveDays(lessons: lessons, marked: marked)))
        }

        fetchTimeZone(completed: didAnswer)
        let request = GetCalendarEventsRequest(
            contexts: [context],
            startDate: Clock.now.addYears(-1),
            endDate: Clock.now.addYears(1)
        )
        env.api.exhaust(request) { answer, _, _ in performUIUpdate {
            events = answer
            didAnswer()
        } }
        fetchMarkedDays(section: groupID) { result in
            marked = result.value.map { Set($0) }
            didAnswer()
        }
    }

    private func fetchTimeZone(completed: @escaping () -> Void) {
        guard timeZone == nil else { return completed() }
        env.api.makeRequest(GetCourseRequest(courseID: context.id, include: [])) { [self] course, _, _ in performUIUpdate { [self] in
            if let course { timeZone = course.time_zone.flatMap { TimeZone(identifier: $0) } ?? .current }
            completed()
        } }
    }

    /// The days on which at least one student of the group has a mark. A server that does not know this question yet answers that it is gone.
    func fetchMarkedDays(section: String, completed: @escaping (Result<[AttendanceDay], RollCallError>) -> Void) {
        send(path: "/sections/\(section)/marked_days") { [decoder] result in
            let texts: Result<[String], RollCallError> = result.decoded(by: decoder)
            completed(texts.flatMap { texts in
                let days = texts.compactMap { AttendanceDay(text: $0) }
                // A day that nobody can read must not look like a day without marks.
                return days.count == texts.count ? .success(days) : .failure(.failed)
            })
        }
    }

    /// The answer is the mark that the server has now.
    /// - parameter lost: See `lostMarks`.
    func updateStatus(_ status: Status, lost: Set<AttendanceMark> = [], completed: @escaping (Result<Status, RollCallError>) -> Void) {
        guard status.id != nil || status.attendance != nil else { return takeAwayLostMark(status, lost: lost, completed: completed) }
        var path = "/statuses"
        var method = APIMethod.post
        if let id = status.id?.value {
            path += "/\(id)"
            method = status.attendance == nil ? .delete : .put
        }

        send(path: path, method: method, body: try? encoder.encode(status)) { [self] result in
            var withoutID = status
            withoutID.id = nil
            switch result {
            case .success where status.attendance == nil:
                completed(.success(withoutID))
            case .failure(.gone) where status.attendance == nil:
                completed(.success(withoutID))
            case .failure(.gone) where status.id != nil:
                updateStatus(withoutID, completed: completed)
            default:
                completed(result.decoded(by: decoder))
            }
        }
    }

    /// The answer to the first mark of a student was lost, and with it the number of the mark. Without the number nobody can take it away,
    /// so the list has to say if there is one.
    private func takeAwayLostMark(_ status: Status, lost: Set<AttendanceMark>, completed: @escaping (Result<Status, RollCallError>) -> Void) {
        fetchStatuses(section: status.sectionID.value, date: status.date) { [self] result in
            switch result {
            case .success(let statuses):
                guard var known = statuses.first(where: { $0.studentID == status.studentID && $0.id != nil }) else {
                    return completed(.success(status))
                }
                // Another teacher has made this mark in the meantime. It stays, and the teacher here sees it.
                guard lost.contains(AttendanceMark(attendance: known.attendance)) else { return completed(.success(known)) }
                known.attendance = nil
                updateStatus(known, completed: completed)
            case .failure(let error):
                completed(.failure(error))
            }
        }
    }

    /// Marks everybody without a mark on this day as present. The server keeps each mark that is there already,
    /// also one that another phone made a moment ago. The answer is the whole list.
    func markRestAsPresent(section: String, date: Date, completed: @escaping (Result<[Status], RollCallError>) -> Void) {
        let body = ["section_id": section, "class_date": Status.dateFormatter.string(from: date)]
        send(path: "/statuses/mark_rest", method: .post, body: try? encoder.encode(body)) { [decoder] result in
            completed(result.decoded(by: decoder))
        }
    }

    private func send(
        path: String,
        method: APIMethod = .get,
        body: Data? = nil,
        canOpenAgain: Bool = true,
        completed: @escaping (Result<Data, RollCallError>) -> Void
    ) {
        whenOpen { [self] result in
            guard case .success(let api) = result, let url = URL(string: path, relativeTo: baseURL) else {
                return completed(.failure(.failed))
            }
            var request = URLRequest(url: url)
            request.httpMethod = method.rawValue.uppercased()
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            if body != nil {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }

            api.makeRequest(request, refreshToken: false) { [self] data, response, error in performUIUpdate { [self] in
                let code = (response as? HTTPURLResponse)?.statusCode ?? 200
                if Self.isSessionOver(code: code, data: data) {
                    // Another request can have opened the session again in the meantime.
                    if case .active(let current) = state, current === api { state = .closed }
                    // It is no answer about the rights of the teacher, so the teacher can try again.
                    guard canOpenAgain else { return completed(.failure(.failed)) }
                    return send(path: path, method: method, body: body, canOpenAgain: false, completed: completed)
                }
                if code == 403 { return completed(.failure(.refused)) }
                if code == 404 { return completed(.failure(.gone)) }
                guard let data, error == nil, code < 400 else { return completed(.failure(.failed)) }
                completed(.success(data))
            } }
        }
    }

    /// The server says "open_again" when it has forgotten the session. An old security code gives a 422 with a web page,
    /// and a 422 with JSON is about the values that were sent.
    private static func isSessionOver(code: Int, data: Data?) -> Bool {
        let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) }
        let error = (json as? [String: Any])?["error"] as? String
        return code == 401 || (code == 403 && error == "open_again") || (code == 422 && json == nil)
    }

    // MARK: - Opening

    private func whenOpen(_ action: @escaping (Result<API, RollCallError>) -> Void) {
        switch state {
        case .active(let api):
            action(.success(api))
        case .opening:
            waitingForLaunch.append(action)
        case .closed:
            waitingForLaunch.append(action)
            open()
        }
    }

    private func open() {
        // The API of the environment belongs to the person who is logged in now.
        guard env.currentSession?.uniqueID == personID else { return finishOpening(.failure(.failed)) }

        openingStep = .attendanceLaunch
        let browser = API(urlSession: URLSession(configuration: .ephemeral))
        state = .opening(browser)
        launchTimer = Timer.scheduledTimer(withTimeInterval: launchTimeLimit, repeats: false) { [weak self] _ in
            self?.finishOpening(.failure(.failed))
        }

        // The two questions do not need each other, so they go at the same time.
        var launchURL: URL?
        if baseURL == nil {
            let request = GetCourseNavigationToolsRequest(courseContextsCodes: [context.canvasContextID])
            env.api.makeRequest(request) { [self] tools, _, _ in performUIUpdate { [self] in
                guard isOpening(browser) else { return }
                baseURL = tools?.first { $0.id == toolID }?.url.flatMap(Self.serverAddress)
                guard baseURL != nil else {
                    openingStep = .attendanceAddress
                    return finishOpening(.failure(.failed))
                }
                if let launchURL { launch(url: launchURL, in: browser) }
            } }
        }
        let tools = LTITools(context: context, id: toolID, launchType: .course_navigation, isQuizLTI: false, env: env)
        tools.getSessionlessLaunchURL { [self] url in performUIUpdate { [self] in
            guard isOpening(browser) else { return }
            guard let url else { return finishOpening(.failure(.failed)) }
            launchURL = url
            if baseURL != nil { launch(url: url, in: browser) }
        } }
    }

    private static func serverAddress(of url: URL) -> URL? {
        var components = URLComponents()
        components.scheme = url.scheme
        components.host = url.host()
        components.port = url.port
        return components.url
    }

    private func isOpening(_ browser: API) -> Bool {
        guard case .opening(let current) = state else { return false }
        return current === browser
    }

    /// The page of Canvas is one form, and it loads megabytes of programs only to send it. So the app reads the form and sends it itself.
    private func launch(url: URL, in browser: API) {
        openingStep = .attendancePage
        load(URLRequest(url: url), in: browser) { [self] page, _ in
            guard let host = baseURL?.host(), let form = page.launchForm(toHost: host) else {
                return finishOpening(.failure(.failed))
            }
            openingStep = .attendanceLogin
            load(form, in: browser) { [self] page, url in
                guard url?.host() == host, let code = page.securityCode else {
                    return finishOpening(.failure(.failed))
                }
                let config = URLSessionConfiguration.ephemeral
                // Not even in the memory: an answer can have the phone numbers of a family.
                config.urlCache = nil
                config.httpAdditionalHeaders = [ "X-CSRF-Token": code ]
                for cookie in browser.urlSession.configuration.httpCookieStorage?.cookies ?? [] {
                    config.httpCookieStorage?.setCookie(cookie)
                }
                finishOpening(.success(API(urlSession: URLSession(configuration: config))))
            }
        }
    }

    private func load(_ request: URLRequest, in browser: API, completed: @escaping (LaunchPage, URL?) -> Void) {
        var request = request
        // Without this the attendance server answers as it does to an app, and does not open.
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        browser.makeRequest(request, refreshToken: false) { [self] data, response, error in performUIUpdate { [self] in
            guard isOpening(browser) else { return }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 200
            guard let data, error == nil, code < 400 else { return finishOpening(.failure(.failed)) }
            completed(LaunchPage(data: data), response?.url)
        } }
    }

    func finishOpening(_ result: Result<API, RollCallError>) {
        launchTimer?.invalidate()
        launchTimer = nil
        if case .success(let api) = result {
            state = .active(api)
            failedOpening = nil
        } else {
            state = .closed
            failedOpening = openingStep
            // The tool can have a new address, so the next try asks Canvas for it.
            baseURL = nil
        }
        let actions = waitingForLaunch
        waitingForLaunch = []
        actions.forEach { $0(result) }
    }

    // MARK: - Errors that the teacher sees

    /// If the session did not open, the step of the opening says more than the thing that the teacher wanted. Then the
    /// report has no request, because that is on the way into the tool.
    func report(_ step: TelemetryScrubber.Step, file: StaticString = #fileID) {
        if let failedOpening {
            SchoolTelemetry.seen(.screen, step: failedOpening, withRequest: false, file: file)
        } else {
            SchoolTelemetry.seen(.screen, step: step, file: file)
        }
    }
}

/// A new session does not know the marks that failed in this one. "Mark the rest" would then store present for a student who was absent.
extension RollCallSession: HoldsUnsentWork {
    var hasUnsentWork: Bool { !unsavedMarks.isEmpty }
}

private extension Result where Success == Data, Failure == RollCallError {
    func decoded<T: Decodable>(by decoder: JSONDecoder) -> Result<T, RollCallError> {
        flatMap { data in
            (try? decoder.decode(T.self, from: data)).map { Result<T, RollCallError>.success($0) } ?? .failure(.failed)
        }
    }
}
