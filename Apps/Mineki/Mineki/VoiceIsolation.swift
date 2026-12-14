import AVFoundation

/// Runs Apple's speech model offline. No input tap or changes to the recording session.
enum VoiceIsolation {
  static func render(_ samples: [Float]) throws -> [Float]? {
    var description = AudioComponentDescription(
      componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_AUSoundIsolation,
      componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
    guard AudioComponentFindNext(nil, &description) != nil,
      let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)
    else { return nil }

    let engine = AVAudioEngine()
    let player = AVAudioPlayerNode()
    let effect = AVAudioUnitEffect(audioComponentDescription: description)
    engine.attach(player)
    engine.attach(effect)
    engine.connect(player, to: effect, format: format)
    engine.connect(effect, to: engine.mainMixerNode, format: format)
    guard let parameters = effect.auAudioUnit.parameterTree,
      let mix = parameters.parameter(
        withAddress: AUParameterAddress(kAUSoundIsolationParam_WetDryMixPercent)),
      let model = parameters.parameter(
        withAddress: AUParameterAddress(kAUSoundIsolationParam_SoundToIsolate))
    else { return nil }

    // The unit reports zero latency on some systems. Measured at 48 kHz, the
    // high-quality model delays audio by ~92.5 ms and Voice by ~56.3 ms.
    let delay: Int
    if #available(iOS 18, macOS 15, *) {
      model.value = AUValue(kAUSoundIsolationSoundType_HighQualityVoice)
      delay = 4440
    } else {
      model.value = AUValue(kAUSoundIsolationSoundType_Voice)
      delay = 2700
    }
    mix.value = 95

    // Give the model context on both sides, including when Stop came mid-word.
    let padding = 12_000
    let count = samples.count + 2 * padding
    let chunk: AVAudioFrameCount = 4096
    guard let source = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
      let input = source.floatChannelData?[0],
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk),
      let output = buffer.floatChannelData?[0]
    else { return nil }
    source.frameLength = source.frameCapacity
    input.update(repeating: 0, count: count)
    samples.withUnsafeBufferPointer {
      if let base = $0.baseAddress { (input + padding).update(from: base, count: samples.count) }
    }

    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: chunk)
    try engine.start()
    defer { engine.stop() }
    player.scheduleBuffer(source)
    player.play()

    var result = [Float]()
    result.reserveCapacity(samples.count)
    let start = padding + delay
    let end = start + samples.count
    var position = 0
    while position < end {
      try Task.checkCancellation()
      let size = min(Int(chunk), end - position)
      guard try engine.renderOffline(AVAudioFrameCount(size), to: buffer) == .success,
        buffer.frameLength == size
      else { return nil }
      let skip = max(0, start - position)
      if skip < size {
        result.append(contentsOf: UnsafeBufferPointer(start: output + skip, count: size - skip))
      }
      position += size
    }
    return result
  }
}
