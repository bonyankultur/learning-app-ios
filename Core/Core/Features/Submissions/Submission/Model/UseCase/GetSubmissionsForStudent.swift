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
import CoreData

public class GetSubmissionsForStudent: CollectionUseCase {
    public typealias Model = Submission
    public typealias Response = Request.Response

    public let cacheKey: String?
    public let request: GetSubmissionsForStudentRequest
    public var scope: Scope
    private let replaced = ReplacedSubmissions()
    private var askedAt: Int?

    init(context: Context, studentID: String) {
        cacheKey = "\(context.pathComponent)/students/\(studentID)/submissions"
        request = GetSubmissionsForStudentRequest(context: context, studentID: studentID)
        var predicates = [NSPredicate]()
        if context.contextType == .course {
            // The answer is about this course only, so the hand-ins in the others must stay.
            predicates.append(NSCompoundPredicate(orPredicateWithSubpredicates: [
                NSPredicate(key: #keyPath(Submission.assignment.courseID), equals: context.id),
                NSPredicate(format: "%K == nil", #keyPath(Submission.assignment))
            ]))
        }
        scope = Scope(
            predicate: NSCompoundPredicate(andPredicateWithSubpredicates: predicates + [
                NSPredicate(key: #keyPath(Submission.userID), equals: studentID),
                NSPredicate(key: #keyPath(Submission.isLatest), equals: true)
            ]),
            order: [
                NSSortDescriptor(key: #keyPath(Submission.gradedAt), ascending: false, selector: #selector(NSDate.compare(_:)))
            ]
        )
    }

    public func makeRequest(environment: AppEnvironment, completionHandler: @escaping RequestCallback) {
        askedAt = SavedMatrices.ask()
        environment.api.makeRequest(request, callback: completionHandler)
    }

    public func reset(context: NSManagedObjectContext) {
        replaced.begin()
    }

    public func write(response: [APISubmission]?, urlResponse: URLResponse?, to client: NSManagedObjectContext) {
        replaced.save(
            response ?? [],
            askedAt: askedAt,
            replacing: scope.predicate,
            isLastPage: urlResponse.flatMap { getNext(from: $0) } == nil,
            in: client
        )
    }
}
