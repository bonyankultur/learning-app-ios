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

/// The server has made a new attempt from a hand-in, but without some of its files. So the work is handed in, and the phone still keeps all
/// files, until the person hands them in again or deletes them.
public struct MissingFiles: Equatable {
    let arrived: Int
    let sent: Int
    /// The file that is missing, if the app knows it.
    let name: String?

    public var text: String {
        if let name { return String.localizedStringWithFormat(String(localized: "%@ did not arrive.", bundle: .core), name) }
        return countText
    }

    /// For a hand-in from another app. Its files are still there, and not here.
    var shortCountText: String {
        String.localizedStringWithFormat(String(localized: "%1$lld of %2$lld files arrived.", bundle: .core), arrived, sent)
    }

    var countText: String {
        String.localizedStringWithFormat(String(localized: "%1$lld of %2$lld files arrived. All are still here.", bundle: .core), arrived, sent)
    }

    var noticeTitle: String {
        sent - arrived == 1
            ? String(localized: "Handed in, but one file is missing", bundle: .core)
            : String(localized: "Handed in, but files are missing", bundle: .core)
    }

    /// For a person who can not hand in once more.
    public static var writeToTeacher: String { String(localized: "Write to your teacher.", bundle: .core) }

    // MARK: - Address in the database

    /// The database has only a text for a fault, and it must keep its meaning if the language changes.
    private static let mark = "missing-files"

    var uploadError: String { [Self.mark, "\(arrived)", "\(sent)", name ?? ""].joined(separator: "|") }
}

extension MissingFiles {

    init?(uploadError: String?) {
        let parts = uploadError?.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false).map(String.init) ?? []
        guard parts.count == 4, parts[0] == Self.mark, let arrived = Int(parts[1]), let sent = Int(parts[2]) else { return nil }
        self.init(arrived: arrived, sent: sent, name: parts[3].nilIfEmpty)
    }

    /// - returns: Nil if all files are there. The server leaves a file that it does not take out of the hand-in, and says yes. Only the
    /// number of files shows it: a file that is a part of another hand-in already comes back as a copy with a new ID.
    init?(answer: APISubmission, files: [File]) {
        guard let count = MissingFiles(answer: answer, fileIDs: files.compactMap { $0.id }) else { return nil }
        let missing = files.filter { file in answer.attachments?.contains { $0.id.value == file.id } != true }
        let isKnown = missing.count == 1 && count.arrived == count.sent - 1
        self.init(arrived: count.arrived, sent: count.sent, name: isKnown ? missing.first?.nameOnPhone : nil)
    }

    init?(answer: APISubmission, fileIDs: [String]) {
        // Without any file, the server would have refused the hand-in. So such an answer only does not name them.
        guard let arrived = answer.attachments?.count, arrived > 0 else { return nil }
        let sent = Set(fileIDs).count
        guard arrived < sent else { return nil }
        self.init(arrived: arrived, sent: sent, name: nil)
    }
}

extension MissingFiles {

    /// A file keeps its ID in a comment, so the answer also tells which ones are missing.
    /// - returns: Empty if all files are there, or if the answer names none of them. Then nobody knows.
    static func leftOut(of files: [File], in comment: APISubmissionComment) -> [File] {
        let arrivedIDs = Set(comment.attachments?.map(\.id.value) ?? [])
        let missing = files.filter { file in file.id.map(arrivedIDs.contains) != true }
        return missing.count < files.count ? missing : []
    }
}

public extension File {
    var missingFiles: MissingFiles? { MissingFiles(uploadError: uploadError) }
}

extension File {
    var nameOnPhone: String { localFileURL?.lastPathComponent ?? filename }
}

/// If a person can hand in the same assignment once more.
public enum NextAttempt {
    case free
    /// The number of attempts is limited, and one is left.
    case counts
    case notPossible

    public init(for assignment: Assignment) {
        let isClosed = assignment.lockAt.map { $0 <= Clock.now } == true
        if isClosed || !assignment.hasAttemptsLeft {
            self = .notPossible
        } else {
            self = assignment.allowedAttempts > 0 ? .counts : .free
        }
    }
}
