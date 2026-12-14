import AVFoundation
import Testing

@testable import Mineki

@MainActor
struct RecordingTests {
  /// One second of silence followed by one second of a loud tone.
  static func quietThenLoud() throws -> Data {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).m4a")
    defer { try? FileManager.default.removeItem(at: url) }
    do {
      let file = try AVAudioFile(
        forWriting: url,
        settings: [
          AVFormatIDKey: kAudioFormatMPEG4AAC,
          AVSampleRateKey: 44_100,
          AVNumberOfChannelsKey: 1,
        ])
      let buffer = try #require(
        AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 88_200))
      buffer.frameLength = 88_200
      let samples = try #require(buffer.floatChannelData?[0])
      for index in 0..<88_200 {
        let tone = Float(sin(Double(index) * 2 * .pi * 440 / 44_100)) * 0.5
        samples[index] = index < 44_100 ? 0 : tone
      }
      try file.write(from: buffer)
    }
    return try Data(contentsOf: url)
  }

  @Test func cuesArePlayableAndShort() throws {
    for cue in [RecordingCue.start, .stop] {
      let player = try AVAudioPlayer(data: cue.sound)
      #expect(player.duration > 0.1 && player.duration < 0.25)
    }
    #expect(RecordingCue.start.sound != RecordingCue.stop.sound)
  }

  @Test func waveformFollowsLoudness() async throws {
    let levels = await Waveform.levels(try Self.quietThenLoud(), bins: 40)
    #expect(levels.count == 40)
    // Skip the bins around the change, where AAC priming blurs the edge.
    #expect(levels[..<16].allSatisfy { $0 < 0.1 })
    #expect(levels[24...].allSatisfy { $0 > 0.9 })
    let silent = await Waveform.levels(try CaptureTests.silentRecording(), bins: 10)
    #expect(silent.count == 10 && silent.allSatisfy { $0 < 0.1 })
    #expect(await Waveform.levels(Data([1, 2, 3])).isEmpty)
  }

  @Test func meterLevelsAreClamped() {
    #expect(Waveform.level(decibels: -160) == 0)
    #expect(Waveform.level(decibels: -.infinity) == 0)
    #expect(Waveform.level(decibels: 0) == 1)
    #expect(Waveform.level(decibels: -25) == 0.5)
    #expect(Waveform.resample([0.1, 0.9, 0.2, 0.3], to: 2) == [0.9, 0.3])
    #expect(Waveform.resample([0.4], to: 3) == [0.4, 0.4, 0.4])
  }

  @Test func takeCanBeReviewedBeforeUse() throws {
    let data = try CaptureTests.silentRecording()
    let audio = SentenceAudio()
    audio.hold(data, word: true)
    #expect(audio.busy)
    #expect(audio.take == .init(data: data, word: true))
    try audio.play(data, word: true)
    #expect(audio.player?.isPlaying == true)
    #expect(audio.keep() == data)
    #expect(audio.player == nil)
    #expect(!audio.busy)
    #expect(audio.keep() == nil)

    audio.hold(data, word: false)
    audio.discard()
    #expect(audio.take == nil && !audio.busy)
  }
}
