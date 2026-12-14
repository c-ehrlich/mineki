import Accelerate
import Foundation

enum VoiceLoudness {
  static let sampleRate = RecordingProcessor.rate

  /// Mono BS.1770 integrated loudness. For words shorter than one 400 ms
  /// block, measure just the available audio instead of adding silence.
  static func integrated(_ samples: [Float]) -> Double? {
    guard !samples.isEmpty else { return nil }
    // K-weighting at 48 kHz, high shelf followed by the RLB high-pass.
    guard
      var weighting = vDSP.Biquad(
        coefficients: [
          1.53512485958697, -2.69169618940638, 1.19839281085285, -1.69065929318241,
          0.73248077421585,
          1, -2, 1, -1.99004745483398, 0.990072250366621,
        ], channelCount: 1, sectionCount: 2, ofType: Float.self)
    else { return nil }
    let filtered = weighting.apply(input: samples)
    let step = sampleRate / 10
    let block = min(4 * step, samples.count)
    let absoluteGate = pow(10.0, (-70 + 0.691) / 10)
    var powers: [Double] = []
    for start in stride(from: 0, through: samples.count - block, by: step) {
      let power = Double(vDSP.meanSquare(filtered[start..<(start + block)]))
      if power >= absoluteGate { powers.append(power) }
    }
    guard !powers.isEmpty else { return nil }
    // Exclude blocks more than 10 LU below the first pass.
    let relativeGate = vDSP.mean(powers) / 10
    let gated = powers.filter { $0 >= relativeGate }
    return -0.691 + 10 * log10(vDSP.mean(gated))
  }

  /// Keep dynamics intact. Limit gain on very quiet takes and leave 2 dB
  /// above the estimated peak for AAC encoding.
  static func normalize(_ samples: inout [Float], target: Double) {
    guard let level = integrated(samples), level >= -60 else { return }
    let desired = pow(10, min(27, target - level) / 20)
    let headroom = pow(10, -2.0 / 20) / intersamplePeak(samples)
    vDSP.multiply(Float(min(desired, headroom)), samples, result: &samples)
  }

  /// Estimate peaks at quarter-sample intervals with cubic interpolation.
  private static func intersamplePeak(_ samples: [Float]) -> Double {
    var peak = Double(vDSP.maximumMagnitude(samples))
    for i in 0..<(samples.count - 1) {
      let a = Double(samples[max(0, i - 1)])
      let b = Double(samples[i])
      let c = Double(samples[i + 1])
      let d = Double(samples[min(i + 2, samples.count - 1)])
      let linear = c - a
      let quadratic = 2 * a - 5 * b + 4 * c - d
      let cubic = 3 * (b - c) + d - a
      for j in 1...3 {
        let t = Double(j) / 4
        let value = b + 0.5 * t * (linear + t * (quadratic + t * cubic))
        peak = max(peak, abs(value))
      }
    }
    return peak
  }
}
