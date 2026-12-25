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

import UIKit

/// What the teacher feels for each mark. The finger hides the row, so the teacher does not see which mark came.
protocol AttendanceHaptics: AnyObject {
    /// The phone needs a moment before it can give a haptic at once, and it stays ready only for some seconds.
    func prepare()
    func markDidChange(to mark: AttendanceMark)
    /// One mark, or the button for the rest.
    func savingDidFail()
    func restWasSaved()
}

/// Uses only the haptics of the system, so the phone's own setting can turn them off.
final class AttendanceHapticsLive: AttendanceHaptics {

    enum Feedback: Equatable {
        case tap(UIImpactFeedbackGenerator.FeedbackStyle, intensity: CGFloat)
        case success
        case error
    }

    /// The second tap of "late", while it waits.
    private(set) var secondTap: Timer?
    private let prepareGenerators: () -> Void
    private let play: (Feedback) -> Void

    init(prepare: @escaping () -> Void, play: @escaping (Feedback) -> Void) {
        self.prepareGenerators = prepare
        self.play = play
    }

    convenience init() {
        let generators = FeedbackGenerators()
        self.init(prepare: generators.prepare, play: generators.play)
    }

    func prepare() {
        prepareGenerators()
    }

    func markDidChange(to mark: AttendanceMark) {
        switch mark.attendance {
        case .present:
            playNow(.tap(.light, intensity: 1))
        case .absent:
            playNow(.tap(.heavy, intensity: 1))
        case .late:
            playNow(.tap(.medium, intensity: 1))
            let timer = Timer(timeInterval: 0.1, repeats: false) { [weak self] _ in
                self?.playNow(.tap(.medium, intensity: 1))
            }
            // It must also come while the list scrolls.
            RunLoop.main.add(timer, forMode: .common)
            secondTap = timer
        case nil:
            playNow(.tap(.soft, intensity: 0.4))
        }
    }

    func savingDidFail() {
        playNow(.error)
    }

    func restWasSaved() {
        playNow(.success)
    }

    /// A new haptic stops what is left of the old one.
    private func playNow(_ feedback: Feedback) {
        secondTap?.invalidate()
        secondTap = nil
        play(feedback)
    }
}

private final class FeedbackGenerators {
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let notification = UINotificationFeedbackGenerator()

    func prepare() {
        [light, medium, heavy, soft].forEach { $0.prepare() }
        notification.prepare()
    }

    func play(_ feedback: AttendanceHapticsLive.Feedback) {
        switch feedback {
        case .tap(.light, intensity: let intensity): light.impactOccurred(intensity: intensity)
        case .tap(.heavy, intensity: let intensity): heavy.impactOccurred(intensity: intensity)
        case .tap(.soft, intensity: let intensity): soft.impactOccurred(intensity: intensity)
        case .tap(_, intensity: let intensity): medium.impactOccurred(intensity: intensity)
        case .success: notification.notificationOccurred(.success)
        case .error: notification.notificationOccurred(.error)
        }
    }
}
