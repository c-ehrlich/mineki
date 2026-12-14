import Foundation

/// Optional local model for Thai word boundaries. Files are created by
/// thai-benchmark --train. The package contains no precomputed weights.
public struct ThaiBoundaryModel: Sendable {
  // The header versions the alphabet, feature hashing and quantization together.
  package static let header = Data("ThaiGap1".utf8)
  package static let size = 1 << 22
  private let weights: [Int8]

  init(quantized: Data) {
    weights = quantized.map { Int8(bitPattern: $0) }
  }

  public init(data: Data) throws {
    guard data.count == Self.header.count + Self.size, data.starts(with: Self.header) else {
      throw CocoaError(.fileReadCorruptFile)
    }
    self.init(quantized: data.dropFirst(Self.header.count))
  }

  // Consider Thai consonants, leading vowels and punctuation. A tone mark
  // contributes context but is never treated as the beginning of a word.
  package static func eligible(_ scalars: [UInt32], at i: Int) -> Bool {
    let a = scalars[i - 1]
    let b = scalars[i]
    return (0xe01...0xe4e).contains(a)
      && ((0xe01...0xe2f).contains(b) || (0xe40...0xe46).contains(b))
  }

  // Hash short, position-specific scalar sequences touching or adjacent to
  // the cut. Fixed-width wrapping operations make the file portable across
  // builds. Swift's randomized Hasher would give different keys each launch.
  package static func features(
    _ scalars: [UInt32], at i: Int, into keys: inout [Int], buckets: Int = size
  ) {
    keys.removeAll(keepingCapacity: true)
    keys.append(0)
    for start in -6...1 {
      var hash = UInt32(start + 9) &* 0x9e37_79b9
      for j in start..<min(6, start + 6) {
        let c = scalars.indices.contains(i + j) ? scalars[i + j] : 32
        hash = (hash ^ c) &* 16_777_619
        if j >= -1 || (j == -2 && start >= -3) {
          let v = (hash ^ (hash >> 16)) &* 0x85eb_ca6b
          keys.append(Int((v ^ (v >> 13)) & UInt32(buckets - 1)))
        }
      }
    }
  }

  func score(_ text: String) -> BoundaryScores {
    let scalars = text.unicodeScalars.map(\.value)
    var keys = [Int]()
    var scores = BoundaryScores(count: text.utf16.count)
    var offset = 0
    for i in scalars.indices {
      if i > 0 && Self.eligible(scalars, at: i) {
        Self.features(scalars, at: i, into: &keys, buckets: weights.count)
        let logit = Double(keys.reduce(0) { $0 + Int(weights[$1]) }) / 32
        scores.add(logit: logit, at: offset)
      }
      offset += scalars[i] > 0xffff ? 2 : 1
    }
    scores.accumulate()
    return scores
  }
}

/// Log probabilities at the two endpoints and of no break strictly inside.
/// A prefix sum keeps scoring constant time even for many nested compounds.
struct BoundaryScores {
  private var boundary: [Double]
  private var interior: [Double]

  init(count: Int) {
    boundary = .init(repeating: 0, count: count + 1)
    interior = boundary
  }

  mutating func add(logit: Double, at offset: Int) {
    boundary[offset] = -log1p(exp(-logit))
    interior[offset] = -log1p(exp(logit))
  }

  mutating func accumulate() {
    for i in interior.indices.dropFirst() { interior[i] += interior[i - 1] }
  }

  func adjustment(_ span: Range<Int>) -> Int {
    let lo = span.lowerBound
    let hi = span.upperBound
    let endpoints = boundary[lo] + boundary[hi]
    let inside = interior[hi - 1] - interior[lo]
    // Adjacent interior predictions share most of their context. Downweight
    // the accumulated cost to avoid suppressing longer words.
    return Int((32 * endpoints + 10 * inside).rounded())
  }
}
