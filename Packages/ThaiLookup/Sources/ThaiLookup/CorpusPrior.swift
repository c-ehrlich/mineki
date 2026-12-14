import Foundation

/// Disjoint observations of an indexed spelling in externally segmented text.
/// Each occurrence is a whole token, several adjacent tokens, or a fragment
/// that starts or ends inside another token.
public struct ThaiEvidence: Codable, Sendable {
  public let whole: UInt
  public let split: UInt
  public let fragment: UInt
  /// Optional signed context weights in tenths of a log odds unit. Keys use
  /// "<" before the preceding scalar or ">" before the following scalar.
  public let contexts: [String: Int8]?

  public init(whole: UInt, split: UInt, fragment: UInt, contexts: [String: Int8]? = nil) {
    self.whole = whole
    self.split = split
    self.fragment = fragment
    self.contexts = contexts
  }
}

/// Calibrate once at index construction. No corpus text is retained.
struct CorpusPrior {
  let strength: Double
  let offset: Double
  var hintBonus: Int { 10 - Int((2 * strength).rounded()) }

  init(total: Double) {
    // Fade in over a small corpus. A larger corpus inflates all counts, so
    // increase the per-token cost to avoid rewarding excessive segmentation.
    strength = min(1, total / 50_000)
    offset = max(-20, 14 - 9 * log(max(1, total / 60_000)))
  }

  func adjust(_ prior: Int, with counts: ThaiEvidence?) -> Int {
    guard strength > 0 else { return prior }
    let whole = Double(counts?.whole ?? 0)
    let split = Double(counts?.split ?? 0)
    let fragment = Double(counts?.fragment ?? 0)
    let aligned = whole + split
    let observed = aligned + fragment
    // Prefer observed standalone words. A repeated split into complete words
    // is stronger evidence against a compound than an incidental substring.
    let frequency = 3 * log1p(whole)
    let boundary = 10 * log((whole + 1) / (observed + 1))
    let compound = 45 * log((whole + 1) / (aligned + 1))
    let unseen = whole == 0 && observed > 0 ? -15.0 : 0
    let learned = offset + frequency + max(-60, boundary + compound + unseen)
    // Retain a lexical prior for infrequently observed forms.
    let discount = 0.9 * aligned / (aligned + 1)
    return prior + Int((strength * (learned - discount * Double(prior + 25))).rounded())
  }
}
