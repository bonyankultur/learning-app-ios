//
// This file is part of Canvas.
// Copyright (C) 2024-present  Instructure, Inc.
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
import CombineExt
import CombineSchedulers
import UIKit

public enum GradeArrangementOptions: String, CaseIterable {
    case dueDate
    case groupName
}

public final class GradeListViewModel: ObservableObject {
    typealias RefreshCompletion = () -> Void
    typealias IgnoreCache = Bool

    enum ViewState: Equatable {
        case initialLoading
        case data(GradeListData)
        case empty(GradeListData)
        case error
    }

    // MARK: - Dependencies

    private let interactor: GradeListInteractor

    // MARK: - Output
    @Published private(set) var courseName: String?
    @Published private(set) var courseColor: UIColor?
    @Published private(set) var totalGradeText: String?
    @Published private(set) var state: ViewState = .initialLoading
    @Published private var hasFailedUpdate = false
    /// The last update failed, and the page shows the grades that it has.
    var isNotUpdated: Bool {
        guard case .data = state else { return false }
        return hasFailedUpdate
    }
    /// What the page says in the state `error`.
    private(set) var loadFailure = LoadFailure.serverFault
    @Published public var isWhatIfScoreModeOn = false
    @Published public var isWhatIfScoreFlagEnabled = false
    @Published public var selectedAssignmentId: String?
    var courseID: String { interactor.courseID }
    var isParentApp: Bool { gradeFilterInteractor.isParentApp }

    // MARK: - Input
    let pullToRefreshDidTrigger = PassthroughRelay<RefreshCompletion?>()
    let didSelectAssignment = PassthroughRelay<(URL?, String, WeakViewController)>()
    let didSelectGradingPeriod = PassthroughRelay<String?>()
    let confirmRevertAlertViewModel = ConfirmationAlertViewModel(
        title: String(localized: "Revert to Official Score?", bundle: .core),
        message: String(localized: "This will revert all your what-if scores in this course to the official score.", bundle: .core),
        cancelButtonTitle: String(localized: "Cancel", bundle: .core),
        confirmButtonTitle: String(localized: "Revert", bundle: .core),
        isDestructive: false
    )

    // MARK: - Input / Output
    @Published var baseOnGradedAssignment = true
    @Published var isShowingRevertDialog = false
    let selectedGroupByOption = CurrentValueRelay<GradeArrangementOptions>(.dueDate)

    // MARK: - Private properties
    private var subscriptions = Set<AnyCancellable>()
    private let env: AppEnvironment
    private var router: Router { env.router }
    private let gradeFilterInteractor: GradeFilterInteractor
    private let scheduler: AnySchedulerOf<DispatchQueue>
    private let triggerGradeRefresh = PassthroughRelay<(IgnoreCache, RefreshCompletion?)>()
    private var selectedGradingPeriod: String?
    private var didChooseGradingPeriod = false
    private var isOnScreen = false
    private var isLoading = false
    private var lastAnswer: Date?

    // MARK: - Init

    public init(
        interactor: GradeListInteractor,
        gradeFilterInteractor: GradeFilterInteractor,
        env: AppEnvironment,
        scheduler: AnySchedulerOf<DispatchQueue> = .main
    ) {
        self.interactor = interactor
        self.env = env
        self.gradeFilterInteractor = gradeFilterInteractor
        self.scheduler = scheduler

        isWhatIfScoreFlagEnabled = interactor.isWhatIfScoreFlagEnabled()

        pullToRefreshDidTrigger
            .sink { [weak self] in
                self?.loadBaseDataAndGrades(ignoreCache: true, completionBlock: $0)
            }
            .store(in: &subscriptions)

        didSelectGradingPeriod
            .sink { [weak self] newGradingPeriod in
                self?.didChooseGradingPeriod = true
                self?.selectedGradingPeriod = newGradingPeriod
                self?.triggerGradeRefresh.accept((true, nil))
            }
            .store(in: &subscriptions)

        $baseOnGradedAssignment
            .sink { [triggerGradeRefresh] _ in
                triggerGradeRefresh.accept((false, nil))
            }
            .store(in: &subscriptions)

        triggerGradeRefresh
            .receive(on: scheduler)
            .flatMap { [weak self] (ignoreCache, refreshCompletion) -> AnyPublisher<Void, Never> in
                guard let self else {
                    return Empty(completeImmediately: true).eraseToAnyPublisher()
                }

                // Changing the grading period fires an API request that takes time,
                // so we need to show a loading indicator.
                if refreshCompletion == nil, ignoreCache {
                    state = .initialLoading
                }

                return refreshGrades(ignoreCache: ignoreCache)
                    .map {
                        refreshCompletion?()
                    }
                    .eraseToAnyPublisher()
            }
            .sink()
            .store(in: &subscriptions)

        didSelectAssignment
            .receive(on: scheduler)
            .sink { url, id, controller in
                guard let url else { return }
                self.selectedAssignmentId = id
                env.router.route(to: url, from: controller, options: .detail)
            }
            .store(in: &subscriptions)

        NotificationCenter.default
            .publisher(for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in
                guard let self, self.isOnScreen else { return }
                self.refreshIfOld()
            }
            .store(in: &subscriptions)

        loadSortPreferences()
        showSavedGrades()
        // A teacher can give a grade at any time. So the page asks the server each time it opens.
        // The empty block keeps the saved grades on the screen. Without a block the page shows that it loads.
        loadBaseDataAndGrades(ignoreCache: true, isInitialLoad: true, completionBlock: {})
    }

    func viewDidAppear() {
        isOnScreen = true
        refreshIfOld()
    }

    func viewDidDisappear() {
        isOnScreen = false
    }

    /// For the button of the error. The page shows that it loads.
    func retry() {
        state = .initialLoading
        loadBaseDataAndGrades(ignoreCache: true, isInitialLoad: true)
    }

    private func refreshIfOld() {
        guard !isLoading else { return }
        if let lastAnswer, lastAnswer.addingTimeInterval(60) >= Clock.now { return }
        loadBaseDataAndGrades(ignoreCache: true, completionBlock: {})
    }

    private func showSavedGrades() {
        guard let savedGrades = interactor.savedGrades(
            arrangeBy: selectedGroupByOption.value,
            baseOnGradedAssignment: baseOnGradedAssignment
        ) else { return }
        selectedGradingPeriod = savedGrades.currentGradingPeriodID
        state = show(savedGrades)
    }

    private func show(_ listData: GradeListData) -> ViewState {
        courseName = listData.courseName
        courseColor = listData.courseColor
        totalGradeText = listData.totalGradeText
        return listData.assignmentSections.isEmpty ? .empty(listData) : .data(listData)
    }

    /// Grades that are on the screen are better than an error.
    private func showError() {
        hasFailedUpdate = true
        switch state {
        case .data, .empty: break
        case .initialLoading, .error: state = .error
        }
    }

    private func loadBaseDataAndGrades(ignoreCache: Bool, isInitialLoad: Bool = false, completionBlock: (() -> Void)? = nil) {
        isLoading = true
        interactor
            .loadBaseData(ignoreCache: ignoreCache)
            .map { [weak self] gradingPeriodData in
                // Initial loading selects the currently active grading period
                if isInitialLoad, self?.didChooseGradingPeriod == false {
                    self?.selectedGradingPeriod = gradingPeriodData.currentlyActiveGradingPeriodID
                }
            }
            .mapToVoid()
            .receive(on: scheduler)
            .sink { [weak self] completion in
                if case .failure(let error) = completion {
                    self?.loadFailure = LoadFailure(error)
                    self?.isLoading = false
                    self?.showError()
                    completionBlock?()
                }
            } receiveValue: { [triggerGradeRefresh] in
                triggerGradeRefresh.accept((ignoreCache, completionBlock))
            }
            .store(in: &subscriptions)
    }

    private func refreshGrades(ignoreCache: Bool) -> AnyPublisher<Void, Never> {
        interactor.getGrades(
            arrangeBy: selectedGroupByOption.value,
            baseOnGradedAssignment: baseOnGradedAssignment,
            gradingPeriodID: selectedGradingPeriod,
            ignoreCache: ignoreCache
        )
        .receive(on: scheduler)
        .flatMap { [weak self] listData -> AnyPublisher<ViewState, Never> in
            guard let self else {
                return Empty(completeImmediately: true).eraseToAnyPublisher()
            }
            return Just(show(listData)).eraseToAnyPublisher()
        }
        .catch { [weak self] error -> Just<ViewState> in
            self?.loadFailure = LoadFailure(error)
            return Just(ViewState.error)
        }
        .receive(on: scheduler)
        .map { [weak self] newState in
            if ignoreCache {
                self?.isLoading = false
            }
            if newState == .error {
                self?.showError()
            } else {
                if ignoreCache {
                    self?.lastAnswer = Clock.now
                    self?.hasFailedUpdate = false
                }
                self?.state = newState
            }
            return ()
        }
        .eraseToAnyPublisher()
    }

    private func loadSortPreferences() {
       guard let id = gradeFilterInteractor.selectedSortById,
             let option = GradeArrangementOptions(rawValue: id)
       else { return }

        selectedGroupByOption.accept(option)
    }

    func navigateToFilter(viewController: WeakViewController) {
        let gradeData: GradeListData? = {
            switch state {
            case .data(let gradeListData): return gradeListData
            case .empty(let gradeListData): return gradeListData
            default: return nil
            }
        }()

        guard let gradeData else { return }

        let isShowGradingPeriod = !gradeData.isGradingPeriodHidden
        let dependency = GradeFilterViewModel.Dependency(
            router: router,
            isShowGradingPeriod: isShowGradingPeriod,
            initialGradingPeriodID: selectedGradingPeriod,
            courseName: courseName,
            selectedGradingPeriodPublisher: didSelectGradingPeriod,
            selectedSortByPublisher: selectedGroupByOption,
            gradingPeriods: gradeData.gradingPeriods,
            sortByOptions: GradeArrangementOptions.allCases
        )

        let filterView = GradeListAssembly.makeGradeFilterViewController(
            dependency: dependency,
            gradeFilterInteractor: gradeFilterInteractor,
            env: env
        )
        router.show(
            filterView,
            from: viewController,
            options: .modal(.automatic, isDismissable: false, embedInNav: true, addDoneButton: false, animated: true)
        )
    }
}
