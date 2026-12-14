import Foundation

/// On-disk format shared with the offline trainer. The version fixes the hash
/// functions, quantization scales and order of the two profiles.
package struct AdaptiveArchive: Codable {
  package static let version = 1
  package static let selectorSize = 1 << 17
  package static let boundarySize = 1 << 21

  package struct Profile: Codable {
    let counts: [String: ThaiEvidence]
    let weights: Data

    package init(counts: [String: ThaiEvidence], weights: Data) {
      self.counts = counts
      self.weights = weights
    }
  }

  let version: Int
  let selector: Data
  let primary: Profile
  let alternate: Profile

  package init(selector: Data, primary: Profile, alternate: Profile) {
    version = Self.version
    self.selector = selector
    self.primary = primary
    self.alternate = alternate
  }

  static func decode(_ data: Data) throws -> Self {
    let archive = try PropertyListDecoder().decode(Self.self, from: data)
    guard archive.version == version,
      archive.selector.count == selectorSize,
      archive.primary.weights.count == boundarySize,
      archive.alternate.weights.count == boundarySize
    else { throw CocoaError(.fileReadCorruptFile) }
    return archive
  }

  /// Hash one to four adjacent Unicode scalars. Outer whitespace is often
  /// specific to a file format, so ignore it for both training and inference.
  package static func features(_ text: String, into keys: inout [Int]) {
    keys.removeAll(keepingCapacity: true)
    let scalars = text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.map(\.value)
    for i in scalars.indices {
      var hash: UInt32 = 0
      for j in i..<min(i + 4, scalars.count) {
        hash = (hash &* 16_777_619) ^ scalars[j]
        let value = (hash ^ (hash >> 16)) &* 0x85eb_ca6b
        keys.append(Int((value ^ (value >> 13)) & UInt32(selectorSize - 1)))
      }
    }
  }
}

struct ProfileSelector: Sendable {
  let weights: [Int8]

  func prefersAlternate(_ text: String) -> Bool {
    var keys: [Int] = []
    AdaptiveArchive.features(text, into: &keys)
    // Match training's square-root length normalization. The primary profile
    // wins close calls, including empty input or a zero score.
    let score = keys.reduce(0) { $0 + Int(weights[$1]) }
    // The selector stores 16 units per logit. See AdaptiveBenchmark.md for calibration.
    return Double(score) < -7 * 16 * sqrt(Double(keys.count))
  }
}
