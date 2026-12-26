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

/// The place for an error on the pages that have a list from a storyboard. It says the same as `LoadErrorView`, with the same button.
public final class ListErrorView: UIView {
    enum Content: Equatable {
        case failure(LoadFailure)
        case message(String)
    }

    private(set) var content: Content?
    /// Must load again and then call `update` with the result.
    public var retry: () -> Void = {}

    public override var isHidden: Bool {
        didSet {
            guard oldValue, !isHidden else { return }
            reportFailedPage()
        }
    }

    /// - parameters:
    ///   - isShown: False if the page has saved data, because that is better than an error. See `Store.hasOnlyError`.
    ///   - error: Decides what the page says and if it has a button. Nil if the server has answered without what the page needs.
    public func update(isShown: Bool, error: Error?) {
        if isShown { show(.failure(LoadFailure(error))) }
        isHidden = !isShown
    }

    /// For a page that a new try cannot help.
    public func update(message: String) {
        show(.message(message))
        isHidden = false
    }

    private func show(_ content: Content) {
        guard content != self.content else { return }
        self.content = content
        subviews.forEach { $0.removeFromSuperview() }

        let view = UIHostingConfiguration {
            switch content {
            case .failure(let failure):
                AUI.StateMessage.failedPage(failure, reportsError: false) { [weak self] in self?.retry() }
            case .message(let text):
                AUI.StateMessage(Text(text))
            }
        }
        .margins(.all, 0)
        .makeContentView()
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        // One page gives this view a fixed height. A very large text may then be higher than that.
        let top = view.topAnchor.constraint(greaterThanOrEqualTo: topAnchor)
        top.priority = .defaultHigh
        let height = heightAnchor.constraint(equalTo: view.heightAnchor)
        height.priority = .defaultLow
        NSLayoutConstraint.activate([
            view.centerYAnchor.constraint(equalTo: centerYAnchor),
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
            top,
            height
        ])
    }
}

extension UIView {

    /// Tells the school that a person saw a page that could not load. The name of the page is the place.
    func reportFailedPage() {
        let page = sequence(first: self as UIResponder, next: \.next).first { $0 is UIViewController }
        SchoolTelemetry.seen(.screen, on: page)
    }
}
