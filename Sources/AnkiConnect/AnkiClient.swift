import MinekiCore

/// Fully rendered fields including sound markers and image tags. No pending audio requests cross this boundary.
public struct AnkiNote: Equatable, Sendable {
  public let deck: String
  public let noteType: String
  public let fields: [String: String]
  public let tags: [String]
  public let files: [MediaFile]

  public init(
    deck: String, noteType: String, fields: [String: String], tags: [String], files: [MediaFile]
  ) {
    self.deck = deck
    self.noteType = noteType
    self.fields = fields
    self.tags = tags
    self.files = files
  }
}

public protocol AnkiClient: Sendable {
  func sync() async throws
  func findNotes(tag: String) async throws -> [Int64]
  /// The caller validates field names against the catalog. Return false only for duplicates.
  func canAdd(_ note: AnkiNote) async throws -> Bool
  func storeMediaFile(_ file: MediaFile) async throws
  func add(_ note: AnkiNote) async throws -> Int64
}

public protocol CatalogProvider: Sendable {
  func fetchCatalog() async throws -> AnkiCatalog
}
