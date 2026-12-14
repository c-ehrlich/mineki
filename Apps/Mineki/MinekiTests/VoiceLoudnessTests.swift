import Foundation
import Testing

@testable import Mineki

struct VoiceLoudnessTests {
  static let rate = Double(VoiceLoudness.sampleRate)

  static func tone(seconds: Double, frequency: Double = 1_000, amplitude: Float) -> [Float] {
    (0..<Int(seconds * rate)).map { index in
      amplitude * Float(sin(2 * .pi * frequency * Double(index) / rate))
    }
  }

  @Test func matchesTheIndependentOneKilohertzReference() throws {
    // A full-scale 1 kHz sine has -3.0 LUFS because its RMS is -3 dBFS;
    // reducing its peak to 0.25 adds another -12.041 dB.
    let loudness = try #require(VoiceLoudness.integrated(Self.tone(seconds: 4, amplitude: 0.25)))
    #expect(abs(loudness - (-15.041)) < 0.15)
  }

  @Test func shortWordStillGetsALoudnessValue() throws {
    let loudness = try #require(VoiceLoudness.integrated(Self.tone(seconds: 0.12, amplitude: 0.5)))
    #expect(loudness > -30 && loudness < 0)
  }

  @Test func silenceReturnsNilAndIsNotChangedByNormalization() {
    var samples = [Float](repeating: 0, count: Int(Self.rate * 0.8))
    #expect(VoiceLoudness.integrated(samples) == nil)
    VoiceLoudness.normalize(&samples, target: -16)
    #expect(samples.allSatisfy { $0 == 0 })
  }

  @Test func materialBelowMinus60LUFSIsNotBoosted() throws {
    var samples = Self.tone(seconds: 1, amplitude: 0.001)
    let before = try #require(VoiceLoudness.integrated(samples))
    #expect(before < -60)
    VoiceLoudness.normalize(&samples, target: -16)
    #expect(samples == Self.tone(seconds: 1, amplitude: 0.001))
  }

  @Test func normalizationLeavesAACTruePeakHeadroom() throws {
    var samples = Self.tone(seconds: 2, frequency: 997, amplitude: 0.5)
    VoiceLoudness.normalize(&samples, target: -2)
    let peak = samples.map { abs(Double($0)) }.max() ?? 0
    #expect(peak <= pow(10.0, -2.0 / 20.0) + 0.01)
    #expect(try #require(VoiceLoudness.integrated(samples)) < -1.5)
  }
}
