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
import WebKit

open class SyllabusViewController: ScreenViewTrackableViewController, CoreWebViewLinkDelegate {
    public var courseID = ""
    public lazy var screenViewTrackingParameters = ScreenViewTrackingParameters(eventName: "/courses/\(courseID)/syllabus")
    public private(set) var env = AppEnvironment.shared
    public let refreshControl = UIRefreshControl()
    public var webView = PreparedSyllabusWebView.take() ?? CoreWebView(features: [])
    /// The text on the screen. The same text again would only move a person who reads back to the top.
    private var shownHTML: String?
    private(set) var textNavigation: WKNavigation?
    let spinnerView = CircleProgressView()
    /// The web view needs a moment to draw, also for a saved text. Until then it is only white.
    private var hasDrawnText = false
    /// A shorter wait has no spinner, because it would only blink.
    static let spinnerDelay: TimeInterval = 0.3
    private var spinnerTimer: DispatchWorkItem?

    /// Says that the course has no text. Nil while the page does not say it.
    private(set) var emptyViewController: UIViewController?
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

    /// Makes the first text show sooner. For a page that is already made, but not on the screen yet.
    public func prepareWebView() {
        guard !isViewLoaded else { return }
        webView.prepareForText()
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
        addSpinner()

        updateSpinner()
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

    private func addSpinner() {
        showSpinner(false)
        spinnerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinnerView)
        NSLayoutConstraint.activate([
            spinnerView.widthAnchor.constraint(equalToConstant: 40),
            spinnerView.heightAnchor.constraint(equalToConstant: 40),
            spinnerView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinnerView.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
    }

    private var hasText: Bool { courses.first?.syllabusBody?.isEmpty == false }
    private var hasAnswer: Bool { courses.requested && !courses.pending }
    /// A course from a list is saved without its text. If the load fails then, nobody knows if there is a text.
    private var hasOnlyError: Bool { hasAnswer && !hasText && (courses.error != nil || courses.isEmpty) }

    private func updateSpinner() {
        let isWaiting = !hasDrawnText && emptyViewController == nil && (hasText || !hasAnswer)
        guard isWaiting else {
            spinnerTimer?.cancel()
            spinnerTimer = nil
            showSpinner(false)
            return
        }
        guard spinnerTimer == nil else { return }
        let timer = DispatchWorkItem { [weak self] in self?.showSpinner(true) }
        spinnerTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.spinnerDelay, execute: timer)
    }

    /// The web view can draw the text before it tells so. It stays invisible under the spinner, so that the text comes and the spinner
    /// goes in the same step.
    private func showSpinner(_ isShown: Bool) {
        spinnerView.isHidden = !isShown
        webView.alpha = isShown ? 0 : 1
    }

    private func updateEmptyMessage() {
        // During a load the page stays as it is.
        guard hasText || hasAnswer else { return }
        let isEmpty = !hasText && !hasOnlyError
        guard isEmpty != (emptyViewController != nil) else { return }
        guard isEmpty else {
            emptyViewController?.unembed()
            emptyViewController = nil
            return
        }

        let controller = CoreHostingController(
            InteractivePanda(
                scene: SpacePanda(),
                title: Text("No syllabus", bundle: .core),
                subtitle: Text("There is no syllabus to display.", bundle: .core)
            )
        )
        controller.view.backgroundColor = .backgroundLightest
        // A pull reaches the web view below, which has the refresh control.
        controller.view.isUserInteractionEnabled = false
        embed(controller, in: view)
        emptyViewController = controller
    }

    public func coreWebView(_ webView: CoreWebView, didCommit navigation: WKNavigation!) {
        guard navigation == textNavigation else { return }
        webView.whenTextIsDrawn { [weak self] in
            // Another text can have come in the meantime.
            guard let self, navigation == textNavigation else { return }
            hasDrawnText = true
            updateSpinner()
        }
    }

    private func refreshAfterViewIsReady() {
        courses.refresh(force: true)
    }

    private func refreshIfOld() {
        guard courses.requested, !courses.pending, courses.isOlderThanAMinute else { return }
        courses.refresh(force: true)
    }

    func update() {
        updateEmptyMessage()
        LoadErrorView.update(in: view, isShown: hasOnlyError) { [weak self] in self?.refresh() }
        if let html = courses.first?.syllabusBody, !html.isEmpty, html != shownHTML {
            shownHTML = html
            textNavigation = webView.loadHTMLString(html)
            webView.accessibilityIdentifier = "syllabusBody"
        }
        updateSpinner()
    }

    @objc func refresh() {
        shownHTML = nil
        courses.refresh(force: true) { [weak self] _ in
            self?.refreshControl.endRefreshing()
        }
    }
}
