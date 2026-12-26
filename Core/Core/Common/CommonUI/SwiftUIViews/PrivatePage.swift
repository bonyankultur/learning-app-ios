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

extension View {

    /// For a whole page with something that only the person in front of the phone may see, for example the phone numbers of a family.
    ///
    /// iOS keeps a picture of the app while it is in the background, and shows it to everybody who looks at the open apps. The page is
    /// covered before that. It is also covered in a replay, and a fault report gets no picture of it.
    public func keepsContentPrivate() -> some View {
        background(PrivatePageMark().accessibilityHidden(true))
    }
}

private struct PrivatePageMark: UIViewRepresentable {
    func makeUIView(context: Self.Context) -> PrivatePageMarkView { PrivatePageMarkView() }
    func updateUIView(_ uiView: PrivatePageMarkView, context: Self.Context) {}
}

/// Not in SwiftUI, because the cover must be there when the method of the system ends, and SwiftUI draws a moment later.
public final class PrivatePageMarkView: UIView {
    private(set) var cover: UIView?

    override public init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(coverPage), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(uncoverPage), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        // The page has closed while it was covered.
        guard window != nil else { return uncoverPage() }
        if let page = viewController?.view { SchoolTelemetry.cover(page) }
        coverPage(ifNotActive: window?.windowScene?.activationState)
    }

    /// The page can open in the moment in which the person leaves the app. The message for that has come already then.
    func coverPage(ifNotActive state: UIScene.ActivationState?) {
        if let state, state != .foregroundActive { coverPage() }
    }

    @objc private func coverPage() {
        guard cover == nil, let window else { return }
        let cover = UIView(frame: window.bounds)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.backgroundColor = .backgroundLightest
        window.addSubview(cover)
        self.cover = cover
    }

    @objc private func uncoverPage() {
        cover?.removeFromSuperview()
        cover = nil
    }
}
