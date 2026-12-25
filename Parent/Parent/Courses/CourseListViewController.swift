//
// This file is part of Canvas.
// Copyright (C) 2020-present  Instructure, Inc.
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
import SwiftUI
import UIKit

class CourseListViewController: UIViewController {
    @IBOutlet weak var emptyMessageLabel: UILabel!
    @IBOutlet weak var emptyTitleLabel: UILabel!
    @IBOutlet weak var emptyView: UIView!
    @IBOutlet weak var errorView: ListErrorView!
    let refreshControl = UIRefreshControl()
    @IBOutlet weak var spinnerView: CircleProgressView!
    @IBOutlet weak var tableView: UITableView!

    let env = AppEnvironment.shared
    var studentID = ""

    private enum Section {
        case homerooms, courses
    }
    /// A small child's class is a card above the list. Without such a class, the list is Canvas's own.
    private var sections: [Section] { homeroomCards.isEmpty ? [.courses] : [.homerooms, .courses] }
    private var homeroomCards: [ParentHomeroomCardViewModel] = []
    private var courseRows: [Course] = []
    /// By course, for the courses of a small child. Nil before the answer and after a failed request.
    private var homework: [String: CourseHomework]?
    private var homeworkCourseIDs: [String] = []
    private var homeworkRequest: AnyCancellable?

    lazy var courses = env.subscribe(GetUserCourses(userID: studentID)) { [weak self] in
        self?.update()
    }

    /// They have the places that the school gave the courses.
    private lazy var cards = env.subscribe(GetDashboardCards()) { [weak self] in
        self?.update()
    }

    static func create(studentID: String) -> CourseListViewController {
        let controller = loadFromStoryboard()
        controller.studentID = studentID
        return controller
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .backgroundLightest

        emptyMessageLabel.text = String(localized: "Your child’s courses might not be published yet.", bundle: .parent)
        emptyTitleLabel.text = String(localized: "No Courses", bundle: .parent)
        errorView.messageLabel.text = String(localized: "There was an error loading courses. Pull to refresh to try again.", bundle: .parent)
        errorView.retryButton.addTarget(self, action: #selector(refresh), for: .primaryActionTriggered)

        spinnerView.color = nil
        tableView.backgroundColor = .backgroundLightest
        refreshControl.addTarget(self, action: #selector(refresh), for: .primaryActionTriggered)
        tableView.estimatedSectionFooterHeight = 50
        tableView.refreshControl = refreshControl
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: Self.homeroomCellID)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        if let selected = tableView.indexPathForSelectedRow {
            tableView.deselectRow(at: selected, animated: true)
        }

        courses.exhaust()
        cards.refresh(force: true)
        loadHomework()
    }

    func update() {
        spinnerView.isHidden = !courses.pending || !courses.isEmpty || courses.error != nil || refreshControl.isRefreshing
        emptyView.isHidden = courses.pending || !courses.isEmpty || courses.error != nil
        errorView.isHidden = courses.error == nil || !courses.isEmpty
        updateRows()
        tableView.reloadData()
    }

    private func updateRows() {
        let allCourses = courses.all.inSchoolOrder
        let homerooms = allCourses.filter { $0.isForSmallChildren && $0.homeroom(in: allCourses) == nil }
        homeroomCards = homerooms.map { homeroom in
            // The same card stays, so that it does not load its message and teachers again.
            guard let card = homeroomCards.first(where: { $0.courseID == homeroom.id }) else {
                return ParentHomeroomCardViewModel(course: homeroom, studentID: studentID, env: env)
            }
            card.update(course: homeroom)
            return card
        }
        courseRows = allCourses.filter { course in !homerooms.contains { $0.id == course.id } }

        let ids = courseRows.filter { $0.homeroom(in: allCourses)?.isForSmallChildren == true }.map(\.id)
        if ids != homeworkCourseIDs {
            homeworkCourseIDs = ids
            loadHomework()
        }
    }

    /// One request for all courses.
    private func loadHomework() {
        guard !homeworkCourseIDs.isEmpty else {
            homeworkRequest = nil
            homework = nil
            return
        }
        homeworkRequest = CourseHomeworkInteractor(env: env)
            .homework(ofStudent: studentID, inCourses: homeworkCourseIDs)
            .map(Optional.some)
            .replaceError(with: nil)
            .sink { [weak self] homework in
                self?.homework = homework
                self?.tableView.reloadData()
            }
    }

    @objc func refresh() {
        homeroomCards.forEach { $0.refresh() }
        loadHomework()
        cards.refresh(force: true)
        courses.exhaust(force: true) { [weak self] _ in
            if self?.courses.hasNextPage == false {
                self?.refreshControl.endRefreshing()
            }
            return true
        }
    }
}

extension CourseListViewController: UITableViewDataSource, UITableViewDelegate {
    public func numberOfSections(in tableView: UITableView) -> Int {
        sections.count
    }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch sections[section] {
        case .homerooms: homeroomCards.count
        case .courses: courseRows.count
        }
    }

    /// The saved courses stay when the server gives no answer. They can still be right, so there is a quiet line and not the big error.
    private func isNotUpdated(section: Int) -> Bool {
        sections[section] == .courses && courses.error != nil && !courses.isEmpty
    }

    public func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        isNotUpdated(section: section) ? UITableView.automaticDimension : 0
    }

    public func tableView(_ tableView: UITableView, viewForFooterInSection section: Int) -> UIView? {
        guard isNotUpdated(section: section) else { return nil }
        let footer = UITableViewHeaderFooterView()
        var content = UIListContentConfiguration.plainFooter()
        content.text = String(localized: "Could not update. Pull down to try again.", bundle: .parent)
        content.textProperties.font = .scaledNamedFont(.regular14)
        content.textProperties.color = .textDark
        content.textProperties.alignment = .center
        content.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        footer.contentConfiguration = content
        // The line stays at the bottom of the screen while the courses go past behind it.
        footer.backgroundConfiguration = .clear()
        footer.backgroundConfiguration?.backgroundColor = .backgroundLightest
        return footer
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if sections[indexPath.section] == .homerooms {
            return homeroomCell(for: homeroomCards[indexPath.row], at: indexPath)
        }
        let cell = tableView.dequeue(CourseListCell.self, for: indexPath)
        cell.update(courseRows[safeIndex: indexPath.row], studentID: studentID, allCourses: courses.all, homework: homework)
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard sections[indexPath.section] == .courses, let course = courseRows[safeIndex: indexPath.row] else { return }
        env.router.route(to: "/courses/\(course.id)/grades", from: self, options: .detail)
    }
}

// MARK: - The card of a small child's class

extension CourseListViewController {
    private static let homeroomCellID = "HomeroomCell"

    private func homeroomCell(for card: ParentHomeroomCardViewModel, at indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: Self.homeroomCellID, for: indexPath)
        cell.selectionStyle = .none
        cell.backgroundColor = .backgroundLightest
        // The card has its own border.
        cell.separatorInset.left = .greatestFiniteMagnitude
        cell.contentConfiguration = UIHostingConfiguration {
            ParentHomeroomCardView(
                viewModel: card,
                openMessage: { [weak self] in self?.open("/courses/\(card.courseID)/discussion_topics/\($0)") },
                openImportantInfo: { [weak self] in self?.open("/courses/\(card.courseID)/grades") },
                writeToTeachers: { [weak self] in self?.writeToTeachers(of: card) }
            )
        }
        .margins(.all, 0)
        return cell
    }

    private func open(_ route: String) {
        env.router.route(to: route, from: self, options: .detail)
    }

    private func writeToTeachers(of card: ParentHomeroomCardViewModel) {
        let options = ComposeMessageOptions(
            disabledFields: .init(contextDisabled: true),
            fieldsContents: .init(
                selectedContext: .init(name: card.name, context: .course(card.courseID)),
                selectedRecipients: card.teachers,
                subjectText: card.studentName.map {
                    String.localizedStringWithFormat(String(localized: "Regarding: %@, %@", bundle: .parent), $0, card.name)
                } ?? ""
            )
        )
        let controller = ComposeMessageAssembly.makeComposeMessageViewController(options: options, env: env)
        env.router.show(controller, from: self, options: .modal(isDismissable: false, embedInNav: true), analyticsRoute: "/conversations/compose")
    }
}

class CourseListCell: UITableViewCell {
    @IBOutlet weak var nameLabel: UILabel!
    @IBOutlet weak var codeLabel: UILabel!
    @IBOutlet weak var gradeLabel: UILabel!

    override func awakeFromNib() {
        super.awakeFromNib()
        setupInstDisclosureIndicator()
    }

    func update(_ course: Course?, studentID: String, allCourses: [Course] = [], homework: [String: CourseHomework]? = nil) {
        backgroundColor = .backgroundLightest
        let id = course?.id ?? ""
        accessibilityIdentifier = "course_cell_\(id)"
        accessibilityTraits = .button

        nameLabel.accessibilityIdentifier = "course_title_\(id)"
        nameLabel.setText(course?.name, style: .textCellTitle)

        codeLabel.accessibilityIdentifier = "course_code_\(id)"
        // The code of a class and its courses is a grouping key, not a text for people.
        let homeroom = course?.homeroom(in: allCourses)
        let subtitle = homeroom?.name ?? course?.publicDescription?.nilIfEmpty
        codeLabel.setText(subtitle, style: .textCellSupportingTextBold)

        gradeLabel.accessibilityIdentifier = "course_grade_\(id)"
        // The results are in the courses of a class, never in the class itself.
        let isHomeroom = allCourses.contains { $0.homeroom(in: allCourses)?.id == id }
        let bottomText = if isHomeroom {
            ""
        } else if homeroom?.isForSmallChildren == true {
            // Without an answer there is no line. "No homework" would be a guess.
            homework?[id]?.text ?? ""
        } else {
            displayGrade(course, studentID: studentID)
        }
        gradeLabel.setText(bottomText, style: .textCellBottomLabel)
    }

    func displayGrade(_ course: Course?, studentID: String) -> String {
        guard let course = course, let enrollment = course.enrollments?.first(where: { $0.userID == studentID && $0.isStudent && $0.id == nil }) else {
            return ""
        }

        if course.hideTotalGrade(userID: studentID) {
            // this condition also triggers when multipleGradingPeriodsEnabled is true, currentGradingPeriodID is nil and totalsForAllGradingPeriodsOption is false
            return course.hideFinalGrades ? "" : String(localized: "N/A", bundle: .parent)
        }

        var grade = enrollment.computedCurrentGrade
        var score = enrollment.computedCurrentScore

        if enrollment.multipleGradingPeriodsEnabled {
            if enrollment.currentGradingPeriodID != nil {
                grade = enrollment.currentPeriodComputedCurrentGrade
                score = enrollment.currentPeriodComputedCurrentScore
            } else if enrollment.totalsForAllGradingPeriodsOption {
                grade = enrollment.computedCurrentGrade
                score = enrollment.computedCurrentScore
            }
        }

        if course.hideQuantitativeData == true {
            if let grade {
                return grade
            } else if score != nil {
                return enrollment.convertedLetterGrade(gradingPeriodID: enrollment.currentGradingPeriodID,
                                                       gradingScheme: course.gradingScheme)
            } else {
                return String(localized: "No Grade", bundle: .parent)
            }
        }

        let shownScore = course.pointsBasedGradingScheme ? score : score.map(Course.wholeScore)
        guard let shownScore, let scoreString = course.gradingScheme.formattedScore(from: shownScore) else {
            return grade ?? String(localized: "No Grade", bundle: .parent)
        }

        if let grade = grade {
            return "\(grade)   \(scoreString)"
        }
        return scoreString
    }
}
