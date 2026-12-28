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

/// The ways to a file, for the page of a message and for the field of a conversation.
struct ComposeMessagePickers: ViewModifier {
    @ObservedObject var model: ComposeMessageViewModel

    func body(content: Content) -> some View {
        content
            .fileImporter(
                isPresented: $model.isFilePickerVisible,
                allowedContentTypes: [.item],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    model.addFiles(urls: urls)
                case .failure:
                    break
                }
            }
            .sheet(isPresented: $model.isImagePickerVisible) { photoLibrary }
            .fullScreenCover(isPresented: $model.isTakePhotoVisible) { camera }
            .sheet(isPresented: $model.isAudioRecordVisible) {
                AttachmentPickerAssembly.makeAudioRecorder(env: model.env, onSelect: model.addFile)
                    .interactiveDismissDisabled()
                    // A recording has a warning of its own, see `UnsentRecording`.
                    .losesNothingWhenClosed()
            }
    }

    private var photoLibrary: some View {
        AttachmentPickerAssembly.makeImagePicker(onSelect: model.addFile)
            .losesNothingWhenClosed()
    }

    /// Without the mark of the other sheets: a picture that the person has not used yet is lost.
    private var camera: some View {
        AttachmentPickerAssembly.makeImageRecorder(onSelect: model.addFile)
            .ignoresSafeArea()
    }
}

/// What the person must know or decide when a message can not go out or can not be saved.
struct ComposeMessageAlerts: ViewModifier {
    @ObservedObject var model: ComposeMessageViewModel
    @Environment(\.viewController) private var controller

    func body(content: Content) -> some View {
        content
            .modifier(ComposeMessageSaveAlerts(model: model))
            .confirmationAlert(
                isPresented: $model.isShowingErrorDialog,
                presenting: model.errorAlert
            )
            .confirmationAlert(
                isPresented: $model.isShowingSendAgainDialog,
                presenting: model.sendAgainAlert
            )
            .alert(
                Text("The server did not answer", bundle: .core),
                isPresented: $model.isShowingNoAnswerAlert
            ) {
                Button {
                    model.waitButtonDidTap(controller)
                } label: {
                    Text("Wait", bundle: .core)
                }
                .keyboardShortcut(.defaultAction)
                Button {
                    model.sendAnywayButtonDidTap()
                } label: {
                    Text("Send Anyway", bundle: .core)
                }
            } message: {
                Text("The message can still arrive. If you send it again, it can come two times.", bundle: .core)
            }
            .alert(
                Text("The message was not sent to everybody", bundle: .core),
                isPresented: $model.isShowingNotAllAlert
            ) {
                Button {
                    model.didTapSend.accept(controller)
                } label: {
                    Text("Retry", bundle: .core)
                }
                .keyboardShortcut(.defaultAction)
                Button {
                    model.saveDraftButtonDidTap(controller)
                } label: {
                    Text("Save Draft", bundle: .core)
                }
            } message: {
                Text(model.notAllText)
            }
            .errorAlert(
                isPresented: $model.isShowingNotReachedAlert,
                presenting: model.notReachedAlert,
                buttonAction: model.didReadNotReachedAlert
            )
            .errorAlert(
                isPresented: $model.isShowingNotSentAlert,
                presenting: model.notSentAlert
            )
    }
}

/// What the person must know or decide when a message can not be saved.
private struct ComposeMessageSaveAlerts: ViewModifier {
    @ObservedObject var model: ComposeMessageViewModel
    @Environment(\.viewController) private var controller

    func body(content: Content) -> some View {
        content
            .alert(
                Text("Save this message as a draft?", bundle: .core),
                isPresented: $model.isShowingCancelDialog
            ) {
                Button {
                    model.saveDraftButtonDidTap(controller)
                } label: {
                    Text("Save Draft", bundle: .core)
                }
                Button(role: .destructive) {
                    model.deleteDraftButtonDidTap(controller)
                } label: {
                    Text("Delete", bundle: .core)
                }
                Button(role: .cancel) {} label: {
                    Text("Continue Writing", bundle: .core)
                }
            }
            .alert(
                Text("The file could not be saved", bundle: .core),
                isPresented: $model.isShowingFileNotSavedAlert
            ) {
                Button(role: .cancel) {} label: {
                    Text("Continue Writing", bundle: .core)
                }
                Button {
                    model.closeWithoutFileButtonDidTap(controller)
                } label: {
                    Text("Close Without the File", bundle: .core)
                }
            } message: {
                Text("The text is saved as a draft, but the file is not included. The storage may be full.", bundle: .core)
            }
            .alert(
                Text("The message cannot be saved, because the storage is full.", bundle: .core),
                isPresented: $model.isShowingNotSavedAlert
            ) {
                Button(role: .cancel) {} label: {
                    Text("Continue Writing", bundle: .core)
                }
                Button(role: .destructive) {
                    model.closeWithoutSavingButtonDidTap(controller)
                } label: {
                    Text("Close Without Saving", bundle: .core)
                }
            }
            .errorAlert(
                isPresented: $model.isShowingFileNotAddedAlert,
                presenting: model.fileNotAddedAlert
            )
            .errorAlert(
                isPresented: $model.isShowingSaveErrorAlert,
                presenting: model.saveErrorAlert
            )
    }
}
