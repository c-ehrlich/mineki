import Foundation

/// Per-engine FIFO, shared by copies of the engine. All access to mutable
/// state is under lock. Misses compute outside the lock, so two callers
/// may independently generate the same deterministic result.
final class CandidateCache: @unchecked Sendable {
  private let lock = NSLock()
  private let capacity: Int
  private var results: [Key: [Candidate]] = [:]
  private var order: [Key] = []
  private var oldest = 0

  // The identity must preserve the caller's exact encoding, even when
  // Swift String considers two canonically equivalent spellings equal.
  private struct Key: Hashable {
    let text: String

    static func == (lhs: Self, rhs: Self) -> Bool {
      lhs.text.utf8.elementsEqual(rhs.text.utf8)
    }

    func hash(into hasher: inout Hasher) {
      var copy = text
      copy.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
    }
  }

  init(capacity: Int) {
    self.capacity = capacity
  }

  func candidates(for text: String, generate: () -> [Candidate]) -> [Candidate] {
    // Avoid retaining large windows in the cache.
    guard text.utf8.count <= 128 else { return generate() }
    let key = Key(text: text)
    if let hit = lock.withLock({ results[key] }) { return hit }
    let forms = generate()
    lock.withLock {
      guard results[key] == nil else { return }
      if order.count < capacity {
        order.append(key)
      } else {
        results.removeValue(forKey: order[oldest])
        order[oldest] = key
        oldest = (oldest + 1) % capacity
      }
      results[key] = forms
    }
    return forms
  }
}
