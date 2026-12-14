/// Produces dictionary lookup candidates for one word or phrase, without consulting a dictionary.
public protocol Deinflector: Sendable {
  func candidates(for text: String) -> [DeinflectionCandidate]
}

public struct DeinflectionCandidate: Hashable, Sendable {
  public let text: String
  /// Language-specific dictionary part of speech. The input itself has no restriction.
  public let tag: String?
  /// Suffixes removed, starting with the outermost inflection.
  public let steps: [String]

  public init(text: String, tag: String? = nil, steps: [String] = []) {
    self.text = text
    self.tag = tag
    self.steps = steps
  }
}
