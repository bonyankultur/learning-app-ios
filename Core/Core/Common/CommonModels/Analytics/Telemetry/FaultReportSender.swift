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

import Combine
import Foundation

/// The only place that knows where a fault report goes. The page and the facts know nothing about it.
///
/// It goes to the school's own Canvas, into the own files of the person who has logged in. So no other company gets a picture of
/// the app, and no new key or address is necessary. The picture goes first and the text last: the text says "complete" to the
/// script that collects the reports.
final class FaultReportSender {
    static let shared = FaultReportSender()
    static let folderInCanvas = "Felrapporter"

    private let folder: URL
    private let isForTesters: Bool
    private let network = NetworkAvailabilityServiceLive()
    private var networkSubscription: AnyCancellable?
    /// The network can come back while a report is on its way. Then it must not go twice.
    private var namesOnTheWay: Set<String> = []

    /// - parameters:
    ///   - folder: The private place on the phone. Each person has a folder of their own in it.
    init(
        folder: URL = URL.Directories.library.appendingPathComponent("FaultReports", isDirectory: true),
        isForTesters: Bool = TelemetryScrubber.isForTesters(environment: Bundle.main.object(forInfoDictionaryKey: "SentryEnvironment") as? String)
    ) {
        self.folder = folder
        self.isForTesters = isForTesters
    }

    /// Call it when a person has logged in. Reports that could not be sent go now, and later each time the network comes back.
    func start(env: AppEnvironment) {
        guard isForTesters else { return }
        if networkSubscription == nil {
            network.startMonitoring()
            networkSubscription = network.startObservingStatus()
                .filter { $0 != nil && $0 != .disconnected }
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.sendWaiting(env: env) }
        }
        sendWaiting(env: env)
    }

    func send(_ report: FaultReport, env: AppEnvironment, completion: @escaping (FaultReport.Outcome) -> Void) {
        guard isForTesters, let session = sender(in: env), let name = save(report, of: session) else { return completion(.failed) }
        // Also a report that Canvas refuses stays for a while, because the page can be closed before the answer comes.
        upload(name, of: session, env: env, completion: completion)
    }

    /// In a child's view the report is the parent's own, with the parent's login and into the parent's files. The server takes no
    /// file from a child's view.
    private func sender(in env: AppEnvironment) -> LoginSession? {
        guard let session = env.currentSession, session.isChildView else { return env.currentSession }
        return session.original()
    }

    // MARK: - On the phone

    private func folder(of session: LoginSession) -> URL {
        folder.appendingPathComponent(session.uniqueID, isDirectory: true)
    }

    private func save(_ report: FaultReport, of session: LoginSession) -> String? {
        // For example 20261225T042117Z.
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withYear, .withMonth, .withDay, .withTime, .withTimeZone]
        let date = formatter.string(from: Clock.now)
        let random = String((0..<6).compactMap { _ in "abcdefghijklmnopqrstuvwxyz0123456789".randomElement() })
        let name = "\(FaultLog.reportName)\(date)-\(random)"
        let folder = folder(of: session)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var root = self.folder
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try root.setResourceValues(values)
            try report.picture?.write(to: folder.appendingPathComponent(name + ".jpg"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            try Data(report.message.utf8).write(to: folder.appendingPathComponent(name + ".txt"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return name
        } catch {
            return nil
        }
    }

    /// Also for a person who does not log in here again.
    private func removeOldReports() {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .creationDateKey]
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys))
        while let file = files?.nextObject() as? URL {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true, let date = values.creationDate else { continue }
            if date.addDays(7) < Clock.now { try? FileManager.default.removeItem(at: file) }
        }
    }

    // MARK: - To Canvas

    func sendWaiting(env: AppEnvironment) {
        guard isForTesters else { return }
        removeOldReports()
        guard let session = sender(in: env) else { return }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder(of: session).path)) ?? []
        let names = files.filter { $0.hasSuffix(".txt") }.map { String($0.dropLast(4)) }.sorted()
        uploadNext(of: names[...], of: session, env: env)
    }

    private func uploadNext(of names: ArraySlice<String>, of session: LoginSession, env: AppEnvironment) {
        guard let name = names.first else { return }
        upload(name, of: session, env: env) { [weak self] outcome in
            guard outcome != .waits else { return }
            self?.uploadNext(of: names.dropFirst(), of: session, env: env)
        }
    }

    private func upload(_ name: String, of session: LoginSession, env: AppEnvironment, completion: @escaping (FaultReport.Outcome) -> Void) {
        guard namesOnTheWay.insert(name).inserted else { return completion(.waits) }
        let finish = { [self] (outcome: FaultReport.Outcome) in
            namesOnTheWay.remove(name)
            completion(outcome)
        }
        let picture = folder(of: session).appendingPathComponent(name + ".jpg")
        let text = folder(of: session).appendingPathComponent(name + ".txt")
        uploadFile(picture, of: session, env: env) { [self] outcome in
            if outcome == .waits { return finish(.waits) }
            if outcome == .failed {
                let message = (try? String(contentsOf: text, encoding: .utf8)) ?? ""
                try? Data((message + "\nPicture: not sent").utf8).write(to: text, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                try? FileManager.default.removeItem(at: picture)
            }
            uploadFile(text, of: session, env: env, completion: finish)
        }
    }

    /// Canvas's normal way for a file: ask for a place, then send it there. The file goes from the phone when Canvas has it.
    private func uploadFile(_ file: URL, of session: LoginSession, env: AppEnvironment, completion: @escaping (FaultReport.Outcome) -> Void) {
        guard FileManager.default.fileExists(atPath: file.path) else { return completion(.sent) }
        // Another person can log in while this one's report is on its way.
        guard sender(in: env) == session else { return completion(.waits) }
        let api = env.currentSession == session ? env.api : API(session)
        let place = PostFileUploadTargetRequest(context: .myFiles, body: .init(
            name: file.lastPathComponent,
            on_duplicate: .rename,
            parent_folder_path: Self.folderInCanvas,
            size: file.lookupFileSize()
        ))
        api.makeRequest(place) { [self] target, _, error in performUIUpdate {
            guard let target else { return completion(Self.outcome(of: error)) }
            guard sender(in: env) == session else { return completion(.waits) }
            // Canvas answers this with another address. The session of `API` asks it too, with the login, and only then the file is there.
            api.makeRequest(PostFileUploadRequest(fileURL: file, target: target, isBodyFromURL: false)) { [api] answer, _, error in performUIUpdate {
                // Nobody else holds the parent's API, and it must live until the answer.
                _ = api
                guard answer != nil else { return completion(Self.outcome(of: error)) }
                try? FileManager.default.removeItem(at: file)
                completion(.sent)
            } }
        } }
    }

    private static func outcome(of error: Error?) -> FaultReport.Outcome {
        (error as NSError?)?.domain == NSURLErrorDomain ? .waits : .failed
    }
}

#endif
