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

import Combine
import Core
import UIKit

struct CallHomePupil: Hashable {
    let id: String
    let name: String

    var firstName: String { EmergencyContact.firstName(of: name) }
}

/// Why there is nobody to call. The reception is the way out of each of them.
enum CallHomeProblem: Equatable {
    case noContacts(firstName: String)
    case offline
    case refused(firstName: String)
    case failed
    case noPupils

    var text: String {
        switch self {
        case .noContacts(let name): String(localized: "There are no contacts for \(name).", bundle: .teacher)
        case .offline: String(localized: "The contacts can not be shown without the internet.", bundle: .teacher)
        case .refused(let name): String(localized: "You can not see the contacts for \(name).", bundle: .teacher)
        case .failed: String(localized: "The contacts could not be loaded.", bundle: .teacher)
        case .noPupils: String(localized: "There are no students in this group.", bundle: .teacher)
        }
    }

    var canTryAgain: Bool { self == .offline || self == .failed }
}

/// Calls somebody. An iPad cannot, and then the number stands there without a button.
struct PhoneCaller {
    var canCall: () -> Bool = { URL(string: "tel:+46").map { UIApplication.shared.canOpenURL($0) } ?? false }
    var open: (URL) -> Void = { UIApplication.shared.open($0) }

    /// - returns: Nil if there can be no button.
    func action(for phone: PhoneNumber?) -> (() -> Void)? {
        guard let url = phone?.callURL, canCall() else { return nil }
        return { open(url) }
    }
}

enum ReceptionWay: Equatable {
    case button
    /// The device cannot call, so the number stands there.
    case number
    /// Nobody has told the app the number.
    case words
    case nothing
}

extension PhoneCaller {
    /// - parameters:
    ///   - isOnlyWay: False under the contacts. There the reception is one more way, and without a number it has nothing to say.
    func way(toReception phone: PhoneNumber?, isOnlyWay: Bool) -> ReceptionWay {
        if action(for: phone) != nil { return .button }
        if phone != nil { return .number }
        return isOnlyWay ? .words : .nothing
    }
}

/// Nobody has to wait for the contacts: after some seconds the way to the reception is there too.
final class CallHomeWait: ObservableObject {
    @Published private(set) var isLong = false
    private let limit: TimeInterval
    private var timer: Timer?

    init(limit: TimeInterval = 10) {
        self.limit = limit
    }

    func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: limit, repeats: false) { [weak self] _ in self?.isLong = true }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isLong = false
    }
}

/// The people to call for one pupil. They are asked for when the page opens, and forgotten when it closes.
final class EmergencyContactsViewModel: ObservableObject {
    enum State: Equatable {
        case loading
        case contacts([EmergencyContact])
        case problem(CallHomeProblem)
    }

    @Published private(set) var state = State.loading
    let pupil: CallHomePupil

    private let session: RollCallSession
    private let isOffline: () -> Bool
    /// The page can be gone, or have asked again, before an answer comes.
    private var loadCount = 0
    private var isOpen = false

    init(pupil: CallHomePupil, session: RollCallSession, isOffline: @escaping () -> Bool) {
        self.pupil = pupil
        self.session = session
        self.isOffline = isOffline
    }

    func pageDidAppear() {
        guard !isOpen else { return }
        isOpen = true
        load()
    }

    func pageDidDisappear() {
        isOpen = false
        loadCount += 1
        state = .loading
    }

    func load() {
        state = .loading
        loadCount += 1
        let load = loadCount
        session.fetchEmergencyContacts(studentID: pupil.id) { [weak self] result in
            guard let self, loadCount == load else { return }
            switch result {
            case .success(let contacts):
                state = contacts.isEmpty ? .problem(.noContacts(firstName: pupil.firstName)) : .contacts(contacts)
            case .failure(.refused):
                state = .problem(.refused(firstName: pupil.firstName))
                session.report(.attendanceContacts)
            case .failure:
                state = .problem(isOffline() ? .offline : .failed)
                session.report(.attendanceContacts)
            }
        }
    }
}
