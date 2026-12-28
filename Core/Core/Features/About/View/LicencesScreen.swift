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

struct LicencesScreen: View {
    @Environment(\.viewController) private var controller
    @Environment(\.appEnvironment) private var env
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let licences = Licences.load()
    /// The school says where the source is. Without an address, the page has no sentence and no row for it.
    private let sourceURL = SchoolLogin.current?.sourceURL

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("""
                    This app is built on the source code of Canvas for iOS, which Instructure, Inc. holds the copyright to and shares openly. \
                    The app has been changed since 24 December 2026. Instructure does not stand behind this version.
                    """, bundle: .core)
                    Text("""
                    The app is free software. You may use, change and share it under the GNU Affero General Public License, version 3 or later. \
                    Some parts have licences of their own. They are in the list below.
                    """, bundle: .core)
                    Text("The app comes without any warranty, as far as the law allows.", bundle: .core)
                }
                .font(.regular16)
                .foregroundStyle(Color.textDarkest)
                .padding(16)
                AUI.Divider()

                if let app = licences?.app { row(app) }
                if let sourceURL {
                    Text("The source code of this version (\(SchoolLogin.appVersion ?? "")) is open to everybody. You can read it and get it here:", bundle: .core)
                        .font(.regular16)
                        .foregroundStyle(Color.textDarkest)
                        .padding(.horizontal, 16)
                        .padding(.top, 24)
                        .padding(.bottom, 4)
                        .accessibilityIdentifier("Licences.sourceText")
                    sourceRow(sourceURL)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Parts of the app", bundle: .core)
                        .font(.semibold16)
                        .foregroundStyle(Color.textDarkest)
                        .accessibilityAddTraits(.isHeader)
                    Text("Tap a part to read its licence. The licences are in English.", bundle: .core)
                        .font(.regular14)
                        .foregroundStyle(Color.textDark)
                }
                .padding(.horizontal, 16)
                .padding(.top, 24)
                .padding(.bottom, 12)
                AUI.Divider()

                ForEach(licences?.parts ?? [], id: \.name) { row($0) }
            }
        }
        .background(Color.backgroundLightest)
        .navigationTitle(String(localized: "Licences", bundle: .core), style: .modal)
    }

    private func row(_ part: Licences.Part) -> some View {
        row(title: part.name, subtitle: part.subtitle) {
            env.router.show(CoreHostingController(LicenceTextScreen(part: part)), from: controller)
        }
        .identifier("Licences.\(part.name)")
    }

    private func sourceRow(_ url: URL) -> some View {
        row(title: String(localized: "Source code", bundle: .core), subtitle: url.absoluteString) {
            env.loginDelegate?.openExternalURL(url)
        }
        .accessibilityAddTraits(.isLink)
        .identifier("Licences.source")
    }

    private func row(title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.semibold16).foregroundStyle(Color.textDarkest)
                        Text(subtitle).font(.regular14).foregroundStyle(Color.textDark)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    AUI.DisclosureIndicator()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            AUI.Divider()
        }
    }
}

struct LicenceTextScreen: View {
    let part: Licences.Part

    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ScrollView {
            // The longest licence has more than a hundred paragraphs.
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(Array(part.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(inEnglish(paragraph))
                }
            }
            .font(.regular14)
            .foregroundStyle(Color.textDarkest)
            .textSelection(.enabled)
            .padding(16)
        }
        .background(Color.backgroundLightest)
        .navigationTitle(part.name, style: .modal)
    }

    /// VoiceOver would read it with the sounds of the language of the app.
    private func inEnglish(_ paragraph: String) -> AttributedString {
        var text = AttributedString(paragraph)
        text.languageIdentifier = "en"
        return text
    }
}
