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

import Core
import SwiftUI

/// A child is hurt, and the teacher must reach somebody at once: one tap for the pupil, one tap to call.
struct CallHomeScreen: View {
    @ObservedObject var viewModel: AttendanceViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var path: [CallHomePupil] = []
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        NavigationStack(path: onePupil) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.backgroundLightest)
                .navigationTitle(Text("Call Home", bundle: .teacher))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { closeButton }
                    ToolbarItem(placement: .principal) {
                        AUI.NavigationBarTitleView(title: String(localized: "Call Home", bundle: .teacher), subtitle: viewModel.classAndGroup)
                    }
                }
                .navigationDestination(for: CallHomePupil.self) { pupil in
                    EmergencyContactsView(viewModel: viewModel.makeContacts(of: pupil), reception: viewModel.receptionPhone)
                        // Another pupil is always another page, so that nobody sees the contacts of the one before.
                        .id(pupil)
                }
        }
        .keepsContentPrivate()
        .losesNothingWhenClosed()
    }

    /// Two fast taps would open two pages, and the server would write down two times that somebody has looked.
    private var onePupil: Binding<[CallHomePupil]> {
        Binding(get: { path }, set: { path = Array($0.prefix(1)) })
    }

    @ViewBuilder
    private var content: some View {
        if let problem = viewModel.callHomeProblem {
            CallHomeProblemView(problem: problem, reception: viewModel.receptionPhone, tryAgain: viewModel.retry)
        } else if viewModel.state == .loading {
            CallHomeWaitView(reception: viewModel.receptionPhone)
        } else {
            List(viewModel.rows) { row in
                NavigationLink(value: CallHomePupil(id: row.id, name: row.name)) {
                    HStack(spacing: 12) {
                        Avatar(name: row.name, url: row.avatarURL, size: 36)
                        Text(row.name)
                            .font(.semibold16)
                            .foregroundStyle(Color.textDarkest)
                    }
                    .frame(minHeight: 48)
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.backgroundLightest)
                .identifier("CallHome.pupil")
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .foregroundStyle(Color.textDarkest)
        }
        .accessibilityLabel(Text("Close", bundle: .teacher))
        .identifier("CallHome.closeButton")
    }
}

private struct EmergencyContactsView: View {
    @StateObject private var viewModel: EmergencyContactsViewModel
    private let reception: PhoneNumber?
    private let caller = PhoneCaller()
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(viewModel: @autoclosure @escaping () -> EmergencyContactsViewModel, reception: PhoneNumber?) {
        _viewModel = StateObject(wrappedValue: viewModel())
        self.reception = reception
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.backgroundLightest)
            .navigationTitle(viewModel.pupil.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { AUI.NavigationBarTitleView(title: viewModel.pupil.name) }
            }
            .onAppear(perform: viewModel.pageDidAppear)
            .onDisappear(perform: viewModel.pageDidDisappear)
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading:
            CallHomeWaitView(reception: reception)
        case .problem(let problem):
            CallHomeProblemView(problem: problem, reception: reception, tryAgain: viewModel.load)
        case .contacts(let contacts):
            ScrollView {
                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 26) {
                        ForEach(contacts, id: \.order) { contact in
                            if contact != contacts.first { AUI.Divider() }
                            row(contact, isFirst: contact == contacts.first)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // If nobody answers.
                    ReceptionView(phone: reception, isOnlyWay: false, willCall: viewModel.willCall)
                    if dynamicTypeSize.isAccessibilitySize { savedLine }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                // With the largest texts it would take a third of the page away from the contacts. It then scrolls with them, as the last thing.
                if !dynamicTypeSize.isAccessibilitySize {
                    savedLine
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .background(Color.backgroundLightest)
                }
            }
        }
    }

    private var savedLine: some View {
        Text("It is saved that you have opened the contacts.", bundle: .teacher)
            .font(.regular13)
            .foregroundStyle(Color.textDark)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    private func row(_ contact: EmergencyContact, isFirst: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(contact.name)
                .font(.semibold20)
                .foregroundStyle(Color.textDarkest)
                .accessibilityAddTraits(.isHeader)
            if let relation = contact.relationText {
                Text(relation)
                    .font(.regular16)
                    .foregroundStyle(Color.textDark)
            }
            if let phone = contact.phone {
                PhoneNumberText(phone: phone)
                    .padding(.top, 8)
            }
            ways(to: contact, isFirst: isFirst)
            if viewModel.refusedContact == contact {
                Text(EmergencyContactsViewModel.refusalText(for: contact))
                    .font(.regular16)
                    .foregroundStyle(Color.textDanger)
                    .padding(.top, 8)
            }
        }
    }

    /// To call comes first and is larger, because somebody can be hurt.
    @ViewBuilder
    private func ways(to contact: EmergencyContact, isFirst: Bool) -> some View {
        let call = caller.action(for: contact.phone).map { action in
            CallButton(title: Text("Call \(contact.firstName)", bundle: .teacher), kind: isFirst ? .main : .pale) {
                viewModel.willCall()
                action()
            }
        }
        if viewModel.canWrite(to: contact) {
            let write = WriteButton(name: contact.firstName, isAsking: viewModel.askedContact == contact) { viewModel.write(to: contact) }
            SwiftUI.Group {
                if let call {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(spacing: 12) {
                            call
                            write
                        }
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) {
                                call
                                write.fixedSize(horizontal: true, vertical: false)
                            }
                            VStack(spacing: 12) {
                                call
                                write
                            }
                        }
                    }
                } else {
                    write
                }
            }
            .padding(.top, 12)
        } else if let call {
            call.padding(.top, 12)
        }
    }
}

/// The text of a problem, and the ways out of it.
private struct CallHomeProblemView: View {
    let problem: CallHomeProblem
    let reception: PhoneNumber?
    let tryAgain: () -> Void
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 12) {
            Text(problem.text)
                .font(.regular17)
                .foregroundStyle(Color.textDarkest)
                .multilineTextAlignment(.center)
            ReceptionView(phone: reception)
                .padding(.top, 12)
            if problem.canTryAgain {
                Button(action: tryAgain) {
                    Text("Retry", bundle: .teacher)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(MainButtonStyle(kind: .pale, height: 56))
                .identifier("CallHome.retryButton")
            }
        }
        .padding(.horizontal, 24)
    }
}

/// The usual ring, and the way to the reception if it takes long.
private struct CallHomeWaitView: View {
    let reception: PhoneNumber?
    @StateObject private var wait = CallHomeWait()

    var body: some View {
        VStack(spacing: 24) {
            ProgressView()
                .progressViewStyle(.indeterminateCircle())
                .tellsWhenSlow()
            if wait.isLong { ReceptionView(phone: reception) }
        }
        .padding(.horizontal, 24)
        .onAppear(perform: wait.start)
        .onDisappear(perform: wait.stop)
    }
}

private struct ReceptionView: View {
    let phone: PhoneNumber?
    /// See `PhoneCaller.way`.
    let isOnlyWay: Bool
    let willCall: () -> Void
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private let caller = PhoneCaller()

    init(phone: PhoneNumber?, isOnlyWay: Bool = true, willCall: @escaping () -> Void = {}) {
        self.phone = phone
        self.isOnlyWay = isOnlyWay
        self.willCall = willCall
    }

    var body: some View {
        switch caller.way(toReception: phone, isOnlyWay: isOnlyWay) {
        case .button:
            CallButton(
                title: Text("Call Reception", bundle: .teacher),
                kind: isOnlyWay ? .main : .quiet
            ) {
                willCall()
                caller.action(for: phone)?()
            }
        case .number where !isOnlyWay:
            likeContact
        case .number, .words:
            VStack(spacing: 8) {
                Text("Contact the reception.", bundle: .teacher)
                    .font(.regular17)
                    .foregroundStyle(Color.textDarkest)
                    .multilineTextAlignment(.center)
                if let phone { PhoneNumberText(phone: phone) }
            }
        case .nothing:
            SwiftUI.EmptyView()
        }
    }

    /// Without a button the reception is one more number to read, so it stands in the list as the contacts do.
    private var likeContact: some View {
        VStack(alignment: .leading, spacing: 26) {
            AUI.Divider()
            VStack(alignment: .leading, spacing: 2) {
                Text("Reception", bundle: .teacher)
                    .font(.semibold20)
                    .foregroundStyle(Color.textDarkest)
                    .accessibilityAddTraits(.isHeader)
                if let phone {
                    PhoneNumberText(phone: phone)
                        .padding(.top, 8)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // With the space of the page above it, the same distance as between two contacts.
        .padding(.top, 10)
    }
}

/// Always on one line: a number in two parts is easy to read or to dial wrong.
private struct PhoneNumberText: View {
    let phone: PhoneNumber
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Text(phone.text)
            .font(.regular20)
            .foregroundStyle(Color.textDarkest)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            // Only the person copies it. The copy is the system's own, so the app cannot keep it from their other devices.
            .textSelection(.enabled)
    }
}

/// Pale also for the first contact, so that nobody takes it for the button to call.
private struct WriteButton: View {
    let name: String
    let isAsking: Bool
    let action: () -> Void
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                // The ring takes the place of the sign, so nothing moves.
                Image(systemName: "bubble")
                    .opacity(isAsking ? 0 : 1)
                    .overlay { if isAsking { ProgressView() } }
                    .accessibilityHidden(true)
                Text("Write", bundle: .teacher)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(MainButtonStyle(kind: .pale, height: 56))
        .accessibilityLabel(Text("Write to \(name)", bundle: .teacher))
        .identifier("CallHome.writeButton")
    }
}

private struct CallButton: View {
    let title: Text
    let kind: MainButtonStyle.Kind
    let action: () -> Void
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "phone.fill")
                    .imageScale(kind == .quiet ? .small : .medium)
                    .accessibilityHidden(true)
                title
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(MainButtonStyle(kind: kind, height: kind == .quiet ? 50 : 56))
        .identifier("CallHome.callButton")
    }
}
