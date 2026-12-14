import Accelerate
import Foundation

enum RecordingHum {
  private static let rate = Double(RecordingProcessor.rate)
  private static let decimation = 32
  private static let analysisRate = rate / Double(decimation)

  static func filtered(_ samples: [Float]) -> [Float] {
    guard samples.count > 1 else { return samples }
    // Third-order Butterworth high-pass at 69 Hz for 48 kHz mono input.
    let highPassed = zeroPhase(
      samples,
      coefficients: [
        0.991008557392802, -0.991008557392802, 0, -0.991008466116205, 0,
        1, -2, 1, -1.990927437522861, 0.991008648669399,
      ])
    guard samples.count >= Int(rate * 0.64), let frequency = persistentTone(highPassed)
    else { return highPassed }

    // A narrow 7 Hz notch leaves nearby voice harmonics intact.
    let scale = 1 / (1 + tan(.pi * 7 / rate))
    let middle = -2 * cos(2 * .pi * frequency / rate) * scale
    return zeroPhase(highPassed, coefficients: [scale, middle, scale, middle, 2 * scale - 1])
  }

  private static func zeroPhase(_ samples: [Float], coefficients: [Double]) -> [Float] {
    func pass(_ input: [Float]) -> [Float] {
      guard
        var filter = vDSP.Biquad(
          coefficients: coefficients, channelCount: 1, sectionCount: UInt(coefficients.count / 5),
          ofType: Float.self)
      else { return input }
      return filter.apply(input: input)
    }
    // Reflect the edges so filter startup doesn't add a click to a short word.
    let pad = min(4800, samples.count - 1)
    var padded = Array(samples[1...pad].reversed())
    padded += samples
    padded += samples.dropLast().suffix(pad).reversed()
    let backward = pass(Array(pass(padded).reversed()))
    return Array(backward[pad..<(pad + samples.count)].reversed())
  }

  private static func persistentTone(_ samples: [Float]) -> Double? {
    // Average down to 1.5 kHz for the search only. Zero padding gives enough
    // frequency resolution to follow the phase of a tone between FFT bins.
    let signal = stride(from: 0, through: samples.count - decimation, by: decimation).map {
      Double(vDSP.mean(samples[$0..<($0 + decimation)]))
    }
    var size = 1
    while size < signal.count * 4 { size *= 2 }
    guard
      let fft = try? vDSP.DiscreteFourierTransform(
        count: size, direction: .forward, transformType: .complexComplex, ofType: Double.self)
    else { return nil }
    let window = vDSP.window(
      ofType: Double.self, usingSequence: .hanningDenormalized, count: signal.count,
      isHalfWindow: false)
    var padded = vDSP.multiply(signal, window)
    padded += repeatElement(0, count: size - signal.count)
    let (real, imag) = fft.transform(real: padded, imaginary: [Double](repeating: 0, count: size))
    let step = analysisRate / Double(size)
    let bins = Int(ceil(72 / step))...Int(180 / step)
    guard let bin = bins.max(by: { hypot(real[$0], imag[$0]) < hypot(real[$1], imag[$1]) })
    else { return nil }
    let frequency = Double(bin) * step

    // Check phase and amplitude across 160 ms windows. A voice can be the
    // strongest low frequency yet rarely sustains both throughout a take.
    let block = Int(analysisRate * 0.16)
    let weights = vDSP.window(
      ofType: Double.self, usingSequence: .hanningDenormalized, count: block, isHalfWindow: false)
    var strengths: [Double] = []
    var phaseX = 0.0
    var phaseY = 0.0
    for start in stride(from: 0, through: signal.count - block, by: block) {
      var x = 0.0
      var y = 0.0
      for i in 0..<block {
        let angle = 2 * .pi * frequency * Double(start + i) / analysisRate
        let sample = signal[start + i] * weights[i]
        x += sample * cos(angle)
        y += sample * sin(angle)
      }
      let strength = hypot(x, y)
      strengths.append(strength)
      if strength > 1e-10 {
        phaseX += x / strength
        phaseY += y / strength
      }
    }
    strengths.sort()
    let count = strengths.count
    guard hypot(phaseX, phaseY) >= 0.86 * Double(count),
      strengths[count * 4 / 5] <= 2.5 * strengths[count / 5]
    else { return nil }
    return frequency
  }
}
