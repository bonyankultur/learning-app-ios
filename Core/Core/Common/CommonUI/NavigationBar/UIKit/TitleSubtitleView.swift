//
// This file is part of Canvas.
// Copyright (C) 2016-present  Instructure, Inc.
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

@available(iOS, deprecated: 26)
public class TitleSubtitleView: UIView {
    @IBOutlet public weak var titleLabel: UILabel!
    @IBOutlet public weak var subtitleLabel: UILabel!

    public var title: String? {
        get { return titleLabel.text }
        set {
            titleLabel.text = newValue
            updateLargeContentTitle()
        }
    }

    public var subtitle: String? {
        get { return subtitleLabel.text }
        set {
            subtitleLabel.text = newValue
            updateLargeContentTitle()
        }
    }

    override public var accessibilityLabel: String? {
        get {
            guard var label = titleLabel.text else { return nil }

            if let subtitle = subtitleLabel.text, subtitle != "" {
                label += ", \(subtitle)"
            }
            return label
        }
        set { _ = newValue }
    }

    /// For "Quran · Senior 6": the class at the end tells two courses with the same name apart, so it must never be cut off.
    /// A long title first gets smaller, and then loses letters in the middle, which is in the name of the course.
    /// Text above the largest normal size would leave no room for the class. The person can hold the title to see it large.
    public var keepsEndOfTitle = false {
        didSet {
            titleLabel.adjustsFontSizeToFitWidth = keepsEndOfTitle
            titleLabel.minimumScaleFactor = keepsEndOfTitle ? 0.8 : 0
            titleLabel.lineBreakMode = keepsEndOfTitle ? .byTruncatingMiddle : .byTruncatingTail
            maximumContentSizeCategory = keepsEndOfTitle ? .extraExtraExtraLarge : nil
        }
    }

    /// The bar measures a title view when it gets it. If the text comes later, the view keeps the width of the old text, and
    /// without an old text that is no width at all: the title is then in its place, but nobody sees it. So the bar gets the view
    /// only with a text, and again when the text changes.
    ///
    /// Do not take this out again: without it, a parent's course page has no title when it opens from the first page. No unit test sees
    /// that. To check it, open a parent's course page from the first page on iOS 27, in light and in dark mode.
    public func show(title: String?, subtitle: String? = nil, in item: UINavigationItem) {
        guard let title, !title.isEmpty else { return }
        guard item.titleView !== self || title != self.title || (subtitle ?? "") != (self.subtitle ?? "") else { return }
        self.title = title
        self.subtitle = subtitle
        frame.size = systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        item.titleView = nil
        item.titleView = self
    }

    public static func create() -> Self {
        let view = loadFromXib()

        if #available(iOS 26, *) {
            view.tintColor = .textDarkest
        }

        view.titleLabel.text = ""
        view.subtitleLabel.text = ""
        view.titleLabel.font = .scaledNamedFont(.semibold16)
        view.subtitleLabel.font = .scaledNamedFont(.regular14)
        view.titleLabel.accessibilityElementsHidden = true
        view.subtitleLabel.accessibilityElementsHidden = true
        // The labels in the file are white, for the coloured bars before iOS 26.
        view.tintColorDidChange()
        view.accessibilityTraits = [.header]
        view.showsLargeContentViewer = true
        view.addInteraction(UILargeContentViewerInteraction())
        return view
    }

    public func recreate() -> TitleSubtitleView {
        let copy = TitleSubtitleView.create()

        if #available(iOS 26, *) {
            copy.tintColor = .textDarkest
        }
        copy.title = title
        copy.subtitle = subtitle
        copy.keepsEndOfTitle = keepsEndOfTitle
        return copy
    }

    public override func tintColorDidChange() {
        let color = {
            if #available(iOS 26, *) {
                return tintColor
            } else {
                let titleColor = (superview?.superview as? UINavigationBar)?.titleTextAttributes?[.foregroundColor] as? UIColor
                return titleColor ?? tintColor
            }
        }()

        titleLabel.textColor = color
        subtitleLabel.textColor = color == .textDarkest ? .textDark : color
    }

    private func updateLargeContentTitle() {
        largeContentTitle = [title, subtitle].compactMap({ $0 }).joined(separator: "\n")
    }
}
