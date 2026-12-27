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

@testable import Core
@testable import Teacher
import TestsFoundation
import XCTest

final class RecordingPlayerViewModelTests: TeacherTestCase {

    private static let testData = (
        first: RecordingPlayerViewModel.Recording(id: "1", url: .make("https://some.domain.com/recording1")),
        second: RecordingPlayerViewModel.Recording(id: "2", url: .make("https://some.domain.com/recording2"))
    )
    private lazy var testData = Self.testData

    private var testee: RecordingPlayerViewModel!
    private var sound: SoundMock!

    override func setUp() {
        super.setUp()
        sound = .init()
        testee = .init { [sound] _ in sound! }
        api.mock(url: testData.first.url, data: Data("some sound".utf8))
        api.mock(url: testData.second.url, data: Data("some sound".utf8))
    }

    override func tearDown() {
        testee.stop()
        testee = nil
        sound = nil
        super.tearDown()
    }

    // MARK: - Loading

    func test_load_shouldGetTheRecordingOnce() {
        XCTAssertEqual(testee.state, .loading)

        testee.load(testData.first)
        drainMainQueue()
        XCTAssertEqual(testee.state, .ready)
        XCTAssertEqual(testee.duration, 100)

        // WHEN the card comes again, for example after a turn of the iPad
        testee.playOrPause()
        testee.load(testData.first)
        // THEN
        XCTAssertEqual(testee.state, .ready)
        XCTAssertEqual(testee.isPlaying, true)
    }

    func test_load_whenItFails_shouldSayItAndTryAgain() {
        api.mock(url: testData.first.url, error: NSError.internalError())
        testee.load(testData.first)
        drainMainQueue()
        XCTAssertEqual(testee.state, .failed)

        // WHEN
        api.mock(url: testData.first.url, data: Data("some sound".utf8))
        testee.retry()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.state, .ready)
    }

    func test_load_whenTheSameOneHasANewerAddress_shouldGoOnAndRetryWithThatOne() {
        let newer = RecordingPlayerViewModel.Recording(id: testData.first.id, url: .make("https://some.domain.com/some_newer_address"))
        testee.load(testData.first)
        drainMainQueue()
        testee.playOrPause()

        // WHEN
        testee.load(newer)
        // THEN
        XCTAssertEqual(testee.state, .ready)
        XCTAssertEqual(testee.isPlaying, true)

        // WHEN the old address does not answer any more
        testee.stop()
        api.mock(url: testData.first.url, error: NSError.internalError())
        api.mock(url: newer.url, data: Data("some sound".utf8))
        testee.retry()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.state, .ready)
    }

    func test_load_whenItIsNoSoundForThisPlayer_shouldTryThePlayerForFilms() {
        var canPlayAsFilm = false
        testee = .init(makeSound: { _ in throw NSError.internalError() }, canPlayAsFilm: { $1(canPlayAsFilm) })

        // WHEN no player takes it
        testee.load(testData.first)
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.state, .failed)

        // WHEN the player for films does
        canPlayAsFilm = true
        testee.retry()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.state, .onlyAsFilm)

        // WHEN the teacher leaves the page
        testee.film?.play()
        XCTAssertEqual(testee.film?.rate, 1)
        testee.stop()
        // THEN
        XCTAssertEqual(testee.film?.rate, 0)
    }

    func test_load_whenTheServerAnswersWithAnError_shouldFail() {
        let response = HTTPURLResponse(url: testData.first.url, statusCode: 500, httpVersion: nil, headerFields: nil)
        api.mock(url: testData.first.url, data: Data("some page".utf8), response: response)

        testee.load(testData.first)
        drainMainQueue()

        XCTAssertEqual(testee.state, .failed)
    }

    func test_load_whenAnotherRecordingIsChosen_shouldStopTheFirstAndLeaveOutItsAnswer() {
        testee.load(testData.first)
        drainMainQueue()
        testee.playOrPause()
        let answer = api.mock(url: testData.second.url, data: Data("some sound".utf8))
        answer.suspend()

        // WHEN
        testee.load(testData.second)
        // THEN
        XCTAssertEqual(testee.isPlaying, false)
        XCTAssertEqual(sound.isPlaying, false)
        XCTAssertEqual(testee.state, .loading)

        // WHEN the teacher goes back before the answer
        testee.load(testData.first)
        drainMainQueue()
        testee.seek(to: 42)
        answer.resume()
        drainMainQueue()
        // THEN
        XCTAssertEqual(testee.time, 42)
    }

    // MARK: - Playing

    func test_playOrPause_shouldKeepThePlace() {
        testee.load(testData.first)
        drainMainQueue()
        testee.playOrPause()
        XCTAssertEqual(testee.isPlaying, true)
        XCTAssertEqual(sound.isPlaying, true)

        sound.currentTime = 42
        testee.update()
        testee.playOrPause()

        XCTAssertEqual(testee.isPlaying, false)
        XCTAssertEqual(sound.isPlaying, false)
        XCTAssertEqual(testee.time, 42)
    }

    func test_play_whenARecordingOrAnotherSoundBegins_shouldPauseAndKeepThePlace() {
        testee.load(testData.first)
        drainMainQueue()

        for other in [nil, SoundMock()] as [SoundMock?] {
            testee.playOrPause()
            XCTAssertEqual(testee.isPlaying, true)
            testee.seek(to: 42)

            // WHEN
            SoundTurn.begin(other)
            // THEN
            XCTAssertEqual(testee.isPlaying, false)
            XCTAssertEqual(sound.isPlaying, false)
            XCTAssertEqual(testee.time, 42)
        }
    }

    func test_play_shouldPauseTheOtherSounds() {
        testee.load(testData.first)
        drainMainQueue()
        let other = SoundMock()
        var pauseCount = 0
        let subscription = SoundTurn.whenAnotherBegins(than: other) { pauseCount += 1 }

        testee.playOrPause()

        XCTAssertEqual(pauseCount, 1)
        subscription.cancel()
    }

    func test_goBack_shouldGoFiveSecondsButNotBeforeTheStart() {
        testee.load(testData.first)
        drainMainQueue()
        testee.seek(to: 7)

        testee.goBack()
        XCTAssertEqual(testee.time, 2)
        XCTAssertEqual(sound.currentTime, 2)

        testee.goBack()
        XCTAssertEqual(testee.time, 0)
    }

    func test_seek_shouldStayInsideTheRecording() {
        testee.load(testData.first)
        drainMainQueue()

        testee.seek(to: 200)

        XCTAssertEqual(testee.time, 100)
    }

    func test_update_whenTheSoundHasStoppedByItself() {
        testee.load(testData.first)
        drainMainQueue()
        testee.playOrPause()

        // WHEN a call comes
        sound.currentTime = 42
        sound.isPlaying = false
        testee.update()
        // THEN
        XCTAssertEqual(testee.isPlaying, false)
        XCTAssertEqual(testee.time, 42)

        // WHEN it is at its end
        testee.playOrPause()
        sound.currentTime = 0
        sound.isPlaying = false
        testee.update()
        // THEN
        XCTAssertEqual(testee.isPlaying, false)
        XCTAssertEqual(testee.time, 0)
    }
}
