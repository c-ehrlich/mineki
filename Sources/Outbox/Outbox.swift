import Foundation
import MinekiCore

/// The app and share extension need only this operation to save a note offline.
public protocol NoteBuffer: Sendable {
  /// Return only after the note and its local media references are durable.
  func enqueue(_ note: CapturedNote) async throws
}

public enum DeliveryState: Codable, Equatable, Sendable {
  case pending
  case inFlight
  case sent(ankiNoteID: Int64)
  case confirmed(ankiNoteID: Int64)
  case missingAudio(WordAudioRequest)
  case conflict(String)
  /// A previous send cannot be verified. Only reconcile by tag, never re-add it.
  case needsVerification(expectedID: Int64?)
  case failed(String)
}

public struct OutboxItem: Equatable, Sendable {
  public let note: CapturedNote
  public let state: DeliveryState

  public init(note: CapturedNote, state: DeliveryState) {
    self.note = note
    self.state = state
  }
}

public protocol AudioCheckpoint: Sendable {
  /// Replace only the resolved note payload, keeping its identity and delivery state.
  func saveResolvedAudio(_ note: CapturedNote) async throws
}

public protocol OutboxStore: NoteBuffer, AudioCheckpoint {
  /// Oldest first, including incomplete sends that need reconciliation.
  func outstanding() async throws -> [OutboxItem]
  /// Atomically reserve the pending snapshot. A changed or discarded note must be skipped.
  func claim(_ note: CapturedNote) async throws -> Bool
  func setState(_ state: DeliveryState, for id: UUID) async throws
}

public protocol CatalogCache: Sendable {
  func saveCatalog(_ catalog: AnkiCatalog) async throws
  func cachedCatalog() async throws -> AnkiCatalog?
}
