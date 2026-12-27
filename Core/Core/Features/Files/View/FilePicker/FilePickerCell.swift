//
// This file is part of Canvas.
// Copyright (C) 2018-present  Instructure, Inc.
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

import UIKit

protocol FilePickerCellDelegate: AnyObject {
    func removeFile(_ file: File)
}

class FilePickerCell: UITableViewCell {
    @IBOutlet weak var nameLabel: DynamicLabel!
    @IBOutlet weak var subtitleLabel: DynamicLabel!
    @IBOutlet weak var errorIcon: IconView!
    @IBOutlet weak var removeButton: DynamicButton!

    weak var delegate: FilePickerCellDelegate?

    /// All files of the same work. Set it before the file.
    var filesOfWork: [File] = []
    /// What the assignment takes. Set it before the file.
    var allowedExtensions: [String] = []
    /// Set it before the file. Nil for files that are not a failed hand-in.
    var failedHandIn: FailedHandIn?
    /// Set it before the file. Nil if the assignment takes the file.
    var wrongKindText: String?

    var file: File? {
        didSet {
            backgroundColor = .backgroundLightest
            nameLabel.text = file?.localFileURL?.lastPathComponent
            // The name of the row. After an upload, the other one is the server's own name of the file.
            if let name = file?.localFileURL?.lastPathComponent ?? file?.filename {
                removeButton.accessibilityLabel = String.localizedStringWithFormat(String(localized: "Remove %@", bundle: .core), name)
            }
            removeButton.isHidden = file?.isUploading == true
            if let wrongKindText {
                showFault(wrongKindText)
            } else if let file, let failedHandIn {
                switch failedHandIn.row(of: file) {
                case .failed(let text): showFault(text)
                case .ready: showText(String(localized: "Ready to hand in.", bundle: .core))
                case .chosen: showText(file.size.humanReadableFileSize)
                }
            } else if file?.uploadError != nil {
                showFault(file?.failureText(in: filesOfWork, allowedExtensions: allowedExtensions))
            } else {
                showText(file?.size.humanReadableFileSize)
            }
        }
    }

    private func showFault(_ text: String?) {
        errorIcon.isHidden = false
        // A round one with an X looks like a button.
        errorIcon.image = UIImage(systemName: "exclamationmark.triangle.fill")
        subtitleLabel.text = text
        subtitleLabel.numberOfLines = 0
        subtitleLabel.textColor = .textDanger
    }

    private func showText(_ text: String?) {
        errorIcon.isHidden = true
        subtitleLabel.text = text
        subtitleLabel.textColor = .textDark
    }

    @IBAction func removeTapped() {
        guard let file = file else { return }
        delegate?.removeFile(file)
    }
}
