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

/// Somebody to call when something has happened to a pupil. It lives only as long as the page that shows it.
struct EmergencyContact: Decodable, Equatable {
    let order: Int
    let name: String
    /// A word of the server. It can have words that this app does not know yet.
    let relation: String?
    let mobile: String?
    /// Set only if the server knows for sure that this person is a guardian of the pupil now. Nobody may be found by name, number or place in the
    /// list: a message about a child could reach a wrong person.
    var canvasUserID: String?

    enum CodingKeys: String, CodingKey {
        case order, name, relation, mobile
        case canvasUserID = "canvas_user_id"
    }

    struct Answer: Decodable {
        let contacts: [EmergencyContact]

        enum CodingKeys: String, CodingKey {
            case contacts = "emergency_contacts"
        }
    }

    var firstName: String { Self.firstName(of: name) }
    var phone: PhoneNumber? { mobile.map { PhoneNumber($0) } }

    var relationText: String? {
        switch relation {
        case "mother": String(localized: "Mother", bundle: .teacher)
        case "father": String(localized: "Father", bundle: .teacher)
        case "grandparent": String(localized: "Grandparent", bundle: .teacher)
        case "sibling": String(localized: "Sibling", bundle: .teacher)
        case "aunt_or_uncle": String(localized: "Aunt or uncle", bundle: .teacher)
        default: nil
        }
    }

    static func firstName(of name: String) -> String {
        name.split(separator: " ").first.map(String.init) ?? name
    }
}

extension EmergencyContact {

    /// An account that the app cannot read is no account. It must never take the numbers to call away.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        order = try container.decode(Int.self, forKey: .order)
        name = try container.decode(String.self, forKey: .name)
        relation = try container.decodeIfPresent(String.self, forKey: .relation)
        mobile = try container.decodeIfPresent(String.self, forKey: .mobile)
        let id = try? container.decode(String.self, forKey: .canvasUserID)
        canvasUserID = id.flatMap { $0.wholeMatch(of: #/[0-9]+/#) == nil ? nil : $0 }
    }
}

struct PhoneNumber: Equatable {
    /// As people write it. Swedish mobile numbers have a form of their own, and all others stay as they came.
    let text: String
    /// Nil if it is more than a plus and digits. Other signs can do other things than call.
    let callURL: URL?

    init(_ number: String) {
        let isPlain = number.wholeMatch(of: #/\+[0-9]{6,15}/#) != nil
        callURL = isPlain ? URL(string: "tel:" + number) : nil
        text = number.wholeMatch(of: #/\+46(7[0-9])([0-9]{3})([0-9]{2})([0-9]{2})/#).map { "0\($0.1)-\($0.2) \($0.3) \($0.4)" } ?? number
    }
}
