//
// This file is part of Canvas.
// Copyright (C) 2023-present  Instructure, Inc.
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

import BackgroundTasks

public struct BackgroundProcessingInteractor {
    private let scheduler: CoreBGTaskScheduler
    private static var ElapsedTimeFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.zeroFormattingBehavior = .pad
        formatter.allowedUnits = [.hour, .minute, .second]
        return formatter
    }()

    public init(scheduler: CoreBGTaskScheduler) {
        self.scheduler = scheduler
    }

    public func register(taskID: String) {
        let isRegistered = scheduler.register(forTaskWithIdentifier: taskID,
                                              using: nil) { backgroundTask in
            guard let task = BackgroundProcessingAssembly.resolveTask(for: backgroundTask.identifier) else {
                RemoteLogger.shared.logError(name: "Background task ID \(taskID) couldn't be resolved to a task.")
                backgroundTask.setTaskCompleted(success: true)
                return
            }

            let startTime = Date()

            RunningBackgroundTask.start(task, for: backgroundTask, taskID: taskID) {
                RemoteLogger.shared.logError(name: "Background task \(taskID) expired.",
                                          reason: "Sync time: \(Self.ElapsedTimeFormatter.string(from: startTime, to: Date()) ?? "unknown")")
            }
        }

        if !isRegistered {
            RemoteLogger.shared.logError(name: "Failed to register background task \(taskID).")
        }
    }

    public func schedule(task: BGTaskRequest) {
        do {
            try scheduler.submit(task)
        } catch(let error) {
            RemoteLogger.shared.logError(name: "Failed to schedule background task \(task.identifier).", reason: error.localizedDescription)
        }
    }

    /// Ends a task that is running now, as the system does it when the time is over. It does nothing if no such task runs. Call it on the
    /// main thread. The task has ended when it returns.
    public func stop(taskID: String) {
        RunningBackgroundTask.stop(taskID: taskID)
    }

    public func cancel(taskID: String) {
        scheduler.cancel(taskRequestWithIdentifier: taskID)
    }
}

/// A task can end by itself, by the system or by the app, and two of them can come together. The system must hear about one end only.
private final class RunningBackgroundTask {
    private static let listLock = NSLock()
    /// The last task of each name. A stopped one stays here until the next one starts, because parts of it can still be at work.
    private static var tasks: [String: RunningBackgroundTask] = [:]

    private let task: BackgroundTask
    private let systemTask: CoreBGTask
    private let endLock = NSLock()
    private var hasEnded = false

    private init(task: BackgroundTask, systemTask: CoreBGTask) {
        self.task = task
        self.systemTask = systemTask
    }

    static func start(_ task: BackgroundTask, for systemTask: CoreBGTask, taskID: String, didExpire: @escaping () -> Void) {
        let running = RunningBackgroundTask(task: task, systemTask: systemTask)
        listLock.withLock { tasks[taskID] = running }
        // The system calls from a thread of its own. All ends come on the main thread, so that one of them is complete before the next
        // one asks, and before the app opens an account or a page.
        systemTask.expirationHandler = {
            performUIUpdate {
                running.end(success: false) {
                    didExpire()
                    task.cancel()
                }
            }
        }
        task.start {
            performUIUpdate { running.end(success: true) {} }
        }
    }

    /// Call it on the main thread. The work of `cancel()` is done when it returns.
    static func stop(taskID: String) {
        let running = listLock.withLock { tasks[taskID] }
        running?.end(success: false) {
            running?.task.cancel()
        }
    }

    private func end(success: Bool, _ lastWork: () -> Void) {
        let isFirst = endLock.withLock {
            defer { hasEnded = true }
            return !hasEnded
        }
        guard isFirst else { return }
        systemTask.expirationHandler = nil
        lastWork()
        systemTask.setTaskCompleted(success: success)
    }
}
