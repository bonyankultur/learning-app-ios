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

import AVFoundation
import Combine
import Core
import Foundation

/// The part of the system's player that the page needs. A test has its own.
protocol RecordingSound: AnyObject {
    var isPlaying: Bool { get }
    var currentTime: TimeInterval { get set }
    var duration: TimeInterval { get }
    func play() -> Bool
    func pause()
}

extension AVAudioPlayer: RecordingSound {}

/// Plays the recording that a student handed in. It belongs to the page of the student and not to the card on it. So the sound goes on while
/// the teacher writes a comment, opens the other tab or turns the iPad.
final class RecordingPlayerViewModel: ObservableObject {

    struct Recording: Equatable {
        let id: String
        let url: URL
    }

    enum State {
        case loading, ready, failed
        /// A recording that was made in Canvas can have a format that only the player for films takes.
        case onlyAsFilm
    }

    // MARK: - Outputs

    @Published private(set) var state = State.loading
    @Published private(set) var isPlaying = false
    @Published private(set) var time: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    /// Set if the state is `onlyAsFilm`.
    private(set) var film: AVPlayer?

    // MARK: - Private state

    private static let step: TimeInterval = 5
    private let makeSound: (Data) throws -> RecordingSound
    private let canPlayAsFilm: (URL, @escaping (Bool) -> Void) -> Void
    private var recording: Recording?
    private var sound: RecordingSound?
    private var timer: Timer?
    private var otherSounds: AnyCancellable?

    init(
        makeSound: @escaping (Data) throws -> RecordingSound = { try AVAudioPlayer(data: $0) },
        canPlayAsFilm: @escaping (URL, @escaping (Bool) -> Void) -> Void = RecordingPlayerViewModel.askTheSystem
    ) {
        self.makeSound = makeSound
        self.canPlayAsFilm = canPlayAsFilm
        otherSounds = SoundTurn.whenAnotherBegins(than: self) { [weak self] in self?.pause() }
    }

    deinit {
        timer?.invalidate()
    }

    // MARK: - Inputs

    /// The card calls it when it is on the page. A page that nobody has opened yet loads nothing.
    func load(_ recording: Recording) {
        guard recording != self.recording else { return }
        if recording.id == self.recording?.id {
            // The same one with a newer address, after another page has loaded it again. The sound goes on, and "Retry" takes the new address.
            self.recording = recording
            return
        }
        stop()
        self.recording = recording
        load()
    }

    func retry() {
        load()
    }

    func playOrPause() {
        if isPlaying { stop() } else { play() }
    }

    func goBack() {
        seek(to: time - Self.step)
    }

    func seek(to time: TimeInterval) {
        guard let sound else { return }
        sound.currentTime = min(max(0, time), sound.duration)
        self.time = sound.currentTime
    }

    /// Keeps the place, so that the teacher can go on from there.
    func stop() {
        film?.pause()
        guard pause() else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// The timer calls it while the sound plays. The sound stops by itself at its end, where it goes back to the start, and for a phone call,
    /// where it keeps its place.
    func update() {
        guard let sound else { return }
        time = sound.currentTime
        if !sound.isPlaying { stop() }
    }

    // MARK: - Private methods

    /// - returns: False if nothing has played.
    @discardableResult
    private func pause() -> Bool {
        timer?.invalidate()
        timer = nil
        guard isPlaying else { return false }
        sound?.pause()
        isPlaying = false
        return true
    }

    private func load() {
        guard let recording else { return }
        state = .loading
        sound = nil
        film = nil
        time = 0
        duration = 0
        API(urlSession: .shared).makeRequest(recording.url) { [weak self] data, response, error in performUIUpdate {
            // The teacher can have opened another attempt since.
            guard let self, self.recording?.id == recording.id, self.state == .loading else { return }
            guard let data, error == nil, (response as? HTTPURLResponse)?.statusCode ?? 200 < 400 else { return self.fail(error) }
            do {
                let sound = try self.makeSound(data)
                self.sound = sound
                self.duration = sound.duration
                self.state = .ready
            } catch {
                self.canPlayAsFilm(recording.url) { [weak self] canPlay in
                    guard let self, self.recording?.id == recording.id, self.state == .loading else { return }
                    guard canPlay else { return self.fail(error) }
                    self.film = AVPlayer(url: recording.url)
                    self.state = .onlyAsFilm
                }
            }
        } }
    }

    private func fail(_ error: Error?) {
        state = .failed
        SchoolTelemetry.seen(.screen, error: error ?? NSError.internalError())
    }

    static func askTheSystem(_ url: URL, completion: @escaping (Bool) -> Void) {
        Task {
            let canPlay = (try? await AVURLAsset(url: url).load(.isPlayable)) ?? false
            await MainActor.run { completion(canPlay) }
        }
    }

    private func play() {
        guard let sound else { return }
        SoundTurn.begin(self)
        let session = AVAudioSession.sharedInstance()
        // Also with the switch for silence on.
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        guard sound.play() else { return }
        isPlaying = true
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.update() }
        // Also while the teacher scrolls.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
