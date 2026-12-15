import SwiftUI

struct SettingsView: View {
  let mobile: MobileDelivery
  @Environment(\.dismiss) private var dismiss
  var sources = AudioSources()

  var body: some View {
    let count = mobile.options.routes.count
    NavigationStack {
      Form {
        Section {
          NavigationLink {
            MobileSettingsView(mobile: mobile)
          } label: {
            LabeledContent {
              Text(count == 0 ? "Set Up" : count == 1 ? "1 language" : "\(count) languages")
            } label: {
              Label("AnkiMobile", systemImage: "rectangle.stack")
            }
          }
        } header: {
          Text("Card delivery")
        } footer: {
          Text("Choose decks and fields for each language. Send queued cards from Library.")
        }
        Section {
          NavigationLink {
            WordAudioView()
          } label: {
            LabeledContent {
              Text(sources.cloud ? "Connected" : "Set Up")
            } label: {
              Label("Word Audio", systemImage: "speaker.wave.2")
            }
          }
        } header: {
          Text("Pronunciation")
        } footer: {
          Text("Connect Cloud Audio to download recordings when you choose a word.")
        }
      }
      .navigationTitle("Settings")
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
  }
}
