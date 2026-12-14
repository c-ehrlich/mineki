import AVFoundation
import Foundation
import Testing

@testable import Mineki

@MainActor
struct SilenceTrimTests {
  static let rate = Double(RecordingProcessor.rate)

  /// Quiet room noise with a 220 Hz tone standing in for speech.
  static func clip(
    seconds: Double, speech: [ClosedRange<Double>], level: Float = 0.3, noise: Float = 0.001
  ) -> [Float] {
    (0..<Int(seconds * rate)).map { index -> Float in
      let time = Double(index) / rate
      let hiss = Float.random(in: -noise...noise)
      guard speech.contains(where: { $0.contains(time) }) else { return hiss }
      return hiss + level * Float(sin(2 * .pi * 220 * time))
    }
  }

  static func span(_ samples: [Float]) -> (start: Double, end: Double)? {
    samples.withUnsafeBufferPointer { buffer in
      SilenceTrim.span(of: buffer, sampleRate: rate).map {
        (Double($0.lowerBound) / rate, Double($0.upperBound) / rate)
      }
    }
  }

  @Test func trimsSilenceAroundSpeechAndKeepsAMargin() throws {
    let kept = try #require(Self.span(Self.clip(seconds: 3, speech: [0.8...1.6])))
    #expect(abs(kept.start - (0.8 - SilenceTrim.lead)) < 0.03)
    #expect(abs(kept.end - (1.6 + SilenceTrim.tail)) < 0.03)
  }

  @Test func keepsPausesBetweenWords() throws {
    let kept = try #require(Self.span(Self.clip(seconds: 4, speech: [0.5...1, 2...2.6])))
    #expect(abs(kept.start - (0.5 - SilenceTrim.lead)) < 0.03)
    #expect(abs(kept.end - (2.6 + SilenceTrim.tail)) < 0.03)
  }

  @Test func ignoresATapOnStop() throws {
    var samples = Self.clip(seconds: 3, speech: [0.5...1.2])
    let tap = Int(2.9 * Self.rate)
    for index in tap..<tap + 300 { samples[index] = 0.9 }
    let kept = try #require(Self.span(samples))
    #expect(abs(kept.end - (1.2 + SilenceTrim.tail)) < 0.03)
  }

  @Test func keepsClipsWithoutClearSilence() {
    #expect(Self.span(Self.clip(seconds: 2, speech: [0...2])) == nil)
    #expect(Self.span(Self.clip(seconds: 2, speech: [])) == nil)
    #expect(Self.span(Self.clip(seconds: 2, speech: [0.1...1.9])) == nil)
    #expect(Self.span([]) == nil)
  }

  @Test func trimmedRecordingIsShorterAndPlayable() async throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).m4a")
    defer { try? FileManager.default.removeItem(at: url) }
    let samples = Self.clip(seconds: 3, speech: [1...1.5], noise: 0)
    do {
      let file = try AVAudioFile(forWriting: url, settings: RecordingProcessor.settings)
      let buffer = try #require(
        AVAudioPCMBuffer(
          pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(samples.count)))
      buffer.frameLength = AVAudioFrameCount(samples.count)
      buffer.floatChannelData?[0].update(from: samples, count: samples.count)
      try file.write(from: buffer)
    }
    let audio = SentenceAudio()
    try audio.review(url, word: true, process: true)
    await audio.processing?.value
    #expect(audio.processing == nil)
    #expect(audio.take?.word == true)
    let data = try #require(audio.keep())
    #expect(!FileManager.default.fileExists(atPath: url.path))
    let expected = 0.5 + SilenceTrim.lead + SilenceTrim.tail
    #expect(abs(SentenceAudio.duration(data) - expected) < 0.1)
  }
}
