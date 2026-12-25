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

/// One line of text for an empty or a failed screen, see `PandaScene`.
public struct InteractivePanda: View {
    private let isError: Bool
    private let title: Text?
    private let subtitle: Text?
    private let reload: (() -> Void)?

    public init(config: Config, reload: (() -> Void)? = nil) {
        self.init(
            scene: config.scene,
            title: config.title,
            subtitle: config.subtitle,
            reload: reload
        )
    }

    public init(scene: PandaScene, title: Text? = nil, subtitle: Text? = nil, reload: (() -> Void)? = nil) {
        // The upstream app has this scene for errors only, and a button to load again is only useful after an error.
        self.isError = scene is NoResultsPanda || reload != nil
        self.title = title
        self.subtitle = subtitle
        self.reload = reload
    }

    public init(scene: PandaScene, title: String? = nil, subtitle: String? = nil, reload: (() -> Void)? = nil) {
        self.init(scene: scene, title: title.map { Text($0) }, subtitle: subtitle.map { Text($0) }, reload: reload)
    }

    public var body: some View {
        AUI.StateMessage(title ?? subtitle, reload: reload, reportsError: false)
            .onAppear { if isError { SchoolTelemetry.seen(.screen) } }
    }
}

#if DEBUG

#Preview {
    InteractivePanda(config: .error(), reload: {})
}

#endif
