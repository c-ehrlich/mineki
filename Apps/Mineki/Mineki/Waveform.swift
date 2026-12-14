import AVFoundation
import SwiftUI

/// Short tones that mark the start and end of a recording, like dictation.
/// They are synthesized so no audio asset or private system sound is needed.
enum RecordingCue {
  case start, stop

  var sound: Data {
    switch self {
    case .start: Self.wav([(660, 0.07), (990, 0.09)])
    case .stop: Self.wav([(990, 0.07), (660, 0.09)])
    }
  }

  /// Mono 16-bit PCM WAV with a quick attack and decay on each note.
  static func wav(_ notes: [(frequency: Double, duration: Double)], rate: Int = 44_100) -> Data {
    var samples: [Int16] = []
    for note in notes {
      let count = Int(note.duration * Double(rate))
      let attack = Double(rate) * 0.005
      for index in 0..<count {
        let position = Double(index)
        let envelope = min(1, position / attack) * pow(1 - position / Double(count), 2)
        let value = sin(2 * .pi * note.frequency * position / Double(rate)) * envelope * 0.35
        samples.append(Int16(value * Double(Int16.max)))
      }
    }
    var data = Data()
    func append<T: FixedWidthInteger>(_ value: T) {
      withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
    let bytes = UInt32(samples.count * 2)
    data.append(contentsOf: Array("RIFF".utf8))
    append(36 + bytes)
    data.append(contentsOf: Array("WAVEfmt ".utf8))
    append(UInt32(16))
    append(UInt16(1))  // PCM
    append(UInt16(1))  // mono
    append(UInt32(rate))
    append(UInt32(rate * 2))
    append(UInt16(2))
    append(UInt16(16))
    data.append(contentsOf: Array("data".utf8))
    append(bytes)
    for sample in samples { append(sample) }
    return data
  }
}

enum Waveform {
  /// Quieter than this reads as silence on screen.
  static let floor: Float = -50

  /// Maps decibels from the recorder's meter or a clip's RMS to 0...1.
  static func level(decibels: Float) -> Float {
    guard decibels.isFinite else { return 0 }
    return min(1, max(0, (decibels - floor) / -floor))
  }

  /// Loudness of a recorded clip in `bins` equal slices, for drawing.
  static func levels(_ data: Data, bins: Int = 120) async -> [Float] {
    await Task.detached(priority: .userInitiated) { compute(data, bins: bins) }.value
  }

  static func compute(_ data: Data, bins: Int) -> [Float] {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).m4a")
    defer { try? FileManager.default.removeItem(at: url) }
    guard (try? data.write(to: url)) != nil,
      let file = try? AVAudioFile(forReading: url),
      file.length > 0,
      let buffer = AVAudioPCMBuffer(
        pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
      (try? file.read(into: buffer)) != nil,
      let samples = buffer.floatChannelData?[0]
    else { return [] }
    let frames = Int(buffer.frameLength)
    let count = min(bins, frames)
    guard count > 0 else { return [] }
    let levels = (0..<count).map { bin in
      let start = bin * frames / count
      let end = max(start + 1, (bin + 1) * frames / count)
      var sum: Float = 0
      for index in start..<end { sum += samples[index] * samples[index] }
      let rms = (sum / Float(end - start)).squareRoot()
      return level(decibels: 20 * log10(max(rms, 1e-7)))
    }
    // Scale to the loudest moment like other voice recorders, so quiet takes
    // still show their shape. Near-silent clips stay flat.
    let peak = levels.max() ?? 0
    return peak > 0.1 ? levels.map { $0 / peak } : levels
  }

  /// Fits `levels` to `count` bars, keeping the loudest value in each group.
  static func resample(_ levels: [Float], to count: Int) -> [Float] {
    guard !levels.isEmpty, count > 0 else { return [] }
    return (0..<count).map { bar in
      let start = bar * levels.count / count
      let end = max(start + 1, (bar + 1) * levels.count / count)
      return levels[start..<min(end, levels.count)].max() ?? 0
    }
  }
}

struct WaveformView: View {
  let levels: [Float]
  /// Fraction already played. Bars before it use the tint.
  var progress: Double?
  /// Live input: newest level on the right, scrolling left.
  var live = false
  var tint: Color = .accentColor

  var body: some View {
    Canvas { context, size in
      let bar: CGFloat = 3
      let step: CGFloat = 5
      let count = max(1, Int((size.width + step - bar) / step))
      let values: [Float]
      if live || levels.isEmpty {
        let recent = Array(levels.suffix(count))
        values = Array(repeating: 0, count: count - recent.count) + recent
      } else {
        values = Waveform.resample(levels, to: count)
      }
      for (index, value) in values.enumerated() {
        let height = max(bar, CGFloat(value) * size.height)
        let rect = CGRect(
          x: CGFloat(index) * step, y: (size.height - height) / 2, width: bar, height: height)
        let played = progress.map { (Double(index) + 0.5) / Double(values.count) <= $0 } ?? true
        context.fill(
          Path(roundedRect: rect, cornerRadius: bar / 2),
          with: .color(played ? tint : Color.secondary.opacity(0.35)))
      }
    }
    .accessibilityHidden(true)
  }
}
