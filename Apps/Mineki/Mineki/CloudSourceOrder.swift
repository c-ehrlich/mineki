import SwiftUI

/// A disabled source stays in the list so refreshing the list won't enable it again.
struct CloudSourceOrder: RawRepresentable, Equatable {
  struct Row: Identifiable, Equatable {
    let id: String
    var enabled: Bool

    var name: String {
      switch id {
      case "paiboon": "Paiboon ThaiDict"
      case "nhk16": "NHK 2016"
      case "shinmeikai8": "Shinmeikai 8"
      case "jpod": "JapanesePod101"
      case "taas": "TAAS"
      case "forvo": "Forvo"
      case "forvo_ext": "Forvo Extra 1"
      case "forvo_ext2": "Forvo Extra 2"
      case "wcp-us": "Wikimedia Commons (US)"
      default: id
      }
    }
  }

  var rows: [Row]

  init(rawValue: String = "") {
    rows = rawValue.split(separator: ",").map {
      let enabled = !$0.hasPrefix("!")
      return Row(id: String(enabled ? $0 : $0.dropFirst()), enabled: enabled)
    }
  }

  var rawValue: String {
    rows.map { ($0.enabled ? "" : "!") + $0.id }.joined(separator: ",")
  }

  var enabledIDs: [String] {
    rows.filter(\.enabled).map { "cloud:" + $0.id }
  }

  func refreshed(with sources: [String]) -> Self {
    var result = self
    result.rows.removeAll { !sources.contains($0.id) }
    for id in sources where !result.rows.contains(where: { $0.id == id }) {
      result.rows.append(Row(id: id, enabled: true))
    }
    return result
  }
}

struct CloudSourceList: View {
  let language: String
  @Binding var order: CloudSourceOrder

  var body: some View {
    NavigationLink {
      List {
        Section {
          ForEach($order.rows) { $source in
            Toggle(source.name, isOn: $source.enabled)
          }
          .onMove { offsets, destination in
            order.rows.move(fromOffsets: offsets, toOffset: destination)
          }
          .moveDisabled(order.rows.count < 2)
        } header: {
          Text("Priority")
        } footer: {
          Text(
            "Mineki tries enabled sources from top to bottom and uses the first matching recording. Changes apply to new requests."
          )
          if order.rows.contains(where: { $0.id == "wcp-us" }) {
            Text("US English recordings by Dvortygirl, via Wikimedia Commons.")
          }
        }
      }
      .environment(\.editMode, .constant(.active))
      .navigationTitle(language + " Audio")
    } label: {
      let count = order.enabledIDs.count
      LabeledContent(
        language, value: count == 0 ? "Off" : count == 1 ? "1 source" : "\(count) sources")
    }
  }
}
