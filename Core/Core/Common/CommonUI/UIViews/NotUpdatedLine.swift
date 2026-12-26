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

/// The saved list stays on the page when an update fails. It can still be right, so the person only gets this quiet line at the bottom.
final class NotUpdatedLine: UIView {
    private weak var list: UIScrollView?
    /// What the list has got at its end for this line
    private var room: CGFloat = 0

    init(list: UIScrollView) {
        self.list = list
        super.init(frame: .zero)
        backgroundColor = .backgroundLightest

        let label = UILabel()
        label.text = String(localized: "Could not update.", bundle: .core)
        label.font = .scaledNamedFont(.regular14)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .textDark
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        makeRoom(bounds.height)
    }

    override func removeFromSuperview() {
        makeRoom(0)
        super.removeFromSuperview()
    }

    /// The last row can scroll free of the line. The list can have other room at its end, so only the difference counts.
    private func makeRoom(_ height: CGFloat) {
        guard height != room else { return }
        list?.contentInset.bottom += height - room
        room = height
    }
}

extension UIViewController {

    /// - parameters:
    ///   - isShown: See `Store.isNotUpdated`.
    public func showNotUpdatedLine(_ isShown: Bool, under list: UIScrollView) {
        let current = view.subviews.lazy.compactMap { $0 as? NotUpdatedLine }.first
        guard isShown != (current != nil) else { return }
        if let current {
            return current.removeFromSuperview()
        }
        let line = NotUpdatedLine(list: list)
        line.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(line)
        NSLayoutConstraint.activate([
            line.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            line.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }
}

extension View {

    /// The same line for a page in SwiftUI. Put it on the list itself, so that the last row can scroll free of it.
    /// - parameters:
    ///   - isShown: See `Store.notUpdatedPublisher`.
    public func notUpdatedLine(isShown: Bool) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            if isShown { NotUpdatedText() }
        }
    }
}

/// The line itself, for a page where it stands between two parts.
public struct NotUpdatedText: View {

    public init() {}

    public var body: some View {
        Text("Could not update.", bundle: .core)
            .font(.regular14)
            .foregroundStyle(Color.textDark)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(Color.backgroundLightest, ignoresSafeAreaEdges: [])
            .accessibilityIdentifier("NotUpdatedLine")
    }
}

extension Store {
    /// The last update failed, and the page shows what is saved.
    public var isNotUpdated: Bool { error != nil && !isEmpty }
}
