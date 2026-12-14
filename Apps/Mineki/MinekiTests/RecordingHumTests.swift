import Foundation
import Testing

@testable import Mineki

struct RecordingHumTests {
  static let rate = 48_000.0

  static func tone(
    frequency: Double,
    seconds: Double,
    amplitude: Float = 0.2,
    start: Double = 0,
    phase: Double = 0
  ) -> [Float] {
    (0..<Int(seconds * rate)).map { index in
      let time = Double(index) / rate
      guard time >= start else { return 0 }
      return amplitude * Float(sin(2 * .pi * frequency * time + phase))
    }
  }

  static func amplitude(_ samples: [Float], frequency: Double) -> Double {
    var sine = 0.0
    var cosine = 0.0
    for (index, sample) in samples.enumerated() {
      let phase = 2 * .pi * frequency * Double(index) / rate
      sine += Double(sample) * sin(phase)
      cosine += Double(sample) * cos(phase)
    }
    return 2 * hypot(sine, cosine) / Double(max(samples.count, 1))
  }

  @Test func removesSteadyHumButKeepsSpeechBand() {
    let count = Int(3 * Self.rate)
    let samples = (0..<count).map { index -> Float in
      let time = Double(index) / Self.rate
      return 0.12 * Float(sin(2 * .pi * 96.82 * time))
        + 0.18 * Float(sin(2 * .pi * 440 * time))
    }

    let filtered = RecordingHum.filtered(samples)
    #expect(
      Self.amplitude(filtered, frequency: 96.82) < Self.amplitude(samples, frequency: 96.82) * 0.25)
    #expect(
      Self.amplitude(filtered, frequency: 440) > Self.amplitude(samples, frequency: 440) * 0.75)
  }

  @Test func doesNotNotchChangingTone() {
    let count = Int(3 * Self.rate)
    let samples = (0..<count).map { index -> Float in
      let time = Double(index) / Self.rate
      let frequency = time < 1.5 ? 100.0 : 145.0
      return 0.2 * Float(sin(2 * .pi * frequency * time))
    }

    let filtered = RecordingHum.filtered(samples)
    #expect(
      Self.amplitude(filtered, frequency: 100) > Self.amplitude(samples, frequency: 100) * 0.65)
    #expect(
      Self.amplitude(filtered, frequency: 145) > Self.amplitude(samples, frequency: 145) * 0.65)
  }

  @Test func doesNotTreatVoiceStartingAfterQuietAsHum() {
    let samples = Self.tone(frequency: 120, seconds: 2.4, amplitude: 0.2, start: 0.8)
    let filtered = RecordingHum.filtered(samples)
    #expect(
      Self.amplitude(filtered, frequency: 120) > Self.amplitude(samples, frequency: 120) * 0.8)
  }

  @Test func handlesShortClipsAndSilence() {
    let short = Self.tone(frequency: 120, seconds: 0.1)
    #expect(RecordingHum.filtered(short).count == short.count)
    #expect(RecordingHum.filtered([]).isEmpty)

    let silence = Array(repeating: Float.zero, count: Int(Self.rate * 2))
    #expect(RecordingHum.filtered(silence).allSatisfy { abs($0) < 0.000_001 })
  }
}
