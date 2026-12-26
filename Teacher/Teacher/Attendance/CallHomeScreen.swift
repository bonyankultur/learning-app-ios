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
    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        NavigationStack {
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
                }
        }
        .keepsContentPrivate()
        .losesNothingWhenClosed()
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
                VStack(alignment: .leading, spacing: 26) {
                    ForEach(contacts, id: \.order) { contact in
                        if contact != contacts.first { AUI.Divider() }
                        row(contact, isFirst: contact == contacts.first)
                    }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                Text("It is saved that you have opened the contacts.", bundle: .teacher)
                    .font(.regular13)
                    .foregroundStyle(Color.textDark)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(Color.backgroundLightest)
            }
        }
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
                Text(phone.text)
                    .font(.regular20)
                    .foregroundStyle(Color.textDarkest)
                    .textSelection(.enabled)
                    .padding(.top, 8)
            }
            if let call = caller.action(for: contact.phone) {
                CallButton(title: Text("Call \(contact.firstName)", bundle: .teacher), isPale: !isFirst, action: call)
                    .padding(.top, 12)
            }
        }
    }
}

/// The text of a problem, and the ways out of it.
private struct CallHomeProblemView: View {
    let problem: CallHomeProblem
    let reception: PhoneNumber?
    let tryAgain: () -> Void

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
                .buttonStyle(MainButtonStyle(isPale: true, height: 56))
                .identifier("CallHome.retryButton")
            }
        }
        .padding(.horizontal, 24)
    }
}

/// The usual ring. Nobody has to wait for it: after some seconds the way to the reception is there too.
private struct CallHomeWaitView: View {
    let reception: PhoneNumber?
    @State private var isSlow = false

    var body: some View {
        VStack(spacing: 24) {
            ProgressView()
                .progressViewStyle(.indeterminateCircle())
                .tellsWhenSlow()
            if isSlow { ReceptionView(phone: reception) }
        }
        .padding(.horizontal, 24)
        .task {
            // It is cancelled when the ring goes away.
            guard (try? await Task.sleep(for: .seconds(10))) != nil else { return }
            withAnimation { isSlow = true }
        }
    }
}

private struct ReceptionView: View {
    let phone: PhoneNumber?

    var body: some View {
        if let call = PhoneCaller().action(for: phone) {
            CallButton(title: Text("Call Reception", bundle: .teacher), isPale: false, action: call)
        } else {
            VStack(spacing: 8) {
                Text("Contact the reception.", bundle: .teacher)
                    .font(.regular17)
                if let phone {
                    Text(phone.text)
                        .font(.regular20)
                        .textSelection(.enabled)
                }
            }
            .foregroundStyle(Color.textDarkest)
            .multilineTextAlignment(.center)
        }
    }
}

private struct CallButton: View {
    let title: Text
    let isPale: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "phone.fill")
                    .accessibilityHidden(true)
                title
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(MainButtonStyle(isPale: isPale, height: 56))
        .identifier("CallHome.callButton")
    }
}
