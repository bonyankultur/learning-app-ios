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

import Core
import SwiftUI
import UIKit

/// The tabs of the page. The segmented control of SwiftUI keeps its height and cuts its words when the text is large.
struct SpeedGraderTabPicker: UIViewRepresentable {

    struct Tab: Equatable {
        let title: String
        /// In place of the title where that has no room.
        let shortTitle: String
    }

    let tabs: [Tab]
    @Binding var selectedIndex: Int
    /// The system says nothing of a tap on the chosen tab.
    var onTapSelected: () -> Void = {}

    /// What stays in place at the top grows only to this size, so that the page below it has room.
    static let largestSize = DynamicTypeSize.accessibility1

    static func height(for size: DynamicTypeSize) -> CGFloat {
        let font = UIFont.applicationFont(ofSize: fontSize(for: size), weight: .semibold)
        return max(32, font.lineHeight.rounded(.up) + 14)
    }

    static func fontSize(for size: DynamicTypeSize) -> CGFloat {
        let category = UIContentSizeCategory(min(size, largestSize))
        return UIFontMetrics(forTextStyle: .body).scaledValue(for: 13, compatibleWith: UITraitCollection(preferredContentSizeCategory: category))
    }

    // MARK: - UIViewRepresentable

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Self.Context) -> TabControl {
        let control = TabControl(items: tabs.map(\.title))
        control.selectedSegmentIndex = selectedIndex
        control.backgroundColor = UIColor { $0.isLightInterface ? .backgroundLightest : .backgroundLight }
        control.selectedSegmentTintColor = .backgroundLightest
        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        control.addTarget(context.coordinator, action: #selector(Coordinator.didSelect), for: .valueChanged)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.didTap))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        control.addGestureRecognizer(tap)
        control.addInteraction(UILargeContentViewerInteraction(delegate: context.coordinator))
        return control
    }

    func updateUIView(_ control: TabControl, context: Self.Context) {
        context.coordinator.parent = self
        control.tabs = tabs
        control.fontSize = Self.fontSize(for: context.environment.dynamicTypeSize)
        if control.selectedSegmentIndex != selectedIndex { control.selectedSegmentIndex = selectedIndex }
        control.setNeedsLayout()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView control: TabControl, context: Self.Context) -> CGSize? {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? control.intrinsicContentSize.width
        return CGSize(width: width, height: Self.height(for: context.environment.dynamicTypeSize))
    }

    // MARK: - Words

    /// One size for all tabs. The words get smaller down to 0.7 of it, and then the short ones take their place.
    struct Words: Equatable {
        let titles: [String]
        let fontSize: CGFloat

        init(tabs: [Tab], fontSize: CGFloat, width: CGFloat) {
            let room = width / CGFloat(max(tabs.count, 1)) - 24
            func scale(of titles: [String]) -> CGFloat {
                let font = UIFont.applicationFont(ofSize: fontSize, weight: .semibold)
                let widest = titles.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
                return widest > room ? room / widest : 1
            }

            let smallest: CGFloat = 0.7
            let whole = tabs.map(\.title)
            let wholeScale = scale(of: whole)
            if wholeScale >= smallest {
                titles = whole
                self.fontSize = fontSize * wholeScale
            } else {
                titles = tabs.map(\.shortTitle)
                self.fontSize = fontSize * max(smallest, scale(of: titles))
            }
        }
    }

    final class TabControl: UISegmentedControl {
        var tabs: [Tab] = []
        var fontSize: CGFloat = 13
        private var words: Words?

        override func layoutSubviews() {
            showWords()
            super.layoutSubviews()
        }

        private func showWords() {
            guard bounds.width > 0, tabs.count == numberOfSegments else { return }
            let words = Words(tabs: tabs, fontSize: fontSize, width: bounds.width)
            guard words != self.words else { return }
            self.words = words

            for (index, title) in words.titles.enumerated() { setTitle(title, forSegmentAt: index) }
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.applicationFont(ofSize: words.fontSize, weight: .semibold),
                .foregroundColor: UIColor.textDarkest
            ]
            setTitleTextAttributes(attributes, for: .normal)
            setTitleTextAttributes(attributes, for: .selected)
        }

        func tabIndex(at point: CGPoint) -> Int? {
            guard bounds.contains(point), numberOfSegments > 0 else { return nil }
            let index = min(Int(point.x / bounds.width * CGFloat(numberOfSegments)), numberOfSegments - 1)
            return effectiveUserInterfaceLayoutDirection == .rightToLeft ? numberOfSegments - 1 - index : index
        }
    }

    // MARK: - Touches

    final class Coordinator: NSObject, UIGestureRecognizerDelegate, UILargeContentViewerInteractionDelegate {
        var parent: SpeedGraderTabPicker
        private var indexAtTouchDown: Int?

        init(_ parent: SpeedGraderTabPicker) {
            self.parent = parent
        }

        @objc func didSelect(_ control: TabControl) {
            withAnimation(.smooth(duration: 0.25)) { parent.selectedIndex = control.selectedSegmentIndex }
        }

        @objc func didTap(_ tap: UITapGestureRecognizer) {
            guard let control = tap.view as? TabControl, let index = control.tabIndex(at: tap.location(in: control)),
                  index == indexAtTouchDown
            else { return }
            parent.onTapSelected()
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            indexAtTouchDown = (gestureRecognizer.view as? TabControl)?.selectedSegmentIndex
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            true
        }

        /// A long press shows the whole words large. The system does it only while the text is large.
        func largeContentViewerInteraction(
            _ interaction: UILargeContentViewerInteraction,
            itemAt point: CGPoint
        ) -> (any UILargeContentViewerItem)? {
            guard let control = interaction.view as? TabControl, let index = control.tabIndex(at: point),
                  parent.tabs.indices.contains(index)
            else { return nil }
            return LargeWords(parent.tabs[index].title)
        }
    }

    private final class LargeWords: NSObject, UILargeContentViewerItem {
        let showsLargeContentViewer = true
        let largeContentTitle: String?
        let largeContentImage: UIImage? = nil
        let scalesLargeContentImage = false
        let largeContentImageInsets = UIEdgeInsets.zero

        init(_ title: String) {
            largeContentTitle = title
        }
    }
}
