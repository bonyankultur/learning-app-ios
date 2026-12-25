//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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
import UIKit
import SwiftUI

open class SyllabusViewController: ScreenViewTrackableViewController, CoreWebViewLinkDelegate {
    public var courseID = ""
    public lazy var screenViewTrackingParameters = ScreenViewTrackingParameters(eventName: "/courses/\(courseID)/syllabus")
    public private(set) var env = AppEnvironment.shared
    public let refreshControl = UIRefreshControl()
    public var webView = CoreWebView(features: [])
    /// The text on the screen. The same text again would only move a person who reads back to the top.
    private var shownHTML: String?
    private var subscriptions = Set<AnyCancellable>()

    public lazy var courses = env.subscribe(GetCourse(courseID: courseID)) { [weak self] in
        self?.update()
    }

    public static func create(courseID: String, env: AppEnvironment) -> SyllabusViewController {
        let controller = SyllabusViewController()
        controller.courseID = courseID
        controller.env = env
        return controller
    }

    open override func viewDidLoad() {
        super.viewDidLoad()

        refreshControl.addTarget(self, action: #selector(refresh), for: .primaryActionTriggered)

        webView.backgroundColor = .backgroundLightest
        webView.scrollView.refreshControl = refreshControl
        webView.linkDelegate = self
        webView.setupStudioFeatures(context: .course(courseID), env: env)

        view.addSubview(webView)
        webView.pinWithThemeSwitchButton(inside: view)

        webView.resetEnvironment(env) { [weak self] in
            self?.refreshAfterViewIsReady()
        }

        NotificationCenter.default
            .publisher(for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in
                guard self?.viewIfLoaded?.window != nil else { return }
                self?.refreshIfOld()
            }
            .store(in: &subscriptions)
    }

    open override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshIfOld()
    }

    private func refreshAfterViewIsReady() {
        courses.refresh(force: true)
    }

    private func refreshIfOld() {
        guard courses.requested, !courses.pending, courses.isOlderThanAMinute else { return }
        courses.refresh(force: true)
    }

    func update() {
        LoadErrorView.update(in: view, isShown: courses.hasOnlyError) { [weak self] in self?.refresh() }
        if let html = courses.first?.syllabusBody, !html.isEmpty, html != shownHTML {
            shownHTML = html
            webView.loadHTMLString(html)
            webView.accessibilityIdentifier = "syllabusBody"
        }
    }

    @objc func refresh() {
        shownHTML = nil
        courses.refresh(force: true) { [weak self] _ in
            self?.refreshControl.endRefreshing()
        }
    }
}
