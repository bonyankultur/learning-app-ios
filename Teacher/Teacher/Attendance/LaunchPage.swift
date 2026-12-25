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

import Foundation

/// A web page on the way into a tool: the page of Canvas with the form for the tool, or the first page of the tool.
struct LaunchPage {
    private let html: String

    init(data: Data) {
        html = String(decoding: data, as: UTF8.self)
    }

    /// The form that Canvas made and signed for this person. Each field goes on as it is, because a change breaks the signature.
    /// The form goes only to the given host.
    func launchForm(toHost host: String) -> URLRequest? {
        for form in html.matches(of: #/<form\b[^>]*>.*?</form>/#.dotMatchesNewlines()) {
            guard let action = attribute("action", of: form.output).flatMap(URL.init(string:)), action.host() == host else { continue }

            let fields = form.output.matches(of: #/<input\b[^>]*>/#).compactMap { input -> String? in
                guard let name = attribute("name", of: input.output) else { return nil }
                return Self.encoded(name) + "=" + Self.encoded(attribute("value", of: input.output) ?? "")
            }
            var request = URLRequest(url: action)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(fields.joined(separator: "&").utf8)
            return request
        }
        return nil
    }

    /// The server takes a change only together with this code from its page.
    var securityCode: String? {
        let tag = html.matches(of: #/<meta\b[^>]*>/#).first { attribute("name", of: $0.output) == "csrf-token" }
        guard let code = tag.flatMap({ attribute("content", of: $0.output) }), !code.isEmpty else { return nil }
        return code
    }

    /// The value in the first tag of the text.
    private func attribute(_ name: String, of element: Substring) -> String? {
        let tag = element.prefix { $0 != ">" }
        // By scalars, because a value can start with a mark that Swift joins with the quote before it.
        let attributes = tag.matches(of: #/([\w:\-]+)\s*=\s*"([^"]*)"/#.matchingSemantics(.unicodeScalar))
        return attributes.first { $0.output.1 == name }.map { Self.withoutEscapes(String($0.output.2)) }
    }

    /// The five characters that Canvas escapes in a page. The "&" comes last, else "&amp;lt;" becomes "<".
    private static func withoutEscapes(_ text: String) -> String {
        [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")].reduce(text) {
            $0.replacingOccurrences(of: $1.0, with: $1.1)
        }
    }

    private static func encoded(_ text: String) -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._")
        return text.addingPercentEncoding(withAllowedCharacters: plain) ?? ""
    }
}
