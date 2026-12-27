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

import SwiftUI

struct SnackBarView: View {
    public let text: String

    /// The grey of the round glass buttons at the top of a page in dark mode. The elevated ground is too near to the page to be seen, and
    /// `backgroundMedium` is so light that white text on it is hard to read.
    private static let darkGround = Color(red: 0x2C / 255, green: 0x31 / 255, blue: 0x35 / 255)

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.horizontalSizeClass) private var horizontalSize
    private let padding: CGFloat = 16
    private var maxWidth: CGFloat? {
        horizontalSize == .compact ? .infinity : nil
    }

    /// The dark box of light mode would be white in dark mode, and the brightest thing on the page.
    private var isDark: Bool { colorScheme == .dark }
    private var box: RoundedRectangle {
        let radius: CGFloat = isDark ? 12 : 6
        return RoundedRectangle(cornerSize: CGSize(width: radius, height: radius))
    }

    public var body: some View {
        Text(text)
            .lineLimit(3)
            // With a very large text, a smaller line is better than one without its end.
            .minimumScaleFactor(0.5)
            .frame(minWidth: 300, maxWidth: maxWidth, alignment: .leading)
            .font(.regular14, lineHeight: .fit)
            .padding(padding)
            .foregroundColor(isDark ? .textDarkest : .textLightest)
            .background {
                box.foregroundColor(isDark ? Self.darkGround : .backgroundDarkest)
            }
            .overlay {
                if isDark {
                    box.strokeBorder(Color.borderMedium, lineWidth: 1 / displayScale)
                }
            }
            .padding(.horizontal, padding)
            .frame(minHeight: 48)
            .padding(.bottom, padding)
    }
}

#if DEBUG

struct SnackBarView_Previews: PreviewProvider {
    static var previews: some View {
        ZStack(alignment: .bottom) {
            Color.backgroundLightest
            VStack(spacing: 0) {
                SnackBarView(text: "File deleted.")
                SnackBarView(text:
                                """
                                Really long text to check what happens when it spans to \
                                multiple lines. Really long text to check what \
                                happens when it spans to multiple lines. Really long \
                                text to check what happens when it spans to multiple \
                                lines.
                                """)
            }
        }
        .background(.red)
        .frame(maxHeight: .infinity)
    }
}

#endif
