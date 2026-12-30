//
// This file is part of Canvas.
// Copyright (C) 2022-present  Instructure, Inc.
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

/// Tells iOS when the app has done its work for the uploads that have ended.
///
/// iOS lets the app sleep after that. So it must not hear it before all answers have come and no hand-in is on its way to the server. But iOS ends an
/// app that never says it, for example because no database knows the file. So it always hears it in time.
public final class BackgroundSessionCompletion {
    /// iOS gives about thirty seconds. A hand-in that needs longer has asked for its own time, see `BackgroundActivity`.
    public static let longestWait: TimeInterval = 20

    /// Called on the main thread when the last hand-in has ended and iOS waits for nothing.
    var didBecomeIdle: (() -> Void)?
    /// True while iOS waits, or while a hand-in is on its way.
    var isBusy: Bool { lock.withLock { runningCount > 0 || !waiting.isEmpty } }

    /// True while iOS waits and has not given all its answers. Without a connection they do not come.
    var needsConnection: Bool { lock.withLock { !waiting.isEmpty && !hasAllAnswers } }

    private let longestWait: TimeInterval
    private let lock = NSLock()
    private var waiting: [(id: Int, completion: () -> Void)] = []
    private var newestID = 0
    private var hasAllAnswers = false
    private var runningCount = 0

    public init(longestWait: TimeInterval = BackgroundSessionCompletion.longestWait) {
        self.longestWait = longestWait
    }

    /// - parameters:
    ///   - completion: The one of iOS. Called one time, on the main thread.
    public func add(_ completion: @escaping () -> Void) {
        let id = lock.withLock { () -> Int in
            newestID += 1
            waiting.append((newestID, completion))
            hasAllAnswers = false
            return newestID
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + longestWait) { [self] in
            let late = lock.withLock { () -> (() -> Void)? in
                waiting.firstIndex { $0.id == id }.map { waiting.remove(at: $0).completion }
            }
            guard let late else { return }
            late()
            endIfPossible()
        }
    }

    /// iOS has given the app all that it had.
    func didGetAllAnswers() {
        lock.withLock { hasAllAnswers = true }
        endIfPossible()
    }

    /// Call it when an upload has ended and the app begins to work with it.
    func begin() -> Work {
        lock.withLock { runningCount += 1 }
        return Work { [self] in
            lock.withLock { runningCount -= 1 }
            endIfPossible()
        }
    }

    private func endIfPossible() {
        DispatchQueue.main.async { [self] in
            let ended = lock.withLock { () -> [() -> Void]? in
                guard runningCount == 0, waiting.isEmpty || hasAllAnswers else { return nil }
                defer { waiting = [] }
                return waiting.map(\.completion)
            }
            guard let ended else { return }
            ended.forEach { $0() }
            didBecomeIdle?()
        }
    }

    /// A hand-in can end in two ways: it is done, or iOS stops it.
    final class Work {
        private let lock = NSLock()
        private var didEnd: (() -> Void)?

        fileprivate init(didEnd: @escaping () -> Void) {
            self.didEnd = didEnd
        }

        func end() {
            let didEnd = lock.withLock { () -> (() -> Void)? in
                defer { self.didEnd = nil }
                return self.didEnd
            }
            didEnd?()
        }
    }
}
