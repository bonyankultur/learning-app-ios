//
// This file is part of Canvas.
// Copyright (C) 2019-present  Instructure, Inc.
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

import AVKit
import UIKit

public protocol AudioRecorderDelegate: AnyObject {
    func cancel(_ controller: AudioRecorderViewController)
    func send(_ controller: AudioRecorderViewController, url: URL)
}

public class AudioRecorderViewController: UIViewController, ErrorViewController {
    @IBOutlet weak var borderView: UIView?
    @IBOutlet weak var cancelButton: DynamicButton?
    @IBOutlet weak var clearButton: DynamicButton?
    @IBOutlet weak var playerView: UIView?
    @IBOutlet weak var recordButton: DynamicButton?
    @IBOutlet weak var sendButton: DynamicButton?
    @IBOutlet weak var stopButton: DynamicButton?
    @IBOutlet weak var timeLabel: DynamicLabel?

    public weak var delegate: AudioRecorderDelegate?
    lazy var formatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.minute, .second]
        formatter.unitsStyle = .positional
        formatter.zeroFormattingBehavior = .pad
        return formatter
    }()
    let player = AudioPlayerViewController.create()
    var recorder: AVAudioRecorder?
    private var recordingStart: Date?
    private var unsentRecording: UnsentRecording?
    var timer: CADisplayLink?
    public lazy var url = URL.Directories.temporary.appendingPathComponent("\(UUID.string).m4a")

    public static func create() -> AudioRecorderViewController {
        let controller = loadFromStoryboard()
        return controller
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        SchoolTelemetry.cover(view)
        borderView?.layer.borderColor = UIColor.borderMedium.cgColor
        cancelButton?.accessibilityLabel = String(localized: "Cancel", bundle: .core)
        clearButton?.setTitle(String(localized: "Record Again", bundle: .core), for: .normal)
        player.accessibilityPrefix = "AudioRecorder."
        timeLabel?.numberOfLines = 0
        if let view = playerView { embed(player, in: view) }
        recordButton?.accessibilityLabel = String(localized: "Start recording", bundle: .core)
        sendButton?.setTitle(String(localized: "Send", bundle: .core), for: .normal)
        stopButton?.accessibilityLabel = String(localized: "Stop recording", bundle: .core)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(audioSessionInterrupted(_:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
    }

    /// A phone call ends the recording. Keep what is recorded, so that the person can listen, send it or start again.
    @objc func audioSessionInterrupted(_ notification: Notification) {
        let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
        guard type == AVAudioSession.InterruptionType.began.rawValue else { return }
        performUIUpdate { [weak self] in
            guard let self, recorder != nil else { return }
            stop()
        }
    }

    @IBAction func record(_ sender: UIButton) {
        SoundTurn.begin(nil)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .default)
            try session.setActive(true)
            recorder = try AVAudioRecorder(url: url, settings: AudioRecordingSettings.default)
            recorder?.delegate = self
            if recorder?.record(forDuration: RecordingLimit.duration) == true {
                recordingStart = Clock.now
                unsentRecording = .init(page: self) { [weak self] in self?.discard() }
                timer = CADisplayLink(target: self, selector: #selector(tick))
                timer?.add(to: RunLoop.main, forMode: RunLoop.Mode.common)
                clearButton?.isHidden = true
                recordButton?.isHidden = true
                stopButton?.isHidden = false
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        } catch {
            showError(error)
        }
    }

    @objc func tick(_ timer: CADisplayLink) {
        guard let recorder = recorder, recorder.isRecording else { return }
        showTime(recorder.currentTime)
    }

    func showTime(_ time: TimeInterval) {
        timeLabel?.text = RecordingLimit.timeLeftText(at: time) ?? formatter.string(from: time)
    }

    @IBAction func stop(_ sender: UIButton? = nil) {
        timer?.invalidate()
        timer = nil
        if let recordingStart {
            SchoolTelemetry.recordingStopped(seconds: Clock.now.timeIntervalSince(recordingStart))
            self.recordingStart = nil
        }
        recorder?.delegate = nil
        recorder?.stop()
        recorder = nil
        borderView?.isHidden = true
        clearButton?.isHidden = false
        player.load(url: url)
        playerView?.isHidden = false
        recordButton?.isHidden = true
        sendButton?.isHidden = false
        stopButton?.isHidden = true
        do {
            try AVAudioSession.sharedInstance().setActive(false)
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        } catch {
            showError(error)
        }
    }

    private func discard() {
        timer?.invalidate()
        timer = nil
        recorder?.delegate = nil
        recorder?.stop()
        recorder = nil
        player.pause()
        try? FileManager.default.removeItem(at: url)
        unsentRecording = nil
    }

    @IBAction func clear(_ sender: UIButton) {
        try? FileManager.default.removeItem(at: url)
        unsentRecording = nil
        borderView?.isHidden = false
        clearButton?.isHidden = true
        player.pause()
        player.load(url: nil)
        playerView?.isHidden = true
        recordButton?.isHidden = false
        sendButton?.isHidden = true
        stopButton?.isHidden = true
        timeLabel?.text = formatter.string(from: 0)
    }

    @IBAction func send(_ sender: UIButton) {
        unsentRecording = nil
        delegate?.send(self, url: url)
    }

    @IBAction func cancel(_ sender: UIButton) {
        clear(sender)
        recorder?.stop()
        delegate?.cancel(self)
    }
}

extension AudioRecorderViewController: KeepsUnsentWork {
    /// Only a recording can be lost here.
    var keepsUnsentWork: Bool { unsentRecording == nil }
}

extension AudioRecorderViewController: AVAudioRecorderDelegate {
    /// The stop button removes the delegate first, so this is only called when the recorder stops by itself at the limit.
    public func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        stop()
        if flag { timeLabel?.text = RecordingLimit.reachedText }
    }

    public func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        stop()
        if let error = error { showError(error) }
    }
}
