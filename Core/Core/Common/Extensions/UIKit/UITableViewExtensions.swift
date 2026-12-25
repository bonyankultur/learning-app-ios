//
// This file is part of Canvas.
// Copyright (C) 2018-present  Instructure, Inc.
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

extension UITableView {

    public static func setupDefaultSectionHeaderTopPadding() {
        UITableView.appearance().sectionHeaderTopPadding = 0.0
    }

    /// Returns a reusable table-view cell object of the specified type and adds it to the table.
    /// This can assume that the reuse identifier matches the type name.
    public func dequeue<T: UITableViewCell>(_ type: T.Type = T.self, withID identifier: String = String(describing: T.self), for indexPath: IndexPath) -> T {
        guard let cell = dequeueReusableCell(withIdentifier: identifier, for: indexPath) as? T else {
            fatalError("Could not dequeue \(identifier) as reusable cell.")
        }
        return cell
    }

    public func dequeueHeaderFooter<T: UITableViewHeaderFooterView>(_ type: T.Type = T.self) -> T {
        guard let headerFooter = dequeueReusableHeaderFooterView(withIdentifier: String(describing: T.self)) as? T else {
            fatalError("Could not dequeue \(String(describing: T.self)) as headerFooterView.")
        }
        return headerFooter
    }

    public func registerCell<T: UITableViewCell>(_ type: T.Type) {
        register(type, forCellReuseIdentifier: String(describing: T.self))
    }

    public func registerHeaderFooterView<T: UITableViewHeaderFooterView>(_ type: T.Type, fromNib: Bool = true, bundle: Bundle = .core) {
        if fromNib {
            let nib = UINib(nibName: String(describing: T.self), bundle: bundle)
            register(nib, forHeaderFooterViewReuseIdentifier: String(describing: T.self))
        } else {
            register(type, forHeaderFooterViewReuseIdentifier: String(describing: T.self))
        }
    }

    /// Reloads the table for a new answer, which can have more or fewer rows. The rows on the screen keep their place, and the marked row stays marked.
    /// - parameters:
    ///   - rowID: The id of a row that the table has now.
    ///   - update: Changes the ids to those of the new rows.
    ///   - newPath: The place of a row after the update. Nil if it is gone.
    ///   - lostRow: The marked row while it is gone. A load can take rows away and bring them back, for example with the next page of a long list.
    ///     The caller sets it to nil when the load has ended.
    func reloadData<RowID>(rowID: (IndexPath) -> RowID?, update: () -> Void, newPath: (RowID) -> IndexPath?, lostRow: inout RowID?) {
        let selectedRow = indexPathForSelectedRow.flatMap(rowID) ?? lostRow
        var visibleRows: [(id: RowID, distance: CGFloat)] = []
        // At the top of the list, new rows can come into view.
        if contentOffset.y > -adjustedContentInset.top {
            for indexPath in indexPathsForVisibleRows ?? [] {
                guard let id = rowID(indexPath) else { continue }
                visibleRows.append((id: id, distance: rectForRow(at: indexPath).minY - contentOffset.y))
            }
        }

        update()
        reloadData()

        if let selectedRow, let selectedPath = newPath(selectedRow) {
            selectRow(at: selectedPath, animated: false, scrollPosition: .none)
            lostRow = nil
        } else {
            lostRow = selectedRow
        }
        for row in visibleRows {
            guard let path = newPath(row.id) else { continue }
            keepRow(at: path, distance: row.distance)
            break
        }
    }

    private func keepRow(at indexPath: IndexPath, distance: CGFloat) {
        layoutIfNeeded()
        let top = -adjustedContentInset.top
        let bottom = max(top, contentSize.height + adjustedContentInset.bottom - bounds.height)
        let offset = min(max(rectForRow(at: indexPath).minY - distance, top), bottom)
        if abs(offset - contentOffset.y) > 1 {
            contentOffset.y = offset
        }
    }
}
