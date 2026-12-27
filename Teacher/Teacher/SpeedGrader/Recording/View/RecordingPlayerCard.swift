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

import Core
import SwiftUI

/// Stands at the top of the page when the student has handed in a recording.
struct RecordingPlayerCard<Footer: View>: View {
    @ObservedObject var player: RecordingPlayerViewModel
    let recording: RecordingPlayerViewModel.Recording
    /// The attempt, and the files if there are more than one.
    @ViewBuilder let footer: Footer

    /// Not used in the body: it draws the texts again when the text size changes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let buttonSize: CGFloat = 52
    private let spacing: CGFloat = 14
    private var schoolColor: Color { Color(Brand.shared.buttonPrimaryBackground) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch player.state {
            case .failed:
                failure
            case .onlyAsFilm:
                if let film = player.film {
                    VideoPlayer(player: film)
                        .frame(height: 100)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            case .loading, .ready:
                HStack(spacing: spacing) {
                    playButton
                    line
                    backButton
                }
            }
            footer
                .padding(.leading, hasPlayButton ? buttonSize + spacing : 0)
        }
        .padding(spacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(schoolColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .dynamicTypeSize(...SpeedGraderTabPicker.largestSize)
        .accessibilityElement(children: .contain)
        .onChange(of: recording, initial: true) { player.load(recording) }
    }

    private var hasPlayButton: Bool { player.state == .loading || player.state == .ready }

    private var playButton: some View {
        Button(action: player.playOrPause) {
            ZStack {
                Circle().fill(schoolColor)
                if player.state == .loading {
                    ProgressView().tint(Color(Brand.shared.buttonPrimaryText))
                } else {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Color(Brand.shared.buttonPrimaryText))
                }
            }
            .frame(width: buttonSize, height: buttonSize)
        }
        .buttonStyle(.plain)
        .disabled(player.state != .ready)
        .accessibilityLabel(player.isPlaying ? Text("Pause", bundle: .core) : Text("Play", bundle: .core))
        .identifier("SpeedGrader.recording.playButton")
    }

    private var line: some View {
        VStack(spacing: 0) {
            Slider(
                value: Binding(get: { min(player.time, longest) }, set: { player.seek(to: $0) }),
                in: 0...longest
            )
            .tint(schoolColor)
            .disabled(player.state != .ready)
            .accessibilityLabel(Text("Current position", bundle: .core))
            .accessibilityValue(text(of: player.time))
            .identifier("SpeedGrader.recording.slider")
            HStack {
                Text(text(of: player.time))
                    .accessibilityHidden(true)
                Spacer()
                Text(text(of: player.duration))
                    .accessibilityLabel(Text("Total time", bundle: .core))
                    .accessibilityValue(text(of: player.duration))
            }
            .font(.scaledRestrictly(.regular13).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(Color.textDark)
        }
    }

    private var backButton: some View {
        Button(action: player.goBack) {
            Image(systemName: "gobackward.5")
                .font(.system(size: 24))
                .foregroundStyle(Color(Brand.shared.linkColor))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(player.state != .ready)
        .accessibilityLabel(Text("5 seconds back", bundle: .teacher))
        .identifier("SpeedGrader.recording.backButton")
    }

    private var failure: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("The recording could not be loaded.", bundle: .teacher)
                .font(.scaledRestrictly(.regular16))
                .foregroundStyle(Color.textDarkest)
            Button(action: player.retry) {
                Text("Retry", bundle: .teacher)
                    .font(.scaledRestrictly(.semibold16))
                    .foregroundStyle(Color(Brand.shared.linkColor))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .identifier("SpeedGrader.recording.retryButton")
        }
    }

    /// A slider needs some length, also before the recording is there.
    private var longest: TimeInterval { max(player.duration, 0.1) }

    private func text(of time: TimeInterval) -> String {
        let seconds = Int(time)
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}
