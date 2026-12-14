/// A possible dictionary lookup. Language implementations define the tag vocabulary.
public struct Candidate: Hashable, Sendable {
  public let lemma: String
  /// Nil for the unchanged input, which can match any part of speech.
  public let partOfSpeech: String?

  public init(lemma: String, partOfSpeech: String?) {
    self.lemma = lemma
    self.partOfSpeech = partOfSpeech
  }
}

public protocol Deinflector: Sendable {
  /// Return distinct analyses of one span, with the unchanged input first.
  func candidates(for text: String) -> [Candidate]
}
