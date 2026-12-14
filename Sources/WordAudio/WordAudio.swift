import MinekiCore

public struct Pronunciation: Equatable, Sendable {
  public let label: String
  public let source: String
  public let key: String

  public init(label: String, source: String, key: String) {
    self.label = label
    self.source = source
    self.key = key
  }

  public var request: WordAudioRequest { .selected(source: source, key: key) }
}

public protocol PronunciationIndex: Sendable {
  /// Uses the local index. No audio download is needed to pick a voice.
  func candidates(for query: PronunciationQuery) async throws -> [Pronunciation]
}

public protocol WordAudioResolver: Sendable {
  /// Return a durable local file, using the cache before the remote source.
  /// Nil means no match. Throw for network or storage failures.
  func resolve(_ request: WordAudioRequest) async throws -> AudioFile?
}
