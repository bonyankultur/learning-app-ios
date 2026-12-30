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

import Combine
import CoreData
import SwiftUI
import UIKit

public final class FileUploadNotificationCardListViewModel: ObservableObject {
    public typealias TryAgain = (_ id: NSManagedObjectID, _ overNewer: Bool, _ completion: @escaping (SharedHandInTry) -> Void) -> Void

    // MARK: - Dependencies

    private let environment: AppEnvironment

    // MARK: - Inputs

    public private(set) var sceneDidBecomeActive = PassthroughSubject<Void, Never>()

    // MARK: - Outputs

    @Published public private(set) var items: [FileUploadNotificationCardItemViewModel] = []

    // MARK: - Private properties

    /**
     When an upload happens we force refresh quite often the view context to get changes made by out-of-process activities,
     so we use this local context to avoid refreshing the whole app each time.
     */
    private let localViewContext: NSManagedObjectContext
    private lazy var fileSubmissions: Store<LocalUseCase<FileSubmission>> = {
        let scope = Scope(
            predicate: NSPredicate(format: "%K == false", #keyPath(FileSubmission.isHiddenOnDashboard)),
            order: []
        )
        let useCase = LocalUseCase<FileSubmission>(scope: scope)
        return Store(env: environment, context: localViewContext, useCase: useCase) { [weak self] in
            self?.update()
        }
    }()

    private lazy var fileUploadItems: Store<LocalUseCase<FileUploadItem>> = {
        let scope = Scope(
            predicate: NSPredicate(format: "%K == false", #keyPath(FileUploadItem.fileSubmission.isHiddenOnDashboard)),
            order: []
        )
        let useCase = LocalUseCase<FileUploadItem>(scope: scope)
        return Store(env: environment, context: localViewContext, useCase: useCase) { [weak self] in
            self?.update()
        }
    }()

    private var subscriptions = Set<AnyCancellable>()
    private let tryAgain: TryAgain
    /// The server is asked first, and the database does not know of the new try before that.
    private var runningTries: Set<NSManagedObjectID> = []
    private var answers: [NSManagedObjectID: SharedHandInTry] = [:]

    // MARK: - Init

    /// - parameters:
    ///   - tryAgain: See `SharedHandInReceiver.tryAgain`.
    public init(
        environment: AppEnvironment = .shared,
        tryAgain: TryAgain? = nil
    ) {
        self.environment = environment
        self.tryAgain = tryAgain ?? { [unowned environment] in environment.sharedHandInReceiver.tryAgain($0, overNewer: $1, completion: $2) }
        self.localViewContext = {
            let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
            context.persistentStoreCoordinator = environment.database.persistentStoreCoordinator
            context.automaticallyMergesChangesFromParent = true
            return context
        }()

        refreshSubmissions()

        sceneDidBecomeActive
            .sink { [weak fileSubmissions, weak fileUploadItems, weak localViewContext] in
                localViewContext?.forceRefreshAllObjects()
                try? fileSubmissions?.forceFetchObjects()
                try? fileUploadItems?.forceFetchObjects()
            }
            .store(in: &subscriptions)

        InterprocessNotificationCenter.shared
            .subscribe(forName: NSPersistentStore.InterProcessNotifications.didModifyExternally)
            .sink(
                receiveCompletion: { _ in },
                receiveValue: { [weak fileSubmissions, weak fileUploadItems, weak localViewContext] in
                    localViewContext?.forceRefreshAllObjects()
                    try? fileSubmissions?.forceFetchObjects()
                    try? fileUploadItems?.forceFetchObjects()
                }
            )
            .store(in: &subscriptions)

        // The app can have opened the account once more, and then it writes through another object for the same database.
        InterprocessNotificationCenter.shared
            .subscribe(forName: NSPersistentStore.InterProcessNotifications.didWriteLocally)
            .throttle(for: .seconds(1), scheduler: DispatchQueue.main, latest: true)
            .sink(receiveCompletion: { _ in }, receiveValue: { [weak self] in
                guard let self, self.environment.database.persistentStoreCoordinator !== localViewContext.persistentStoreCoordinator else { return }
                localViewContext.forceRefreshAllObjects()
                try? fileSubmissions.forceFetchObjects()
                try? fileUploadItems.forceFetchObjects()
            })
            .store(in: &subscriptions)
    }

    private func refreshSubmissions() {
        fileSubmissions.refresh()
        fileUploadItems.refresh()
    }

    private func update() {
        items = fileSubmissions.map { submission in
            createFileUploadNotificationCardItemViewModel(for: submission)
        }
    }

    /// The failed hand-in has not cost one. Nil if there is no limit, or if the app does not have the assignment.
    private func attemptText(of handIn: FileSubmission) -> String? {
        let assignment: Assignment? = localViewContext.first(where: (\Assignment.id).string, equals: handIn.assignmentID)
        guard let assignment, assignment.allowedAttempts > 0 else { return nil }
        return String(localized: "If you hand in, it counts as an attempt.", bundle: .core)
    }

    private func tryAgainDidTap(_ id: NSManagedObjectID) {
        guard runningTries.insert(id).inserted else { return }
        let overNewer = answers[id] == .newerSubmission
        answers[id] = nil
        update()
        UIAccessibility.announce(FileUploadNotificationCardItemViewModel.State.uploading.text)
        tryAgain(id, overNewer) { [weak self] answer in
            guard let self else { return }
            // Another object for the same database can have written it.
            localViewContext.forceRefreshAllObjects()
            runningTries.remove(id)
            answers[id] = answer
            update()
            if let text = answer == .hasArrived ? FileUploadNotificationCardItemViewModel.State.success.text : answer.text {
                // The button has another name now.
                let title = answer == .newerSubmission ? items.first { $0.id == id }?.tryAgainTitle : nil
                UIAccessibility.announce([text, title].compactMap { $0 }.joined(separator: " "))
            }
        }
    }

    private func calculateProgress(for submission: FileSubmission) -> Float? {
        guard submission.state == .uploading || submission.state == .waiting else { return nil }
        let totalSize = submission.totalSize
        guard totalSize > 0 else { return 0 }
        return Float(submission.totalUploadedSize) / Float(totalSize)
    }

    private func getNotificationCardItemState(
        from state: FileSubmission.State
    ) -> FileUploadNotificationCardItemViewModel.State {
        switch state {
        case .waiting, .uploading: return .uploading
        case .failedUpload, .failedSubmission: return .failure
        case .submitted: return .success
        }
    }

    private func createFileUploadNotificationCardItemViewModel(
        for submission: FileSubmission
    ) -> FileUploadNotificationCardItemViewModel {
        let id = submission.objectID
        let state = runningTries.contains(id) ? .uploading : getNotificationCardItemState(from: submission.state)
        let canTryAgain = state == .failure && answers[id]?.canBeTriedAgain != false
        return FileUploadNotificationCardItemViewModel(
            id: id,
            assignmentName: submission.assignmentName,
            courseID: submission.courseID,
            assignmentID: submission.assignmentID,
            progress: calculateProgress(for: submission),
            state: state,
            isHiddenByUser: submission.isHiddenOnDashboard,
            cardDidTap: { [weak self] submissionID, viewController in
                self?.cardDidTap(
                    submissionID: submissionID,
                    viewController: viewController
                )
            },
            dismissDidTap: {
                submission.managedObjectContext?.perform {
                    submission.isHiddenOnDashboard = true
                    try? submission.managedObjectContext?.save()
                }
            },
            messages: state == .failure ? [answers[id]?.text, canTryAgain ? attemptText(of: submission) : nil].compactMap { $0 } : [],
            tryAgainTitle: answers[id] == .newerSubmission ? String(localized: "Submit anyway", bundle: .core) : String(localized: "Retry", bundle: .core),
            tryAgainDidTap: canTryAgain ? { [weak self] in self?.tryAgainDidTap(id) } : nil
        )
    }

    private func cardDidTap(
        submissionID _: NSManagedObjectID,
        viewController _: WeakViewController
    ) {
        // TODO: Routing to a fully functional `FileProgressListView` will be possible once the new File Upload logic is used everywhere in the app.
        /*
         var listViewController: CoreHostingController<FileProgressListView<FileProgressListViewModel>>!
         let viewModel = FileProgressListViewModel(
             submissionID: submissionID,
             dismiss: { [weak self] in
                 self?.environment.router.dismiss(listViewController)
             }
         )

         let listView = FileProgressListView(viewModel: viewModel)
         listViewController = CoreHostingController(listView)

         environment.router.show(
             listViewController,
             from: viewController,
             options: .modal(isDismissable: false, embedInNav: true, addDoneButton: false),
             analyticsRoute: "/file_progress"
         )
          */
    }
}
