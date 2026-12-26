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

/// Covers a page that has nothing to show: with a ring while it loads, and with the reason if it could not load. Without this, the page looks
/// empty. It brings `AUI.StateMessage` to the pages that are not made with SwiftUI.
public final class LoadErrorView: UIView {
    /// Nil while the page loads.
    let failure: LoadFailure?
    private let retry: () -> Void

    /// Puts the ring or the error on a page, or takes it away when the page has something to show.
    /// - parameters:
    ///   - area: The part of the page to cover. Nil covers all of `view`.
    ///   - isShown: True for the error.
    ///   - isLoading: True for the ring, see `Store.isLoadingFirstTime`. A page that has a ring of its own does not need it.
    ///   - error: Decides what the page says and if it has a button. Nil if the server has answered without what the page needs.
    ///   - retry: Must load again and then call this function with the result.
    public static func update(
        in view: UIView,
        over area: UIView? = nil,
        isShown: Bool,
        isLoading: Bool = false,
        error: Error? = nil,
        retry: @escaping () -> Void
    ) {
        let current = view.subviews.lazy.compactMap { $0 as? LoadErrorView }.first
        guard isShown || isLoading else {
            current?.removeFromSuperview()
            return
        }
        let failure = isShown ? LoadFailure(error) : nil
        if let current, current.failure == failure { return }
        current?.removeFromSuperview()
        if isShown { view.reportFailedPage() }

        // In a scroll view, the edges are those of its content. The error belongs to the part that is on the screen.
        let frame = area == nil ? (view as? UIScrollView)?.frameLayoutGuide : nil
        let area = area ?? view
        let errorView = LoadErrorView(failure: failure, retry: retry)
        errorView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(errorView)
        NSLayoutConstraint.activate([
            errorView.topAnchor.constraint(equalTo: frame?.topAnchor ?? area.topAnchor),
            errorView.bottomAnchor.constraint(equalTo: frame?.bottomAnchor ?? area.bottomAnchor),
            errorView.leadingAnchor.constraint(equalTo: frame?.leadingAnchor ?? area.leadingAnchor),
            errorView.trailingAnchor.constraint(equalTo: frame?.trailingAnchor ?? area.trailingAnchor)
        ])
    }

    private init(failure: LoadFailure?, retry: @escaping () -> Void) {
        self.failure = failure
        self.retry = retry
        super.init(frame: .zero)
        backgroundColor = .backgroundLightest

        let content = UIHostingConfiguration {
            if let failure {
                AUI.StateMessage.failedPage(failure, reportsError: false) { [weak self] in self?.didTapRetry() }
            } else {
                ProgressView()
                    .progressViewStyle(.indeterminateCircle(color: .brandPrimary))
                    .tellsWhenSlow()
                    .frame(maxWidth: .infinity)
            }
        }
        .margins(.all, 0)
        .makeContentView()
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.centerYAnchor.constraint(equalTo: centerYAnchor),
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func didTapRetry() {
        // The page now shows its ring, see `update`.
        removeFromSuperview()
        retry()
    }
}

extension Store {
    /// The last load failed and nothing is saved, so the page has nothing to show. Saved data is better than an error.
    public var hasOnlyError: Bool { error != nil && isEmpty && !pending }

    /// The error that a page without anything to show can tell about.
    public var onlyError: Error? { hasOnlyError ? error : nil }
}
