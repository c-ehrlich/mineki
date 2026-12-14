import AVFoundation
import SwiftUI

@MainActor @Observable
final class SentenceAudio {
  private let session = AVAudioSession.sharedInstance()
  private(set) var recorder: AVAudioRecorder?
  private(set) var player: AVAudioPlayer?
  private(set) var requestingAccess = false

  var busy: Bool { requestingAccess || recorder != nil }

  enum Failure: LocalizedError {
    case permission, record, play

    var errorDescription: String? {
      switch self {
      case .permission: "Allow microphone access for Mineki in Settings to record a sentence."
      case .record: "Couldn't record the sentence. Check your microphone and try again."
      case .play: "Couldn't play this recording."
      }
    }
  }

  func start() async throws {
    guard !busy else { return }
    stopPlaying()
    requestingAccess = true
    defer { requestingAccess = false }
    guard await AVAudioApplication.requestRecordPermission() else { throw Failure.permission }
    guard UIApplication.shared.applicationState != .background else { return }
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).m4a")
    do {
      try session.setCategory(.record, mode: .default)
      try session.setActive(true)
      let audio = try AVAudioRecorder(
        url: url,
        settings: [
          AVFormatIDKey: kAudioFormatMPEG4AAC,
          AVSampleRateKey: 44_100,
          AVNumberOfChannelsKey: 1,
          AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ])
      guard audio.record() else { throw Failure.record }
      recorder = audio
    } catch {
      try? FileManager.default.removeItem(at: url)
      deactivate()
      throw error
    }
  }

  func finish() throws -> Data {
    guard let recorder else { throw Failure.record }
    recorder.stop()
    self.recorder = nil
    deactivate()
    defer { try? FileManager.default.removeItem(at: recorder.url) }
    let data = try Data(contentsOf: recorder.url)
    guard Self.duration(data) > 0 else { throw Failure.record }
    return data
  }

  static func duration(_ data: Data) -> TimeInterval {
    (try? AVAudioPlayer(data: data).duration) ?? 0
  }

  func play(_ data: Data) throws {
    guard !busy else { return }
    stopPlaying()
    do {
      try session.setCategory(.playback, mode: .spokenAudio)
      try session.setActive(true)
      let audio = try AVAudioPlayer(data: data)
      guard audio.play() else { throw Failure.play }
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

  private func deactivate() {
    try? session.setActive(false, options: .notifyOthersOnDeactivation)
  }
}

struct SentenceControl: View {
  @Binding var data: Data?
  @Binding var error: String?
  let audio: SentenceAudio
  var editable = true
  @State private var duration: TimeInterval = 0
  @Environment(\.scenePhase) private var phase

  var body: some View {
    // Keep a single view alive when switching from Record to Stop, so a button
    // disappearing during that transition cannot stop a newly started recording.
    VStack {
      if let recorder = audio.recorder {
        Button(action: finish) {
          HStack(spacing: 14) {
            Image(systemName: "stop.circle.fill").font(.largeTitle)
            Text("Stop Recording").font(.headline)
            Spacer()
            TimelineView(.periodic(from: .now, by: 0.2)) { _ in
              Text(timestamp(recorder.currentTime)).monospacedDigit()
            }
          }
          .frame(minHeight: 52)
          .contentShape(Rectangle())
        }
        .tint(.red)
      } else if let data {
        HStack(spacing: 12) {
          Button {
            if audio.player != nil {
              audio.stopPlaying()
            } else {
              do { try audio.play(data) } catch { self.error = error.localizedDescription }
            }
          } label: {
            Image(systemName: audio.player == nil ? "play.circle.fill" : "stop.circle.fill")
              .font(.largeTitle).frame(width: 44, height: 52)
          }
          .accessibilityLabel(audio.player == nil ? "Play sentence" : "Stop playback")
          VStack(alignment: .leading) {
            Text("Sentence").font(.headline)
            if let player = audio.player {
              TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                ProgressView(value: player.currentTime, total: max(player.duration, 0.01))
                  .accessibilityLabel("Playback")
              }
            } else {
              Text(timestamp(duration)).monospacedDigit()
                .font(.subheadline).foregroundStyle(.secondary)
            }
          }
          Spacer()
          if editable {
            Menu {
              Button("Record Again", systemImage: "mic", action: record)
              Button("Remove Recording", systemImage: "trash", role: .destructive) {
                audio.stopPlaying()
                self.data = nil
              }
            } label: {
              Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Recording options")
          }
        }
      } else if editable {
        Button(action: record) {
          HStack(spacing: 12) {
            Image(systemName: "record.circle").font(.largeTitle).foregroundStyle(.red)
              .frame(width: 44)
            VStack(alignment: .leading, spacing: 3) {
              Text("Record Sentence").font(.headline).foregroundStyle(.primary)
              Text("Tap to start, tap again to stop").font(.subheadline).foregroundStyle(.secondary)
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
    .disabled(audio.requestingAccess)
    .onChange(of: data, initial: true) { duration = data.map(SentenceAudio.duration) ?? 0 }
    .task(id: audio.recorder != nil) {
      guard let recorder = audio.recorder else { return }
      while recorder.isRecording {
        do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
      }
      if audio.recorder === recorder { finish() }
    }
    .task(id: audio.player != nil) {
      guard let player = audio.player else { return }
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

  private func timestamp(_ seconds: TimeInterval) -> String {
    String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
  }

  private func record() {
    Task {
      do { try await audio.start() } catch { self.error = error.localizedDescription }
    }
  }

  private func finish() {
    do { data = try audio.finish() } catch { self.error = error.localizedDescription }
  }

  private func stop() {
    audio.stopPlaying()
    if audio.recorder != nil { finish() }
  }
}
