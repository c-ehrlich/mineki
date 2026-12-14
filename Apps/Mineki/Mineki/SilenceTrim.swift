import Foundation

/// Removes the quiet stretches before and after speech in a finished recording,
/// keeping a short margin so soft onsets and trailing sounds stay intact.
enum SilenceTrim {
  /// Loudness is measured over windows of this length.
  static let window: TimeInterval = 0.02
  /// Speech must stay loud for this many windows, so a tap on the phone
  /// or the Stop button does not count as speech.
  static let sustained = 3
  /// Kept before the first and after the last loud window.
  static let lead: TimeInterval = 0.15
  static let tail: TimeInterval = 0.3
  /// Clips whose speech stands out from the background by less than this keep
  /// their full length.
  static let contrast: Float = 15
  /// Shorter cuts are not worth re-encoding the clip.
  static let minimumCut: TimeInterval = 0.1

  /// The range of samples to keep, or `nil` to keep the whole clip.
  static func span(of samples: UnsafeBufferPointer<Float>, sampleRate: Double) -> Range<Int>? {
    let size = max(1, Int(sampleRate * window))
    let levels = stride(from: 0, to: samples.count - size + 1, by: size).map { start -> Float in
      var energy: Float = 0
      for sample in samples[start..<start + size] { energy += sample * sample }
      return 10 * log10(max(energy / Float(size), 1e-12))
    }
    guard levels.count >= sustained * 2, let peak = levels.max() else { return nil }
    let noise = levels.sorted()[levels.count / 10]
    guard peak - noise >= contrast else { return nil }
    let threshold = noise + (peak - noise) / 4
    let runs = (0...levels.count - sustained).filter { start in
      levels[start..<start + sustained].allSatisfy { $0 >= threshold }
    }
    guard let first = runs.first, let last = runs.last.map({ $0 + sustained }) else { return nil }
    let start = max(0, first * size - Int(sampleRate * lead))
    let end = min(samples.count, last * size + Int(sampleRate * tail))
    let cut = Double(start + samples.count - end) / sampleRate
    return cut < minimumCut ? nil : start..<end
  }
}
