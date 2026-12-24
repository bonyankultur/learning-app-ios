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

/// The upstream app shows a scene with its mascot on an empty or a failed screen. This app shows one line of text, see
/// `AUI.StateMessage`. The names stay, because many screens use them, and an update from upstream must stay easy.
public protocol PandaScene {}

public struct ConferencesPanda: PandaScene {
    public init() {}
}

public struct DiscussionsPanda: PandaScene {
    public init() {}
}

public struct FilesPanda: PandaScene {
    public init() {}
}

public struct GradesPanda: PandaScene {
    public init() {}
}

public struct HorizonPanda: PandaScene {
    public init() {}
}

public struct ModulesPanda: PandaScene {
    public init() {}
}

public struct NoResultsPanda: PandaScene {
    public init() {}
}

public struct PagesPanda: PandaScene {
    public init() {}
}

public struct PeoplePanda: PandaScene {
    public init() {}
}

public struct QuizzesPanda: PandaScene {
    public init() {}
}

public struct SpacePanda: PandaScene {
    public init() {}
}

public struct SuccessPanda: PandaScene {
    public init() {}
}

public struct VacationPanda: PandaScene {
    public init() {}
}
