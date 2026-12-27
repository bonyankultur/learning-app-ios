//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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

import Foundation

public class AboutViewModel: ObservableObject {
    /// Made new each time. Another person can have logged in since the page was open.
    public static var DefaultEntries: [AboutInfoEntry] {
        let entries: [AboutInfoEntry?] = [
            .app(),
            .domain(),
            .loginID(),
            .email(),
            .version(),
            .quranFont(),
            .picturesMadeWithAI()
        ]
        return entries.compactMap { $0 }
    }
    public let title = String(localized: "About", bundle: .core)
    public let entries: [AboutInfoEntry]

    public init(entries: [AboutInfoEntry] = DefaultEntries) {
        self.entries = entries
    }
}
