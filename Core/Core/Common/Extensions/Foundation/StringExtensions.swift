//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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

import CryptoKit
import Foundation

extension String {
    public var removingXMLEscaping: String {
        let xmlChars = [
            "&lt;": "<",
            "&gt;": ">",
            "&amp;": "&",
            "&apos;": "'",
            "&quot;": "\""
        ]
        var result = self

        for (escaped, original) in xmlChars {
            result = result.replacingOccurrences(of: escaped, with: original, options: .caseInsensitive)
        }

        return result
    }

    public var containsNumber: Bool {
        return unicodeScalars.contains { char in
            CharacterSet.decimalDigits.contains(char)
        }
    }

    public var containsLetter: Bool {
        return unicodeScalars.contains { char in
            CharacterSet.letters.contains(char)
        }
    }

    /// - returns: True if the receiver string only contains decimal digits or if the string is empty.
    public var containsOnlyNumbers: Bool {
        unicodeScalars.allSatisfy { CharacterSet.decimalDigits.contains($0) }
    }

    public var isNotEmpty: Bool {
        !isEmpty
    }

    public func isNotEmptyOrBlank() -> Bool {
        trimmed().isNotEmpty
    }

    /**
     Converts a `String` to a `Bool` value.
     Returns `false` if the `String` value does not contain any valid `Bool` representation. It uses `NSString`'s `boolValue` property which can convert nums, characters, strings to bool values.
     */
    public var boolValue: Bool {
        return (self as NSString).boolValue
    }

    /// API expects US formatted numbers, which use "." as decimal separator, but users may use a different separator.
    /// For example keyboard provides a localized separator.
    public var doubleValueByFixingDecimalSeparator: Double? {
        number(writtenIn: .current)
    }

    /// Takes the dot in each language, and also the separator of the given one. One comma without a dot is always the decimal sign: a phone can
    /// have the region US while its person writes "2,5", and that must never become 25. So a field shows no separators of thousands.
    public func number(writtenIn locale: Locale) -> Double? {
        if let value = Double(self) {
            return value
        }

        let parts = components(separatedBy: ",")
        if parts.count == 2, !contains("."), let value = Double(parts.joined(separator: ".")) {
            return value
        }
        // "1,000,000" is a number in English, and "2,,5" is a slip.
        if parts.count > 2, parts.dropFirst().contains(where: { $0.prefix { $0 != "." }.count != 3 }) {
            return nil
        }

        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = locale
        return formatter.number(from: self)?.doubleValue
    }

    /// For a field where a person can change the number, see `number(writtenIn:)`.
    public func withoutThousandsSeparators(locale: Locale = .current) -> String {
        guard containsNumber, let separator = locale.groupingSeparator else { return self }
        return replacingOccurrences(of: separator, with: "")
    }

    public var nilIfEmpty: String? {
        self.isEmpty ? nil : self
    }

    public func trimmed() -> String {
        return trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func asFormat(for arguments: any CVarArg...) -> String {
        return String(format: self, arguments)
    }

    /// Returns a range that covers the whole string.
    public var nsRange: NSRange {
        NSRange(location: 0, length: count)
    }

    public func extractiFrames() -> [String] {
        // swiftlint:disable:next force_try
        let iframePattern = try! NSRegularExpression(
            pattern: "<iframe[\\s\\S]*?</iframe>"
        )

        return iframePattern
            .matches(in: self, range: nsRange)
            .compactMap {
                guard let stringRange = Range($0.range, in: self) else {
                    return nil
                }
                return String(self[stringRange])
            }
    }

    public func dataWithError(
        using encoding: String.Encoding,
        allowLossyConversion: Bool = false
    ) throws -> Data {
        guard let data = self.data(using: encoding, allowLossyConversion: allowLossyConversion) else {
            throw NSError.instructureError("Failed to convert string to data using encoding \(encoding).")
        }
        return data
    }

    /// - returns: A new string without the given prefix. If the string doesn't have the given prefix this method will return the unmodified string.
    public func deletingPrefix(_ prefix: String) -> String {
        guard hasPrefix(prefix) else { return self }
        return String(dropFirst(prefix.count))
    }

    public func sha256() -> String {
        let inputData = Data(utf8)
        let hashedData = SHA256.hash(data: inputData)
        return hashedData.map { String(format: "%02x", $0) }.joined()
    }

    public var isLocalizedNA: Bool {
        self == String(localized: "N/A", bundle: .core)
    }
}

public extension Array<String?> {
    func joined(separator: String = "") -> String {
        compactMap { $0 }.joined(separator: separator)
    }

    func accessibilityJoined() -> String {
        compactMap { $0 }.joined(separator: ", ")
    }
}

extension ReferenceWritableKeyPath {
    public var string: String {
        NSExpression(forKeyPath: self).keyPath
    }
}

extension String? {
    public var isNilOrEmpty: Bool {
        guard let self else {
            return true
        }
        return self.isEmpty
    }
}

extension String {
    public var doubleValue: Double? {
        StringFormatUtils.numberFormatter.number(from: self)?.doubleValue
    }

    public var urlQuerySafePercentEncoded: String? {
        addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
    }

    public func asURLPathWithQuery(_ queryItems: [URLQueryItem]) -> String {
        var components = URLComponents()
        components.path = self
        components.queryItems = queryItems
        return components.string ?? self
    }

    /// For a name directly before the full stop of a sentence. "Hamza G." has one of its own, and two look like a fault.
    public var withoutFullStop: String {
        hasSuffix(".") ? String(dropLast()) : self
    }

    public func replacingPathComponent(of value: String, with newValue: String) -> String {
        var components = components(separatedBy: "/")
        for i in components.indices where components[i] == value {
            components[i] = newValue
        }
        return components.joined(separator: "/")
    }
}

private enum StringFormatUtils {
    static let numberFormatter = NumberFormatter()
}
