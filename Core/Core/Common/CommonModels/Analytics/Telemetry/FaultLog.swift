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

#if TEST_MENU

import Foundation

/// The last requests and page openings, for a fault report from the test menu. Only the owner's test versions have this.
///
/// It lives in memory only, and it never holds a full address: each line is made safe before it is kept. This file uses
/// Foundation only, so that scripts/telemetry-check can test it.
final class FaultLog {
    static let shared = FaultLog()

    /// The beginning of the file names of a report.
    static let reportName = "report-"

    private let limit = 20
    private let lock = NSLock()
    private var requestLines: [String] = []
    private var pageRoutes: [(time: String, route: String)] = []
    private var tabNames: [String: String] = [:]
    private var clearedAt = Date.distantPast

    /// The newest one is the first.
    var requests: [String] { lock.withLock { requestLines } }
    var pages: [String] { lock.withLock { pageRoutes.map { "\($0.time) \(Self.text(route: $0.route, tabName: tabNames[$0.route]))" } } }
    /// The name of the tab whose first page has this address.
    func tabName(route: String) -> String? { lock.withLock { tabNames[route] } }
    /// The page that the person sees, if the page itself does not know its address.
    var lastRoute: String? { lock.withLock { pageRoutes.first { $0.route != Self.sideMenu }?.route } }

    /// The side menu counts as a page, but the test menu opens from it, and the fault is on the page under it.
    static let sideMenu = "/profile"

    /// The lists belong to one person. Call it when another person logs in, and at each logout.
    func clear() {
        lock.withLock {
            requestLines = []
            pageRoutes = []
            tabNames = [:]
            clearedAt = Date()
        }
    }

    /// - parameters:
    ///   - ownServer: The school's Canvas. A request to any other server is not kept.
    func add(_ request: URLRequest, ownServer: URL?, sentAt: Date, response: URLResponse?, error: Error?) {
        guard let url = request.url, let host = url.host(), host == ownServer?.host(), url.port == ownServer?.port else { return }
        // A line keeps the numbers of Canvas, and nobody may read here whose family somebody has called.
        if url.path.hasSuffix("/emergency_contacts") { return }
        // The requests that send a report would push the interesting ones out. Both of them name its file.
        if request.httpBody?.range(of: Data("\(Self.reportName)20".utf8)) != nil { return }
        let result = if let status = (response as? HTTPURLResponse)?.statusCode {
            "\(status)"
        } else if let code = (error as? URLError)?.errorCode {
            "no answer (\(code))"
        } else {
            "no answer"
        }
        let duration = Int(Date().timeIntervalSince(sentAt) * 1000)
        let line = "\(Self.time.string(from: sentAt)) \(request.httpMethod ?? "GET") \(Self.route(url.path)) \(result), \(duration) ms"
        lock.withLock {
            // The former person sent it, and the answer came after the change.
            guard sentAt >= clearedAt else { return }
            requestLines = Array(([line] + requestLines).prefix(limit))
        }
    }

    /// - parameters:
    ///   - address: A path in the app. Two parts of the code can report the same opening, and it counts once.
    ///   - tabName: The name on the bar at the bottom, if the page is the first one of a tab.
    func addPage(_ address: String, tabName: String? = nil) {
        let route = Self.pageRoute(address)
        lock.withLock {
            if let tabName { tabNames[route] = tabName }
            guard pageRoutes.first?.route != route else { return }
            pageRoutes = Array(([(Self.time.string(from: Date()), route)] + pageRoutes).prefix(limit))
        }
    }

    /// `Att göra (/to-do)` for a tab, and only the address for all other pages.
    static func text(route: String, tabName: String?) -> String {
        tabName.map { "\($0) (\(route))" } ?? route
    }

    /// Canvas can name a page by its address for requests. The router opens the same page for both.
    static func pageRoute(_ address: String) -> String {
        route(address.hasPrefix("/api/v1/") ? String(address.dropFirst("/api/v1".count)) : address)
    }

    /// `/courses/12/pages/annas-diary?token=x` becomes `/courses/12/pages/{name}`. Known words and the numbers of Canvas
    /// stay. All other parts can be the name of a file or a page, or a key.
    static func route(_ address: String) -> String {
        let path = address.prefix { $0 != "?" && $0 != "#" }
        let parts = path.split(separator: "/").map { part -> String in
            let word = part.lowercased()
            let isNumber = word.range(of: "^[0-9]{1,18}(~[0-9]{1,18})?$", options: .regularExpression) != nil
            return isNumber || TelemetryScrubber.pattern(route: word) == "/" + word ? word : "{name}"
        }
        return "/" + parts.joined(separator: "/")
    }

    private static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
}

/// What a person sends with "Rapportera fel". Only this may hold the name of a person, a typed text and a picture, and only when the
/// person presses the button.
public struct FaultReport {
    public var text = ""
    /// A JPEG of the page.
    public var picture: Data?

    let personName: String?
    let facts: [String]
    let requests: [String]
    let pages: [String]

    /// The script that reads it looks for "Time: " and the other words at the beginning of the lines. If it is too long, the oldest
    /// page openings go first.
    var message: String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1500)
        let lines = [text.isEmpty ? "(no text)" : String(text), ""] + facts
            + ["", "Requests, the newest first:"] + requests
            + ["", "Pages, the newest first:"] + pages
        return String(String.UnicodeScalarView(lines.joined(separator: "\n").unicodeScalars.prefix(5000)))
    }
}

#endif
