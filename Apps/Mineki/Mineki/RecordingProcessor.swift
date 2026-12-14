import AVFoundation

/// Only microphone takes go through this path. Imported audio stays untouched.
enum RecordingProcessor {
  static let rate = 48_000
  static let targetLUFS = -21.0

  static var settings: [String: Any] {
    [
      AVFormatIDKey: kAudioFormatMPEG4AAC,
      AVSampleRateKey: rate,
      AVNumberOfChannelsKey: 1,
      AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
    ]
  }

  #if compiler(>=6.2)
    @concurrent
  #endif
  static func finish(_ url: URL) async -> Data? {
    defer { try? FileManager.default.removeItem(at: url) }
    guard !Task.isCancelled else { return nil }
    return try? process(url)
  }

  /// Return nil to keep the recorder's playable AAC. Bound the full-buffer
  /// processing cost for a recording accidentally left running.
  static func process(_ url: URL) throws -> Data? {
    let file = try AVAudioFile(forReading: url)
    let format = file.processingFormat
    guard format.channelCount == 1, format.sampleRate == Double(rate),
      file.length > 0, file.length <= rate * 60,
      let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length))
    else { return nil }
    try file.read(into: input)
    guard let channel = input.floatChannelData?[0] else { return nil }
    let samples = Array(UnsafeBufferPointer(start: channel, count: Int(input.frameLength)))
    guard let cleaned = prepare(samples), !Task.isCancelled else { return nil }

    let output = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).m4a")
    defer { try? FileManager.default.removeItem(at: output) }
    do {
      let writer = try AVAudioFile(forWriting: output, settings: settings)
      guard
        let buffer = AVAudioPCMBuffer(
          pcmFormat: writer.processingFormat, frameCapacity: AVAudioFrameCount(cleaned.count)),
        let target = buffer.floatChannelData?[0]
      else { return nil }
      buffer.frameLength = buffer.frameCapacity
      cleaned.withUnsafeBufferPointer {
        if let base = $0.baseAddress { target.update(from: base, count: cleaned.count) }
      }
      try writer.write(from: buffer)
    }
    return try Data(contentsOf: output)
  }

  static func prepare(
    _ samples: [Float], isolate: ([Float]) throws -> [Float]? = VoiceIsolation.render
  ) -> [Float]? {
    guard samples.count >= rate * 12 / 100, samples.allSatisfy(\.isFinite) else { return nil }
    let levels = speechLevels(samples)
    let sorted = levels.sorted()
    guard let peak = sorted.last, peak > 1e-6 else { return nil }
    var speech = samples
    // Skip isolation when the room is already quiet, including isolated
    // words that a speech model may mistake for background noise.
    let quiet = sorted[sorted.count * 15 / 100]
    let loud = sorted[sorted.count * 9 / 10]
    let cleanContrast = pow(10.0, 45.0 / 20)
    if loud < quiet * cleanContrast {
      let filtered = RecordingHum.filtered(samples)
      guard !Task.isCancelled else { return nil }
      if let isolated = try? isolate(filtered) {
        guard isolated.count == samples.count, isolated.allSatisfy(\.isFinite),
          preservesSpeech(levels, speechLevels(isolated))
        else { return nil }
        speech = isolated
      } else {
        speech = filtered
      }
    }
    guard !Task.isCancelled else { return nil }
    let span =
      speech.withUnsafeBufferPointer {
        SilenceTrim.span(of: $0, sampleRate: Double(rate))
      } ?? speech.indices
    var clip = Array(speech[span])
    VoiceLoudness.normalize(&clip, target: targetLUFS)
    // Leave room for AAC packet rounding when Stop lands on a syllable.
    if speech.count - span.upperBound < rate / 25 {
      clip.append(contentsOf: repeatElement(0, count: rate / 20))
    }
    return clip
  }

  /// RMS in 20 ms windows above the hum, so removing bass doesn't register as lost speech.
  private static func speechLevels(_ samples: [Float]) -> [Double] {
    let frame = rate / 50
    var previous = 0.0
    var high = 0.0
    var second = 0.0
    let decay = exp(-2 * Double.pi * 200 / Double(rate))
    return stride(from: 0, through: samples.count - frame, by: frame).map { start in
      var power = 0.0
      for sample in samples[start..<start + frame] {
        let first = decay * (high + Double(sample) - previous)
        second = decay * (second + first - high)
        previous = Double(sample)
        high = first
        power += second * second
      }
      return sqrt(power / Double(frame))
    }
  }

  /// Competing voices can fool isolation into suppressing the speaker.
  /// Reject a large loss in the strongest frames, or a smaller loss when
  /// the rhythm of the output no longer matches the take.
  private static func preservesSpeech(_ before: [Double], _ after: [Double]) -> Bool {
    let threshold = before.sorted()[before.count * 4 / 5]
    let meanX = before.reduce(0, +) / Double(before.count)
    let meanY = after.reduce(0, +) / Double(after.count)
    var input = 0.0
    var output = 0.0
    var xx = 0.0
    var xy = 0.0
    var yy = 0.0
    for (x, y) in zip(before, after) {
      if x >= threshold {
        input += x * x
        output += y * y
      }
      xx += (x - meanX) * (x - meanX)
      yy += (y - meanY) * (y - meanY)
      xy += (x - meanX) * (y - meanY)
    }
    return output >= input * 0.5 || (output >= input * 0.1 && xy > 0.75 * sqrt(xx * yy))
  }
}
