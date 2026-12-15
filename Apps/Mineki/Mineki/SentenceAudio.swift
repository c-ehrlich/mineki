import AVFoundation
import SwiftUI

@MainActor @Observable
final class SentenceAudio {
  /// A finished recording waiting to be used, retaken or discarded.
  struct Take: Equatable {
    let data: Data
    let word: Bool
  }

  private let session = AVAudioSession.sharedInstance()
  private(set) var recorder: AVAudioRecorder?
  private(set) var recordingWord = false
  /// Live input levels for the waveform, oldest first.
  private(set) var levels: [Float] = []
  private(set) var take: Take?
  private(set) var playingWord = false
  private(set) var player: AVAudioPlayer?
  private(set) var starting = false
  private var cuePlayer: AVAudioPlayer?
  private(set) var processing: Task<Void, Never>?
  private var meter: Task<Void, Never>?

  var busy: Bool { starting || recorder != nil || take != nil }

  enum Failure: LocalizedError {
    case permission, record, play

    var errorDescription: String? {
      switch self {
      case .permission: "Allow microphone access for Mineki in Settings to record audio."
      case .record: "Couldn't record audio. Check your microphone and try again."
      case .play: "Couldn't play this recording."
      }
    }
  }

  func start(word: Bool = false) async throws {
    guard !starting, recorder == nil, processing == nil else { return }
    stopPlaying()
    take = nil
    starting = true
    defer { starting = false }
    guard await AVAudioApplication.requestRecordPermission() else { throw Failure.permission }
    guard UIApplication.shared.applicationState != .background else { return }
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).m4a")
    do {
      // Play and record so the start tone is audible. Bluetooth headphones
      // play the tone, but the built-in microphone keeps recording quality.
      try session.setCategory(
        .playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
      try session.setActive(true)
      let audio = try AVAudioRecorder(url: url, settings: RecordingProcessor.settings)
      audio.isMeteringEnabled = true
      guard audio.prepareToRecord() else { throw Failure.record }
      // Let the tone finish first so it never ends up in the clip.
      try? await Task.sleep(for: playCue(.start) + .milliseconds(40))
      cuePlayer = nil
      guard UIApplication.shared.applicationState != .background else {
        try? FileManager.default.removeItem(at: url)
        deactivate()
        return
      }
      guard audio.record() else { throw Failure.record }
      recordingWord = word
      levels = []
      recorder = audio
      meter = Task { [weak self] in await self?.measure() }
    } catch {
      try? FileManager.default.removeItem(at: url)
      deactivate()
      throw error
    }
  }

  private func measure() async {
    while let recorder, recorder.isRecording {
      recorder.updateMeters()
      levels.append(Waveform.level(decibels: recorder.averagePower(forChannel: 0)))
      if levels.count > 240 { levels.removeFirst(levels.count - 240) }
      do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
    }
  }

  /// Stops recording and holds the clip as `take` for review.
  /// Interruptions skip the stop tone and keep the recording immediately.
  func finish(userStopped: Bool) throws {
    guard let recorder else { throw Failure.record }
    recorder.stop()
    meter?.cancel()
    meter = nil
    self.recorder = nil
    if userStopped { playStopCue() } else { deactivate() }
    try review(recorder.url, word: recordingWord, process: userStopped)
  }

  /// Hold a playable fallback immediately. If the view disappears or the
  /// session is interrupted during processing, keep() can still save the take.
  func review(_ url: URL, word: Bool, process: Bool) throws {
    do {
      let original = try Data(contentsOf: url)
      guard Self.duration(original) > 0 else { throw Failure.record }
      hold(original, word: word)
    } catch {
      try? FileManager.default.removeItem(at: url)
      throw error
    }
    guard process else {
      try? FileManager.default.removeItem(at: url)
      return
    }
    processing = Task { [weak self] in
      let data = await RecordingProcessor.finish(url)
      guard !Task.isCancelled, let self else { return }
      processing = nil
      if let data, Self.duration(data) > 0 { hold(data, word: word) }
    }
  }

  func hold(_ data: Data, word: Bool) {
    take = Take(data: data, word: word)
  }

  /// Hands over the take for saving.
  func keep() -> Data? {
    defer { discard() }
    return take?.data
  }

  func discard() {
    processing?.cancel()
    processing = nil
    if take != nil { stopPlaying() }
    take = nil
  }

  static func duration(_ data: Data) -> TimeInterval {
    (try? AVAudioPlayer(data: data).duration) ?? 0
  }

  func play(_ data: Data, word: Bool = false) throws {
    guard !starting, recorder == nil, processing == nil else { return }
    stopPlaying()
    do {
      try session.setCategory(.playback, mode: .spokenAudio)
      try session.setActive(true)
      let audio = try AVAudioPlayer(data: data)
      guard audio.play() else { throw Failure.play }
      playingWord = word
      player = audio
    } catch {
      deactivate()
      throw error
    }
  }

  func stopPlaying() {
    guard let player else { return }
    player.stop()
    self.player = nil
    deactivate()
  }

  /// Plays a tone with a matching tap and returns how long the tone lasts.
  private func playCue(_ cue: RecordingCue) -> Duration {
    UIImpactFeedbackGenerator(style: cue == .start ? .medium : .light).impactOccurred()
    guard let tone = try? AVAudioPlayer(data: cue.sound) else { return .zero }
    tone.volume = 0.6
    guard tone.play() else { return .zero }
    cuePlayer = tone
    return .seconds(tone.duration)
  }

  private func playStopCue() {
    let length = playCue(.stop)
    Task {
      try? await Task.sleep(for: length + .milliseconds(40))
      cuePlayer = nil
      // Playback or a new recording may have taken over the session.
      if player == nil, recorder == nil, !starting { deactivate() }
    }
  }

  private func deactivate() {
    try? session.setActive(false, options: .notifyOthersOnDeactivation)
  }
}

struct SentenceControl: View {
  @Binding var data: Data?
  @Binding var error: String?
  let audio: SentenceAudio
  enum Mode { case record, recordWord, sentence, word }
  var mode: Mode = .record
  var didRecord: (() -> Void)?
  private var editable: Bool { mode == .record || mode == .recordWord }
  private var isWord: Bool { mode == .word || mode == .recordWord }
  private var recorder: AVAudioRecorder? {
    editable && audio.recordingWord == isWord ? audio.recorder : nil
  }
  private var take: Data? { editable && audio.take?.word == isWord ? audio.take?.data : nil }
  /// The take under review, or else the saved recording.
  private var clip: Data? { take ?? data }
  private var playing: AVAudioPlayer? { audio.playingWord == isWord ? audio.player : nil }
  @State private var duration: TimeInterval = 0
  @State private var levels: [Float] = []
  @Environment(\.scenePhase) private var phase

  var body: some View {
    // Keep a single view alive when switching from Record to Stop, so a button
    // disappearing during that transition cannot stop a newly started recording.
    VStack(alignment: .leading, spacing: 10) {
      if let recorder {
        Button(action: { finish(userStopped: true) }) {
          HStack(spacing: 12) {
            Image(systemName: "stop.circle.fill").font(.largeTitle).frame(width: 44)
            WaveformView(levels: audio.levels, live: true, tint: .red).frame(height: 32)
            TimelineView(.periodic(from: .now, by: 0.2)) { _ in
              Text(timestamp(recorder.currentTime)).monospacedDigit()
            }
          }
          .frame(minHeight: 52)
          .contentShape(Rectangle())
        }
        .tint(.red)
        .accessibilityLabel("Stop Recording")
      } else if let clip {
        HStack(spacing: 12) {
          Button {
            if playing != nil {
              audio.stopPlaying()
            } else {
              do { try audio.play(clip, word: isWord) } catch {
                self.error = error.localizedDescription
              }
            }
          } label: {
            Image(systemName: playing == nil ? "play.circle.fill" : "stop.circle.fill")
              .font(.largeTitle).frame(width: 44, height: 52)
          }
          .accessibilityLabel(
            playing == nil
              ? (take != nil ? "Play new recording" : isWord ? "Play word" : "Play sentence")
              : "Stop playback")
          VStack(alignment: .leading, spacing: 4) {
            Text(isWord ? "Word" : "Sentence").font(.headline)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: playing == nil)) { _ in
              HStack(spacing: 10) {
                WaveformView(
                  levels: levels,
                  progress: playing.map { $0.currentTime / max($0.duration, 0.01) } ?? 0
                )
                .frame(height: 24)
                Text(timestamp(playing?.currentTime ?? duration)).monospacedDigit()
                  .font(.subheadline).foregroundStyle(.secondary)
              }
            }
          }
          if editable && take == nil {
            Menu {
              Button("Record Again", systemImage: "mic", action: record)
              Button("Remove Recording", systemImage: "trash", role: .destructive) {
                audio.stopPlaying()
                self.data = nil
              }
            } label: {
              Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
            }
            .accessibilityLabel(isWord ? "Word recording options" : "Sentence recording options")
          }
        }
        if take != nil {
          // Drop the Retake title, then stack the buttons, as text grows.
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
              retakeButton(titled: true)
              discardButton
              Spacer(minLength: 0)
              useButton
            }
            HStack(spacing: 10) {
              retakeButton(titled: false)
              discardButton
              Spacer(minLength: 0)
              useButton
            }
            VStack(alignment: .leading, spacing: 10) {
              HStack(spacing: 10) {
                retakeButton(titled: false)
                discardButton
              }
              Button(action: use) {
                Text("Use Recording").frame(maxWidth: .infinity)
              }
              .buttonStyle(.borderedProminent)
            }
          }
          .buttonStyle(.bordered)
          .font(.subheadline.weight(.semibold))
          .padding(.bottom, 4)
        }
      } else if editable {
        Button(action: record) {
          HStack(spacing: 12) {
            Image(systemName: "record.circle").font(.largeTitle).foregroundStyle(.red)
              .frame(width: 44)
            VStack(alignment: .leading, spacing: 3) {
              Text(isWord ? "Record Word" : "Record Sentence").font(.headline).foregroundStyle(
                .primary)
              Text(isWord ? "Record your own pronunciation" : "Listen back, then choose a word")
                .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
          }
          .frame(minHeight: 54)
          .contentShape(Rectangle())
        }
        .tint(.primary)
      }
    }
    .buttonStyle(.borderless)
    .disabled(audio.processing != nil || (audio.busy && recorder == nil && take == nil))
    .onChange(of: clip, initial: true) { duration = clip.map(SentenceAudio.duration) ?? 0 }
    .task(id: clip) {
      levels = []
      guard let clip else { return }
      levels = await Waveform.levels(clip)
    }
    .task(id: recorder != nil) {
      guard let recorder else { return }
      while recorder.isRecording {
        do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
      }
      if audio.recorder === recorder { finish() }
    }
    .task(id: playing) {
      guard let player = playing else { return }
      while player.isPlaying {
        do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
      }
      if audio.player === player { audio.stopPlaying() }
    }
    .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) {
      notification in
      if notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
        == AVAudioSession.InterruptionType.began.rawValue
      {
        stop()
      }
    }
    .onChange(of: phase) { if phase == .background { stop() } }
    .onDisappear { stop() }
  }

  /// Lays out its icon and title directly: a `Label` in a fixed-size button
  /// dropped its title and grew several rows tall.
  private func retakeButton(titled: Bool) -> some View {
    Button {
      audio.discard()
      record()
    } label: {
      HStack(spacing: 6) {
        Image(systemName: "arrow.counterclockwise")
        if titled { Text("Retake") }
      }
      .lineLimit(1)
    }
    .fixedSize(horizontal: true, vertical: false)
    .accessibilityLabel("Retake")
  }

  private var discardButton: some View {
    Button(role: .destructive, action: audio.discard) {
      Label("Discard Recording", systemImage: "trash")
    }
    .labelStyle(.iconOnly)
    .fixedSize(horizontal: true, vertical: false)
  }

  private var useButton: some View {
    Button("Use Recording", action: use).buttonStyle(.borderedProminent)
      .lineLimit(1)
      .fixedSize(horizontal: true, vertical: false)
  }

  private func timestamp(_ seconds: TimeInterval) -> String {
    if isWord && seconds < 10 {
      return seconds.formatted(.number.precision(.fractionLength(1))) + " s"
    }
    return String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
  }

  private func record() {
    Task {
      do { try await audio.start(word: isWord) } catch { self.error = error.localizedDescription }
    }
  }

  private func finish(userStopped: Bool = false) {
    do {
      try audio.finish(userStopped: userStopped)
      // An interruption or moving to the background keeps the clip without
      // review, and never presents a sheet or prompts for speech access.
      if !userStopped || phase != .active { data = audio.keep() }
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func use() {
    guard let clip = audio.keep() else { return }
    data = clip
    if phase == .active { didRecord?() }
  }

  private func stop() {
    if playing != nil { audio.stopPlaying() }
    if recorder != nil {
      finish()
    } else if take != nil {
      data = audio.keep()
    }
  }
}
