import SwiftData
import SwiftUI

struct AnkiSetupView: View {
  let session: AnkiSession
  @Environment(\.modelContext) private var context
  @State private var address = ""
  @State private var customHost: String?
  @State private var port = ""
  @State private var keyEndpoint: URL?
  @State private var key = ""
  @State private var error: String?
  @FocusState private var editing: Bool

  var body: some View {
    Section {
      TextField("Computer name or HTTPS URL", text: $address)
        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
        .focused($editing)
        .onChange(of: address) {
          customHost = nil
          port = ""
          resetKey()
        }
      if customHost != nil {
        LabeledContent("HTTPS port") {
          TextField("Automatic", text: $port)
            .multilineTextAlignment(.trailing).keyboardType(.numberPad)
            .accessibilityLabel("HTTPS port")
            .focused($editing)
            .onChange(of: port) { resetKey() }
        }
      }
      if let keyEndpoint {
        if keyEndpoint.absoluteString != address.trimmingCharacters(in: .whitespacesAndNewlines) {
          Text(keyEndpoint.absoluteString).font(.footnote).foregroundStyle(.secondary)
        }
        SecureField("AnkiConnect API key", text: $key)
          .textInputAutocapitalization(.never).autocorrectionDisabled()
          .focused($editing)
      }
      Button("Connect to Anki", action: connect)
        .disabled(
          address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || (keyEndpoint != nil && key.isEmpty))
    } header: {
      Text("AnkiConnect")
    } footer: {
      if let error {
        Label(error, systemImage: "exclamationmark.triangle")
      } else if keyEndpoint != nil {
        Text("Enter the API key from AnkiConnect on your computer.")
      } else {
        Text(
          "Open Anki on your computer. Enter its name from Tailscale, such as my-mac, or paste the private HTTPS URL from Tailscale Serve."
        )
      }
    }
    .disabled(session.connecting)
    #if targetEnvironment(simulator)
      Section {
        Button("Use Local Mock Server") { address = "http://127.0.0.1:18765/" }
          .disabled(session.connecting)
      } footer: {
        Text("Use the development server running on this Mac.")
      }
    #endif
  }

  private func resetKey() {
    keyEndpoint = nil
    key = ""
    error = nil
  }

  private func connect() {
    editing = false
    error = nil
    let target: String
    if let keyEndpoint {
      target = keyEndpoint.absoluteString
    } else if let customHost, !port.isEmpty {
      guard let number = UInt16(port), number > 0 else {
        error = "Enter a port between 1 and 65535."
        return
      }
      target = "https://\(customHost):\(number)"
    } else {
      target = address
    }
    let credential = key
    Task {
      do {
        try await session.connect(address: target, key: credential)
        // The form can retain this section when the user disconnects in the same sheet.
        address = ""
        customHost = nil
        port = ""
        resetKey()
        session.requestSync(in: context)
      } catch AnkiDiscovery.Failure.keyRequired(let endpoint) {
        keyEndpoint = endpoint
      } catch AnkiDiscovery.Failure.notFound(let host) {
        customHost = host
        error = AnkiDiscovery.Failure.notFound(host).localizedDescription
      } catch {
        self.error = AnkiSession.message(error)
      }
    }
  }
}
