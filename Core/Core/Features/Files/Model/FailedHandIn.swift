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

/// What the page of a failed hand-in says about the work and about each of its files. One file can be on the server while another one has
/// failed, and the first one must not look like a fault.
struct FailedHandIn {

    enum Row: Equatable {
        /// This file is the reason, or a part of it.
        case failed(String)
        /// The server has got it, and it goes with the next try.
        case ready
        /// Nothing to say about it.
        case chosen
    }

    private let files: [File]
    private let allowedExtensions: [String]

    /// - parameters:
    ///   - files: All files of the same work.
    ///   - allowedExtensions: What the assignment takes. Empty if the page does not know it.
    /// - returns: Nil if this is not a hand-in, or if it has not failed. A hand-in that has arrived without some files has its own texts.
    init?(files: [File], allowedExtensions: [String]) {
        let isHandIn = files.contains { if case .submission? = $0.context { true } else { false } }
        guard isHandIn, files.containsError, !files.contains(where: { $0.missingFiles != nil }) else { return nil }
        self.files = files
        self.allowedExtensions = allowedExtensions
    }

    /// Stands one time above the files. Nil if single files have failed, because their rows say it.
    var headline: String? {
        if let reasonOfWork { return reasonOfWork.text }
        return files.allSatisfy(hasArrived) ? KeptFiles(files).handInFailureText : nil
    }

    func row(of file: File) -> Row {
        let reason = KeptReason(uploadError: file.uploadError)
        if let reason, reason.isAboutTheFile { return .failed(reason.text(allowedExtensions: allowedExtensions)) }
        if hasArrived(file) {
            // Without a next try, it is not ready for anything.
            let canGoOut = reasonOfWork != .closedAssignment && reasonOfWork != .noAttemptsLeft
            return canGoOut ? .ready : .chosen
        }
        guard file.uploadError != nil, reason == nil else { return .chosen }
        return .failed(file.uploadFailureText)
    }

    /// The same for all files, also if only one of them has the mark.
    private var reasonOfWork: KeptReason? {
        files.lazy.compactMap { KeptReason(uploadError: $0.uploadError) }.first { !$0.isAboutTheFile }
    }

    /// The app takes the number of a file away when it must go out again. Then only the text knows that the server had it.
    private func hasArrived(_ file: File) -> Bool {
        file.isUploaded || file.uploadError == file.handInFailureText
    }
}
