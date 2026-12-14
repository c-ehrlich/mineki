import Foundation
import ThaiLookup

private struct TrainingRow {
  let scalars: [UInt32]
  let cuts: [Int]
  let labels: [Bool]

  init(_ words: [String]) {
    var scalars = [UInt32]()
    var labels = [Bool]()
    for word in words {
      for (offset, scalar) in word.unicodeScalars.enumerated() {
        scalars.append(scalar.value)
        labels.append(offset == 0)
      }
    }
    self.scalars = scalars
    self.labels = labels
    cuts = scalars.indices.dropFirst().filter { ThaiBoundaryModel.eligible(scalars, at: $0) }
  }
}

private func readRows(_ path: String) throws -> [TrainingRow] {
  let decoder = JSONDecoder()
  let rows = try String(contentsOfFile: path, encoding: .utf8)
    .split(separator: "\n").map { line in
      TrainingRow(try decoder.decode([String].self, from: Data(line.utf8)))
    }
  guard rows.contains(where: { !$0.cuts.isEmpty }) else { throw CocoaError(.fileReadCorruptFile) }
  return rows
}

/// Logistic regression with per-feature AdaGrad steps. Keep training out of the iOS library.
private func trainWeights(_ rows: [TrainingRow], buckets: Int) -> Data {
  var weights = [Float](repeating: 0, count: buckets)
  var sums = [Float](repeating: 1, count: buckets)
  var keys = [Int]()
  for _ in 0..<3 {
    for row in rows {
      for i in row.cuts {
        ThaiBoundaryModel.features(row.scalars, at: i, into: &keys, buckets: buckets)
        let score = keys.reduce(Float(0)) { $0 + weights[$1] }
        let gradient = (row.labels[i] ? Float(1) : 0) - 1 / (1 + exp(-score))
        if abs(gradient) < 0.001 { continue }
        for key in keys {
          sums[key] += gradient * gradient
          weights[key] += 0.09 * gradient / sqrt(sums[key])
        }
      }
    }
  }
  return quantize(weights, scale: 32)
}

private func quantize(_ weights: [Float], scale: Float) -> Data {
  Data(weights.map { UInt8(bitPattern: Int8(clamping: Int(($0 * scale).rounded()))) })
}

func train(input: String, output: String) throws {
  var data = ThaiBoundaryModel.header
  data.append(trainWeights(try readRows(input), buckets: ThaiBoundaryModel.size))
  try data.write(to: URL(fileURLWithPath: output), options: .atomic)
}

// Fit the selector on raw sentences. Alternate equally between the two sources
// so a larger corpus does not automatically become the default.
private func trainSelector(primary: [TrainingRow], alternate: [TrainingRow]) -> Data {
  var weights = [Float](repeating: 0, count: AdaptiveArchive.selectorSize)
  var sums = [Float](repeating: 0.01, count: weights.count)
  var keys = [Int]()
  func update(_ text: String, target: Float) {
    AdaptiveArchive.features(text, into: &keys)
    let scale = 1 / sqrt(Float(max(1, keys.count)))
    let score = keys.reduce(Float(0)) { $0 + weights[$1] } * scale
    let gradient = (target - 1 / (1 + exp(-score))) * scale
    for key in keys {
      sums[key] += gradient * gradient
      weights[key] += 0.3 * gradient / sqrt(sums[key])
    }
  }
  func trimmed(_ row: TrainingRow) -> String.UnicodeScalarView {
    String(decoding: row.scalars, as: UTF32.self)
      .trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars
  }
  // Match excerpt lengths to avoid learning a corpus's line length limit.
  // Vary the starts deterministically on successive trips through the smaller source.
  for i in 0..<(4 * max(primary.count, alternate.count)) {
    let a = trimmed(primary[i % primary.count])
    let b = trimmed(alternate[i % alternate.count])
    let width = min(a.count, b.count, 256)
    let startA = (i * 2729) % (a.count - width + 1)
    let startB = (i * 7919) % (b.count - width + 1)
    update(String(b.dropFirst(startB).prefix(width)), target: 0)
    update(String(a.dropFirst(startA).prefix(width)), target: 1)
  }
  return quantize(weights, scale: 16)
}

func trainAdaptive(
  primary: String, primaryCounts: String, alternate: String, alternateCounts: String, output: String
) throws {
  let a = try readRows(primary)
  let b = try readRows(alternate)
  func profile(_ rows: [TrainingRow], _ counts: String) throws -> AdaptiveArchive.Profile {
    let data = try Data(contentsOf: URL(fileURLWithPath: counts))
    let evidence = try JSONDecoder().decode([String: ThaiEvidence].self, from: data)
    return AdaptiveArchive.Profile(
      counts: evidence, weights: trainWeights(rows, buckets: AdaptiveArchive.boundarySize))
  }
  let archive = try AdaptiveArchive(
    selector: trainSelector(primary: a, alternate: b),
    primary: profile(a, primaryCounts), alternate: profile(b, alternateCounts))
  let encoder = PropertyListEncoder()
  encoder.outputFormat = .binary
  try encoder.encode(archive).write(to: URL(fileURLWithPath: output), options: .atomic)
}
