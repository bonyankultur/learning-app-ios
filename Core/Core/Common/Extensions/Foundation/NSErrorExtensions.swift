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

import Foundation

extension NSError {
    public struct Constants {
        public static let domain = "com.instructure"
        public static let internalError = "Internal Error"
    }

    public static func internalError(code: Int = 0) -> NSError {
        return instructureError(Constants.internalError)
    }

    public static func instructureError(_ errorMsg: String, code: Int = 0) -> NSError {
        return NSError(domain: Constants.domain, code: code, userInfo: [NSLocalizedDescriptionKey: errorMsg])
    }

    // MARK: - No answer

    private static let isNoAnswerKey = "isNoAnswer"

    /// For a person, when the server or the network is away.
    public static var noAnswerText: String {
        String(localized: "Could not connect. Try again in a while.", bundle: .core)
    }

    /// Another computer on the way can answer for a server that is away. Such an answer is no answer of the school.
    static func isNoAnswer(_ response: URLResponse?) -> Bool {
        guard let status = (response as? HTTPURLResponse)?.statusCode else { return false }
        return [502, 503, 504].contains(status) || (520...530).contains(status)
    }

    /// It keeps the code of the response, because other places decide by it.
    static func noAnswer(_ response: URLResponse?) -> NSError {
        NSError(domain: Constants.domain, code: errorCodeForHttpResponse(response), userInfo: [
            NSLocalizedDescriptionKey: noAnswerText,
            isNoAnswerKey: true
        ])
    }

    private static let hasServerFailedKey = "hasServerFailed"

    static func refused(_ message: String, by response: URLResponse?) -> NSError {
        var userInfo: [String: Any] = [NSLocalizedDescriptionKey: message]
        // Some computers on the way use other numbers from 501 to 599 for "no answer".
        if (response as? HTTPURLResponse)?.statusCode == 500 { userInfo[hasServerFailedKey] = true }
        return NSError(domain: Constants.domain, code: errorCodeForHttpResponse(response), userInfo: userInfo)
    }

    /// The server of the school itself has answered that something went wrong there. Its code is not enough to know: other answers have the
    /// same one.
    var hasServerFailed: Bool { userInfo[Self.hasServerFailedKey] as? Bool == true }

    /// The status alone says if a server has taken a file. The body can be a web page, XML or empty, and it has no words for a person.
    /// - returns: Nil if the server has the file, or if it leads to another address.
    static func refusedUpload(_ response: URLResponse?) -> NSError? {
        guard let status = (response as? HTTPURLResponse)?.statusCode, !(200..<400).contains(status) else { return nil }
        if isNoAnswer(response) { return noAnswer(response) }
        return instructureError(Constants.internalError, code: errorCodeForHttpResponse(response))
    }

    /// The request did not get through, or the answer did not.
    var isNetworkAway: Bool {
        // The same domain has errors of files on the phone, so only these belong to the network.
        let networkCodes = [
            NSURLErrorNotConnectedToInternet, NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost, NSURLErrorCannotFindHost,
            NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed, NSURLErrorSecureConnectionFailed, NSURLErrorDataNotAllowed,
            NSURLErrorInternationalRoamingOff, NSURLErrorCallIsActive, NSURLErrorBadServerResponse
        ]
        return domain == NSURLErrorDomain && networkCodes.contains(code)
    }

    var isNoAnswer: Bool {
        isNetworkAway || userInfo[Self.isNoAnswerKey] as? Bool == true
    }

    public static func errorCodeForHttpResponse(_ response: URLResponse?) -> Int {
        guard let response = response as? HTTPURLResponse else {
            return 0
        }
        let status = response.statusCode
        switch status {
        case 400: return HttpError.badRequest
        case 401: return HttpError.unauthorized
        case 403: return HttpError.forbidden
        case 404: return HttpError.notFound
        case 413: return HttpError.tooLarge
        case 429: return HttpError.tooManyRequests
        default: return HttpError.unexpected
        }
    }

    public var shouldRecordInCrashlytics: Bool {
        switch (domain, code) {
        case
            (NSCocoaErrorDomain, 13), // NSCocoaErrorDomain 13 NSUnderlyingException: error during SQL execution : database or disk is full
            (NSURLErrorDomain, NSURLErrorNotConnectedToInternet),
            (NSURLErrorDomain, NSURLErrorTimedOut),
            (NSURLErrorDomain, NSURLErrorNetworkConnectionLost),
            (NSURLErrorDomain, NSURLErrorDataNotAllowed):
            return false
        default:
            return true
        }
    }
}
