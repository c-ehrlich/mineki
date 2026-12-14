import AVFoundation
import Testing

@testable import Mineki

struct RecordingProcessorTests {
  @Test func normalizesQuietAndLoudTakesEvenWithoutATrim() throws {
    for amplitude: Float in [0.015, 0.8] {
      let samples = VoiceLoudnessTests.tone(seconds: 1, amplitude: amplitude)
      let clip = try #require(RecordingProcessor.prepare(samples, isolate: { $0 }))
      let level = try #require(VoiceLoudness.integrated(clip))
      #expect(abs(level - RecordingProcessor.targetLUFS) < 0.1)
    }
  }

  @Test func cleanShortWordSkipsIsolationAndKeepsItsOnset() throws {
    let silence = [Float](repeating: 0, count: RecordingProcessor.rate)
    let word = VoiceLoudnessTests.tone(seconds: 0.22, amplitude: 0.024)
    let clip = try #require(
      RecordingProcessor.prepare(silence + word + silence) { _ in
        Issue.record("Isolation should be skipped for a clean recording")
        return nil
      })
    let first = try #require(clip.firstIndex { abs($0) > 0.001 })
    #expect(abs(Double(first) / Double(RecordingProcessor.rate) - SilenceTrim.lead) < 0.025)
    let level = try #require(VoiceLoudness.integrated(clip))
    #expect(abs(level - RecordingProcessor.targetLUFS) < 0.1)
  }

  @Test func bypassesSilenceShortClipsAndDestructiveIsolation() {
    let samples = VoiceLoudnessTests.tone(seconds: 1, amplitude: 0.1)
    #expect(RecordingProcessor.prepare([0, 0.1, 0]) == nil)
    #expect(RecordingProcessor.prepare(Array(repeating: 0, count: samples.count)) == nil)
    #expect(RecordingProcessor.prepare(samples, isolate: { $0.map { $0 * 0.1 } }) == nil)
    #expect(RecordingProcessor.prepare(samples, isolate: { _ in [.nan] }) == nil)
  }

  @Test func offlineIsolationProducesFiniteAudioAndFlushesTheLastWord() throws {
    let input = VoiceLoudnessTests.tone(seconds: 0.6, amplitude: 0.1)
    let output = try #require(try VoiceIsolation.render(input))
    #expect(output.count == input.count)
    #expect(output.allSatisfy { $0.isFinite })
    // Even when the speech model rejects the tone, the dry 5% stays audible.
    #expect(output.suffix(480).contains { abs($0) > 0.0001 })
  }

  @Test func isolationUnavailableStillLevelsTheTake() throws {
    let samples = VoiceLoudnessTests.tone(seconds: 1, amplitude: 0.1)
    let clip = try #require(RecordingProcessor.prepare(samples, isolate: { _ in nil }))
    let level = try #require(VoiceLoudness.integrated(clip))
    #expect(abs(level - RecordingProcessor.targetLUFS) < 0.1)
  }

  @MainActor @Test func interruptedReviewKeepsOriginalAndCannotOverwriteAnotherTake() async throws {
    let audio = SentenceAudio()
    let original = try RecordingTests.quietThenLoud()
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).m4a")
    try original.write(to: url)
    try audio.review(url, word: false, process: true)
    let pending = try #require(audio.processing)
    #expect(audio.busy)
    #expect(audio.keep() == original)
    audio.hold(Data([42]), word: true)
    await pending.value
    #expect(!FileManager.default.fileExists(atPath: url.path))
    #expect(audio.take == .init(data: Data([42]), word: true))
  }
}
