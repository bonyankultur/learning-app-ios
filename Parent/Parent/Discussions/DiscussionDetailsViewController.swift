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

import UIKit
import Core

class DiscussionDetailsViewController: UIViewController, CoreWebViewLinkDelegate {
    @IBOutlet weak var scrollView: UIScrollView!
    @IBOutlet weak var titleLabel: UILabel!
    @IBOutlet weak var webViewContainer: UIView!
    private(set) lazy var titleSubtitleView: TitleSubtitleView = {
        let titleView = TitleSubtitleView.create()
        titleView.keepsEndOfTitle = true
        return titleView
    }()
    let webView = CoreWebView(features: [])
    let refreshControl = UIRefreshControl()

    var courseID = ""
    private(set) var env = AppEnvironment.shared
    var topicID = ""
    var studentID = ""

    lazy var course = env.subscribe(GetCourse(courseID: courseID)) { [weak self] in
        self?.updateNavBar()
    }
    lazy var topic = env.subscribe(GetDiscussionTopic(context: .course(courseID), topicID: topicID)) { [weak self] in
        self?.update()
    }

    static func create(studentID: String, courseID: String, topicID: String, env: AppEnvironment) -> DiscussionDetailsViewController {
        let controller = loadFromStoryboard()
        controller.courseID = courseID
        controller.studentID = studentID
        controller.topicID = topicID
        controller.env = env
        return controller
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .backgroundLightest
        webViewContainer.addSubview(webView)
        webView.pinWithThemeSwitchButton(inside: webViewContainer)
        webView.autoresizesHeight = true
        webView.heightAnchor.constraint(equalToConstant: 0).isActive = true
        webView.linkDelegate = self

        refreshControl.addTarget(self, action: #selector(refresh), for: .primaryActionTriggered)
        scrollView.refreshControl = refreshControl
        noticeRefresh = NoticeRefresh(
            scrollView: { [weak self] in self?.scrollView },
            news: { [weak self] in [self?.topic.first?.title, self?.topic.first?.message] },
            refresh: { [weak self] completion in
                self?.topic.refresh(force: true) { _ in completion() }
            }
        )

        titleLabel.text = ""

        webView.resetEnvironment(env) { [weak self] in
            self?.refreshAfterViewIsReady()
        }
    }

    private func refreshAfterViewIsReady() {
        course.refresh()
        topic.refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.navigationBar.useContextColor(SchoolColor.tappable)
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    @objc func refresh() {
        course.refresh(force: true)
        topic.refresh(force: true) { [weak self] _ in
            self?.refreshControl.endRefreshing()
        }
    }

    func updateNavBar() {
        title = course.first?.nameWithClass
        titleSubtitleView.show(title: title, in: navigationItem)
    }

    func update() {
        LoadErrorView.update(in: view, isShown: topic.hasOnlyError, isLoading: topic.isLoadingFirstTime, error: topic.error) { [weak self] in
            self?.refresh()
        }
        guard let topic = topic.first else { return }

        titleLabel.text = topic.title
        webView.loadHTMLString(DiscussionHTML.string(for: topic), baseURL: topic.htmlURL)
    }
}
