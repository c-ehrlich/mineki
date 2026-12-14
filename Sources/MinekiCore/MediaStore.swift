import Foundation

/// The app and share extension resolve the same file IDs inside their App Group.
public protocol MediaStore: Sendable {
  /// Copy a completed download or recording into durable storage.
  func save(from temporaryURL: URL, format: AudioFile.Format) async throws -> AudioFile
  /// Resolve at the point of playback or upload. Throw if the file is missing.
  func url(for file: AudioFile) async throws -> URL
}
