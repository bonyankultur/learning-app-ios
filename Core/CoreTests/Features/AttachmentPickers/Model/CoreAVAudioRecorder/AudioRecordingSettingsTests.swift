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
import XCTest
@testable import Core

final class AudioRecordingSettingsTests: XCTestCase {

    private static let url = URL.Directories.temporary.appendingPathComponent("AudioRecordingSettingsTests.m4a")

    override func tearDown() {
        try? FileManager.default.removeItem(at: Self.url)
        super.tearDown()
    }

    /// Writes one second of silence, so the test needs no microphone.
    func test_default_shouldGiveAPlayableFile() throws {
        try writeSilence(frameCount: 44100)

        let result = try AVAudioPlayer(contentsOf: Self.url)
        XCTAssertEqual(result.format.sampleRate, 44100)
        XCTAssertEqual(result.numberOfChannels, 1)
        XCTAssertEqual(result.duration, 1, accuracy: 0.2)
    }

    func test_default_shouldBeAcceptedByTheRecorder() {
        XCTAssertNoThrow(try AVAudioRecorder(url: Self.url, settings: AudioRecordingSettings.default))
    }

    // MARK: - Private helpers

    /// The file is complete when this method lets go of it.
    private func writeSilence(frameCount: AVAudioFrameCount) throws {
        let file = try AVAudioFile(forWriting: Self.url, settings: AudioRecordingSettings.default)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frameCount))
        buffer.frameLength = frameCount
        try file.write(from: buffer)
    }
}
