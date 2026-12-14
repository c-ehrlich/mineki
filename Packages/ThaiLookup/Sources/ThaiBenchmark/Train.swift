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

/// Logistic regression with per-feature AdaGrad steps. Keep training out of the iOS library.
func train(input: String, output: String) throws {
  let decoder = JSONDecoder()
  let rows = try String(contentsOfFile: input, encoding: .utf8)
    .split(separator: "\n").map { line in
      TrainingRow(try decoder.decode([String].self, from: Data(line.utf8)))
    }
  guard rows.contains(where: { !$0.cuts.isEmpty }) else { throw CocoaError(.fileReadCorruptFile) }
  var weights = [Float](repeating: 0, count: ThaiBoundaryModel.size)
  var sums = [Float](repeating: 1, count: ThaiBoundaryModel.size)
  var keys = [Int]()
  for _ in 0..<3 {
    for row in rows {
      for i in row.cuts {
        ThaiBoundaryModel.features(row.scalars, at: i, into: &keys)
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
  var data = ThaiBoundaryModel.header
  data.append(
    contentsOf: weights.map { UInt8(bitPattern: Int8(clamping: Int(($0 * 32).rounded()))) })
  try data.write(to: URL(fileURLWithPath: output), options: .atomic)
}
