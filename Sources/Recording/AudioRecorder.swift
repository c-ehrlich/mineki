import MinekiCore

public protocol AudioRecorder: Sendable {
  func start() async throws
  /// Commit the recording to the shared media directory before returning.
  func finish() async throws -> AudioFile
  func cancel() async
}
