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

    init(list: UIScrollView, text: String = NotUpdatedText.text) {
        self.list = list
        super.init(frame: .zero)
        backgroundColor = .backgroundLightest

        addQuietLabel(text)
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
        guard height != room, let list else { return }
        if list.transform.d < 0 {
            // A list of comments is upside down, so its first row is the one beside the line. It must not be behind the line.
            let isAtStart = list.contentOffset.y <= -list.adjustedContentInset.top
            list.contentInset.top += height - room
            if isAtStart { list.contentOffset.y = -list.adjustedContentInset.top }
        } else {
            list.contentInset.bottom += height - room
        }
        room = height
    }
}

/// The same line at the top of a table. A person must see that switches can be old before they change one.
final class NotUpdatedHeader: UIView {

    init() {
        super.init(frame: .zero)
        addQuietLabel(NotUpdatedText.text)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// A table does not ask its header for the height, and the text can become larger while the page is open.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, let table = superview as? UITableView else { return }
        let height = systemLayoutSizeFitting(
            CGSize(width: bounds.width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        ).height
        guard abs(height - bounds.height) > 0.5 else { return }
        frame.size.height = height
        table.tableHeaderView = self
    }
}

private extension UIView {

    func addQuietLabel(_ text: String) {
        let label = UILabel()
        label.text = text
        label.font = .scaledNamedFont(.regular14)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .textDark
        label.textAlignment = .center
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        // Before a table has given its header a size, the header is zero high.
        let bottom = label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8)
        let trailing = label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16)
        bottom.priority = .init(999)
        trailing.priority = .init(999)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            bottom,
            trailing
        ])
    }
}

extension UITableView {

    /// - parameters:
    ///   - isShown: See `Store.isNotUpdated`.
    func showNotUpdatedHeader(_ isShown: Bool) {
        guard isShown != (tableHeaderView is NotUpdatedHeader) else { return }
        guard isShown else {
            tableHeaderView = nil
            return
        }
        let header = NotUpdatedHeader()
        // One line is the first guess. The header corrects it when it is in the table.
        header.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 33)
        tableHeaderView = header
    }
}

extension UIViewController {

    /// - parameters:
    ///   - isShown: See `Store.isNotUpdated`.
    ///   - field: A field for writing at the bottom of the page. The line stands above it and moves up with it.
    public func showNotUpdatedLine(_ isShown: Bool, under list: UIScrollView, above field: UIView? = nil) {
        showQuietLine(isShown ? NotUpdatedText.text : nil, under: list, above: field)
    }

    /// For the first page of a role. Call it when the page has loaded: the state lasts until the app starts again.
    public func showCannotSaveLine(_ isShown: Bool, under list: UIScrollView) {
        showQuietLine(isShown ? CannotSaveText.text : nil, under: list)
        if isShown { UIAccessibility.announce(CannotSaveText.text) }
    }

    private func showQuietLine(_ text: String?, under list: UIScrollView, above field: UIView? = nil) {
        let current = view.subviews.lazy.compactMap { $0 as? NotUpdatedLine }.first
        guard (text != nil) != (current != nil) else { return }
        guard let text else {
            current?.removeFromSuperview()
            return
        }
        let line = NotUpdatedLine(list: list, text: text)
        line.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(line)
        NSLayoutConstraint.activate([
            line.bottomAnchor.constraint(equalTo: field?.topAnchor ?? view.safeAreaLayoutGuide.bottomAnchor),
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

    /// The same for the first page of a role. If the app works from memory, only that is said here: then an update often fails too.
    /// - parameters:
    ///   - isNotUpdated: See `Store.notUpdatedPublisher`.
    ///   - isOnlyInMemory: See `NSPersistentContainer.isOnlyInMemory`.
    public func firstPageLine(isNotUpdated: Bool = false, isOnlyInMemory: Bool) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            switch FirstPageLine(isNotUpdated: isNotUpdated, isOnlyInMemory: isOnlyInMemory) {
            case .cannotSave: CannotSaveText()
            case .notUpdated: NotUpdatedText()
            case nil: SwiftUI.EmptyView()
            }
        }
    }
}

enum FirstPageLine {
    case cannotSave
    case notUpdated

    init?(isNotUpdated: Bool, isOnlyInMemory: Bool) {
        if isOnlyInMemory {
            self = .cannotSave
        } else if isNotUpdated {
            self = .notUpdated
        } else {
            return nil
        }
    }
}

/// The line itself, for a page where it stands between two parts.
public struct NotUpdatedText: View {
    static var text: String { String(localized: "Could not update.", bundle: .core) }

    public init() {}

    public var body: some View {
        QuietText(text: Self.text)
            .accessibilityIdentifier("NotUpdatedLine")
    }
}

/// The database of the person did not open, so the app forgets what it loads. Drafts and the files of a hand-in have a place of their own.
struct CannotSaveText: View {
    static var text: String {
        String(localized: "The app can’t save everything right now. The storage may be full. Close the app and open it again.", bundle: .core)
    }

    var body: some View {
        QuietText(text: Self.text)
            .onFirstAppear { UIAccessibility.announce(Self.text) }
            .accessibilityIdentifier("CannotSaveLine")
    }
}

private struct QuietText: View {
    let text: String

    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Text(text)
            .font(.regular14)
            .foregroundStyle(Color.textDark)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(Color.backgroundLightest, ignoresSafeAreaEdges: [])
    }
}

extension Store {
    /// The last update failed, and the page shows what is saved.
    public var isNotUpdated: Bool { error != nil && !isEmpty }
}
