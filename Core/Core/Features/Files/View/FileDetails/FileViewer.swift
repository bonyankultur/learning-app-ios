//
// This file is part of Canvas.
// Copyright (C) 2020-present  Instructure, Inc.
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

public struct FileViewer: UIViewControllerRepresentable {
    @Environment(\.appEnvironment) private var env

    public let fileID: String
    private let studentFile: StudentFile?

    /// - parameter studentFile: For a file that a student handed in. Then nothing here shares it, and `StudentFileSharer` does.
    public init(fileID: String, studentFile: StudentFile? = nil) {
        self.fileID = fileID
        self.studentFile = studentFile
    }

    public func makeUIViewController(context: Self.Context) -> UIViewController { FileViewerContainer() }

    public func updateUIViewController(_ uiViewController: UIViewController, context: Self.Context) {
        (uiViewController as? FileViewerContainer)?.show(fileID) { [studentFile, env] in
            .create(context: nil, fileID: fileID, studentFile: studentFile, environment: env)
        }
    }
}

private final class FileViewerContainer: UIViewController {
    private var wantedFileID: String?

    /// The old file can have the focus, for example a text in a PDF. If it goes away during an update of SwiftUI, the page loses the focus, and
    /// SwiftUI asks for the page again inside of the same update. That never ends, and the app stands still. So the change comes after it.
    func show(_ fileID: String, make: @escaping () -> FileDetailsViewController) {
        guard fileID != wantedFileID else { return }
        let isFirst = wantedFileID == nil
        wantedFileID = fileID
        if isFirst { return embed(make(), in: view) }

        DispatchQueue.main.async { [weak self] in
            // The person can have chosen the next file already.
            guard let self, wantedFileID == fileID else { return }
            let old = children.first as? FileDetailsViewController
            guard old?.fileID != fileID else { return }
            old?.view.endEditing(true)
            old?.unembed()
            embed(make(), in: view)
        }
    }
}
