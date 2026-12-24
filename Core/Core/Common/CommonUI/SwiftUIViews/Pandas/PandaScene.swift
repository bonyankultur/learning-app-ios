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

/// The plain icon above the text of an empty or a failed screen.
///
/// The upstream app shows its mascot here. The picture is not ours, so only the names of the types are left. They stay,
/// because many screens use them, and an update from upstream must stay easy.
public protocol PandaScene {
    var icon: Image? { get }
}

public struct ConferencesPanda: PandaScene {
    public var icon: Image? { .coursesLine }
    public init() {}
}

public struct DiscussionsPanda: PandaScene {
    public var icon: Image? { .discussionLine }
    public init() {}
}

public struct FilesPanda: PandaScene {
    public var icon: Image? { .folderLine }
    public init() {}
}

public struct GradesPanda: PandaScene {
    public var icon: Image? { .gradebookLine }
    public init() {}
}

public struct ModulesPanda: PandaScene {
    public var icon: Image? { .moduleLine }
    public init() {}
}

public struct NoResultsPanda: PandaScene {
    public var icon: Image? { .warningLine }
    public init() {}
}

public struct PagesPanda: PandaScene {
    public var icon: Image? { .documentLine }
    public init() {}
}

public struct PeoplePanda: PandaScene {
    public var icon: Image? { .groupLine }
    public init() {}
}

public struct QuizzesPanda: PandaScene {
    public var icon: Image? { .quizLine }
    public init() {}
}

public struct SpacePanda: PandaScene {
    public var icon: Image? { .emptyLine }
    public init() {}
}

public struct SuccessPanda: PandaScene {
    public var icon: Image? { .completeLine }
    public init() {}
}

public struct VacationPanda: PandaScene {
    public var icon: Image? { .completeLine }
    public init() {}
}

public struct HorizonPanda: PandaScene {
    public var icon: Image? { nil }
    public init() {}
}
