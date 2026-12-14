import Foundation

/// The app and share extension resolve the same file IDs inside their App Group.
public protocol MediaStore: Sendable {
  /// Copy a completed download or recording into durable storage.
  func save(from temporaryURL: URL, format: AudioFile.Format) async throws -> AudioFile
  /// Resolve at the point of playback or upload. Throw if the file is missing.
  func url(for file: MediaFile) async throws -> URL
}

/// Only generated filenames cross the storage and AnkiConnect boundaries.
public enum MediaFile: Hashable, Sendable {
  case audio(AudioFile)
  case photo(UUID)

  public var filename: String {
    switch self {
    case .audio(let file): file.filename
    case .photo(let id): "mineki_\(id.uuidString.lowercased()).jpg"
    }
  }

  public static func isManaged(_ url: URL) -> Bool {
    let stem = url.deletingPathExtension().lastPathComponent
    guard let id = UUID(uuidString: String(stem.dropFirst("mineki_".count))) else { return false }
    if url.pathExtension == "jpg" { return photo(id).filename == url.lastPathComponent }
    guard let format = AudioFile.Format(rawValue: url.pathExtension) else { return false }
    return AudioFile(id: id, format: format).filename == url.lastPathComponent
  }
}
