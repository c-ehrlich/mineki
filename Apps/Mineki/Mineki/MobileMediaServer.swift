import Foundation
import Network
import UIKit

struct MobileMediaFile {
  enum Kind: String {
    case mp3, m4a, jpg
    var mime: String {
      switch self {
      case .mp3: "audio/mpeg"
      case .m4a: "audio/mp4"
      case .jpg: "image/jpeg"
      }
    }
  }

  let kind: Kind
  let data: Data
  private let id = UUID()
  var name: String { id.uuidString + "." + kind.rawValue }
}

/// AnkiMobile downloads a field containing a single file URL. Serve only the
/// current handoff's bytes, only on this phone, until callback or expiration.
@MainActor
final class MobileMediaServer {
  private let listener: NWListener
  private let files: [String: MobileMediaFile]
  private var served = Set<String>()
  private var connections = [NWConnection]()
  private var startup: CheckedContinuation<URL, Error>?
  private var background = UIBackgroundTaskIdentifier.invalid
  private var timeout: Task<Void, Never>?
  var complete: Bool { served.count == files.count }

  init(_ files: [MobileMediaFile]) throws {
    self.files = Dictionary(uniqueKeysWithValues: files.map { ("/" + $0.name, $0) })
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
    parameters.requiredInterfaceType = .loopback
    listener = try NWListener(using: parameters)
  }

  func start() async throws -> URL {
    background = UIApplication.shared.beginBackgroundTask(withName: "Transfer media to AnkiMobile")
    {
      [weak self] in self?.stop()
    }
    timeout = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(30)) } catch { return }
      self?.stop()
    }
    return try await withCheckedThrowingContinuation { continuation in
      startup = continuation
      listener.stateUpdateHandler = { [weak self] state in
        MainActor.assumeIsolated {
          guard let self else { return }
          switch state {
          case .ready:
            guard let port = self.listener.port else {
              self.stop()
              return
            }
            self.startup?.resume(returning: URL(string: "http://127.0.0.1:\(port.rawValue)")!)
            self.startup = nil
          case .failed, .cancelled: self.stop()
          default: break
          }
        }
      }
      listener.newConnectionHandler = { [weak self] connection in
        MainActor.assumeIsolated {
          guard let self, self.connections.count < 32, self.timeout != nil else {
            connection.cancel()
            return
          }
          self.connections.append(connection)
          connection.start(queue: .main)
          self.read(connection, Data())
        }
      }
      listener.start(queue: .main)
    }
  }

  func stop() {
    timeout?.cancel()
    timeout = nil
    listener.cancel()
    startup?.resume(throwing: URLError(.cannotConnectToHost))
    startup = nil
    for connection in connections { connection.cancel() }
    connections.removeAll()
    if background != .invalid {
      UIApplication.shared.endBackgroundTask(background)
      background = .invalid
    }
  }

  private func close(_ connection: NWConnection) {
    connections.removeAll { $0 === connection }
    connection.cancel()
  }

  private func read(_ connection: NWConnection, _ partial: Data) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) {
      [weak self] bytes, _, done, error in
      MainActor.assumeIsolated {
        guard let self else {
          connection.cancel()
          return
        }
        guard let bytes, error == nil else {
          self.close(connection)
          return
        }
        let request = partial + bytes
        guard request.count <= 16384 else {
          self.close(connection)
          return
        }
        guard request.range(of: Data("\r\n\r\n".utf8)) != nil else {
          if done { self.close(connection) } else { self.read(connection, request) }
          return
        }
        let parts = String(decoding: request, as: UTF8.self).prefix(while: { !$0.isNewline }).split(
          separator: " ")
        let path = parts.count == 3 ? String(parts[1]) : ""
        let get = parts.first == "GET"
        let file = get || parts.first == "HEAD" ? self.files[path] : nil
        let status = file == nil ? "404 Not Found" : "200 OK"
        let mime = file?.kind.mime ?? "text/plain"
        var response = Data(
          "HTTP/1.1 \(status)\r\nContent-Type: \(mime)\r\nContent-Length: \(file?.data.count ?? 0)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
            .utf8)
        if get, let file { response.append(file.data) }
        connection.send(
          content: response,
          completion: .contentProcessed { [weak self] error in
            MainActor.assumeIsolated {
              if error == nil, get, file != nil { self?.served.insert(path) }
              self?.close(connection)
            }
          })
      }
    }
  }
}
