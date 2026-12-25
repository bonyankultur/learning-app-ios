//
// This file is part of Canvas.
// Copyright (C) 2024-present  Instructure, Inc.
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

struct ConversationAttachmentsCardView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let files: [File]
    /// The file is not on the phone any more, so there is nothing to upload again.
    private let isGone: (_ file: File) -> Bool
    private let removeHandler: (_ file: File) -> Void
    private let selectHandler: (_ file: File) -> Void
    private let retryHandler: (_ file: File) -> Void

    @State private var refreshId = UUID.string
    @State private var errorCount = 0

    init(
        files: [File],
        isGone: @escaping (_ file: File) -> Bool = { _ in false },
        selectHandler: @escaping (_ file: File) -> Void,
        removeHandler: @escaping (_ file: File) -> Void,
        retryHandler: @escaping (_ file: File) -> Void
    ) {
        self.files = files
        self.isGone = isGone
        self.retryHandler = retryHandler
        self.removeHandler = removeHandler
        self.selectHandler = selectHandler
    }

    var body: some View {
        ForEach(files, id: \.self) { file in
            Button {
                selectHandler(file)
            } label: {
                attachmentView(for: file)
            }
            .foregroundColor(.textDarkest)
        }

    }

    private func attachmentView(for file: File) -> some View {
        let fileSize = ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file)

        return HStack {
            if file.thumbnailURL != nil {
                AsyncImage(url: file.thumbnailURL) { result in
                    switch result {
                    case .success(let image):
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: 128, maxHeight: 128)
                            .clipped()
                            .clipShape(
                                .rect(
                                    topLeadingRadius: 10,
                                    bottomLeadingRadius: 10,
                                    bottomTrailingRadius: 0,
                                    topTrailingRadius: 0
                                )
                            )
                    default:
                        if errorCount < 2 {
                            defaultFileView(for: file)
                            .onAppear { // Reload the image if there is a new available image
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                                    errorCount += 1
                                    refreshId = UUID.string
                                }
                            }
                        } else {
                            defaultFileView(for: file)
                        }
                    }
                }
                .identifier(refreshId)
                .frame(maxWidth: 128, maxHeight: 128)
            } else {
                defaultFileView(for: file)
            }
            HStack {
                VStack(alignment: .leading) {
                    Text(file.displayName ?? file.localFileURL?.lastPathComponent ?? file.url?.lastPathComponent ?? "")
                        .font(.headline)
                        .multilineTextAlignment(.leading)
                        .lineLimit(4)
                        .truncationMode(.tail)
                    if isGone(file) {
                        Text("The file is no longer here. Add it again.", bundle: .core)
                            .multilineTextAlignment(.leading)
                            .foregroundStyle(Color.textDanger)
                    } else if file.uploadError != nil {
                        // The button to send waits for this file, so the person must see why and what to do.
                        reason(for: file)
                            .multilineTextAlignment(.leading)
                            .foregroundStyle(Color.textDanger)
                        Button {
                            retryHandler(file)
                        } label: {
                            Text("Retry", bundle: .core)
                                .font(.semibold14)
                                .foregroundStyle(Color.accentColor)
                                .padding(.vertical, 8)
                        }
                        .accessibilityHidden(true)
                    } else {
                        Text(fileSize)
                    }
                }
                Spacer()

                progressIndicator(for: file)

                Button {
                    removeHandler(file)
                } label: {
                    Image.xLine.foregroundStyle(Color.textDark)
                }
                .accessibilityHidden(true)
            }
            .font(.regular12)
            .foregroundColor(.textDarkest)
            .padding(12)
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: Text("Remove attachment", bundle: .core)) {
                removeHandler(file)
            }
            .accessibilityActions {
                if file.uploadError != nil, !isGone(file) {
                    Button {
                        retryHandler(file)
                    } label: {
                        Text("Retry", bundle: .core)
                    }
                }
            }
        }
        .padding(.all, 0.5) // Align border
        .background(RoundedRectangle(cornerRadius: 10).stroke(Color.backgroundLight, lineWidth: 1))
        .padding(12)
    }

    /// The other errors come from the server, and they are not written for the person.
    private func reason(for file: File) -> Text {
        let notPossibleNow = UnsentComment.notPossibleNow.localizedDescription
        return file.uploadError == notPossibleNow ? Text(notPossibleNow) : Text("Failed to upload", bundle: .core)
    }

    func defaultFileView(for file: File) -> some View {
        Image(uiImage: file.icon)
            .frame(width: 128, height: 128)
            .background(Color.backgroundLight)
            .clipShape(
                .rect(
                    topLeadingRadius: 10,
                    bottomLeadingRadius: 10,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 0
                )
            )
    }

    @ViewBuilder
    func progressIndicator(for file: File) -> some View {
        if file.isUploading {
             ProgressView()
                .padding(.all, 8)
                .accessibilityLabel(Text("Uploading", bundle: .core))
        } else if file.uploadError != nil {
            Image.noLine
                .padding(.all, 8)
                .accessibilityHidden(true)
        } else if file.isUploaded {
            Image.completeLine
                .foregroundStyle(Color.textSuccess)
                .padding(.all, 8)
                .accessibilityLabel(Text("Uploaded", bundle: .core))
        }
    }
}
