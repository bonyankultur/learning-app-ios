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

import Combine
import CombineSchedulers
import SwiftUI

public class SnackBarViewModel: ObservableObject {

    // MARK: - Outputs
    public let onScreenTime: CGFloat = 2
    public let animationTime: CGFloat = 0.25
    @Published public private(set) var visibleSnack: String?

    /// The page puts the bar into the right place then.
    var willShowSnack: (() -> Void)?

    // MARK: - Private State
    /** Even when `visibleSnack` is nil the UI still needs some time to finish the disappear animation. This variable tracks if the animation has finished or not. */
    private var isSnackOnScreen = false
    private var stack: [(text: String, seconds: CGFloat)] = []
    private var secondsOfSnack: CGFloat = 0
    private let scheduler: AnySchedulerOf<DispatchQueue>
    private var scheduledDisappearance: Cancellable?

    public init(scheduler: AnySchedulerOf<DispatchQueue> = .main) {
        self.scheduler = scheduler
    }

    // MARK: - Inputs

    /**
     - parameters:
        - seconds: For a line that needs more time to read than others. Nil means `onScreenTime`.
        - swallowDuplicatedSnacks: If this parameter is `true` and the currently visible snack equals to the one received by this function then this fcuntion will do nothing. Default value is `false`.
     */
    public func showSnack(
        _ snack: String,
        seconds: CGFloat? = nil,
        swallowDuplicatedSnacks: Bool = false
    ) {
        if swallowDuplicatedSnacks, visibleSnack == snack {
            scheduledDisappearance = nil
            scheduleDisappearance()
            return
        }
        stack.append((snack, seconds ?? onScreenTime))
        showNextSnack()
    }

    /// Shows a line about an error, and tells the school that a person saw it.
    public func showErrorSnack(
        _ snack: String,
        error: Error? = nil,
        swallowDuplicatedSnacks: Bool = false,
        file: StaticString = #fileID
    ) {
        SchoolTelemetry.seen(.snack, error: error, file: file)
        showSnack(snack, swallowDuplicatedSnacks: swallowDuplicatedSnacks)
    }

    /**
     This method is called by the UI when the snack has disappeared from the screen
     after we set `visibleSnack` to `nil` because the on screen time has been reached.
     */
    public func snackDidDisappear() {
        isSnackOnScreen = false
        visibleSnack = nil
        showNextSnack()
    }

    // MARK: - Private Methods

    private func showNextSnack() {
        if stack.isEmpty || isSnackOnScreen {
            return
        }

        willShowSnack?()
        let (snack, seconds) = stack.remove(at: 0)
        secondsOfSnack = seconds
        visibleSnack = snack
        isSnackOnScreen = true

        UIAccessibility.announce(snack)
        scheduleDisappearance()
    }

    private func scheduleDisappearance() {
        scheduledDisappearance = scheduler.schedule(
            after: scheduler.now.advanced(by: .init(floatLiteral: secondsOfSnack + animationTime)),
            interval: .zero
        ) { [weak self] in
            self?.visibleSnack = nil
            self?.scheduledDisappearance?.cancel()
            self?.scheduledDisappearance = nil
        }
    }
}

extension SnackBarViewModel: Equatable {
    public static func == (lhs: SnackBarViewModel, rhs: SnackBarViewModel) -> Bool {
        lhs.visibleSnack == rhs.visibleSnack
    }
}
