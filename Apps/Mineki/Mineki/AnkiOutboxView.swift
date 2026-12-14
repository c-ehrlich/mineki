import MinekiCore
import Outbox
import SwiftData
import SwiftUI

struct AnkiOutboxView: View {
  let session: AnkiSession
  @Environment(\.modelContext) private var context
  @State private var removing: OutboxItem?
  @State private var error: String?

  var body: some View {
    List {
      if let issue = session.issue { Text(issue).foregroundStyle(.orange) }
      if !session.queue.isEmpty {
        Section("Waiting for delivery") {
          ForEach(session.queue, id: \.note.id) { item in
            row(item)
              .swipeActions(allowsFullSwipe: false) {
                if item.editable {
                  Button("Remove", role: .destructive) { removing = item }
                }
              }
          }
        }
      }
      if !session.history.isEmpty {
        Section("Recently sent") {
          ForEach(session.history, id: \.note.id) { row($0) }
        }
      }
    }
    .overlay {
      if session.queue.isEmpty && session.history.isEmpty && session.issue == nil {
        ContentUnavailableView(
          "No Anki Notes", systemImage: "tray",
          description: Text("Cards added with a mining preset will appear here."))
      }
    }
    .navigationTitle("Outbox")
    .toolbar {
      Button("Sync", systemImage: "arrow.triangle.2.circlepath") {
        session.requestSync(in: context)
      }
    }
    .refreshable { await session.sync(in: context) }
    .task { await session.reload() }
    .alert(
      "Remove from outbox?",
      isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
      presenting: removing
    ) { item in
      Button("Remove", role: .destructive) {
        Task {
          do {
            try await session.store?.discard(id: item.note.id)
            await session.reload()
          } catch { self.error = AnkiSession.message(error) }
        }
      }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("The saved card stays in your library.")
    }
    .alert("Outbox", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
      Button("OK") { error = nil }
    } message: {
      Text(error ?? "")
    }
  }

  private func row(_ item: OutboxItem) -> some View {
    let draft = item.note.draft
    let fields = session.catalog?.noteTypes[draft.noteType]?.fields ?? []
    let text = draft.renderedFields()
    let first =
      fields.compactMap { text[$0] }.first { !$0.isEmpty } ?? text.values.sorted().first {
        !$0.isEmpty
      } ?? "Media note"

    return VStack(alignment: .leading, spacing: 4) {
      Text(first.replacingOccurrences(of: "<br>", with: " ")).font(.headline).lineLimit(2)
      Text("\(draft.deck) · \(draft.noteType)").foregroundStyle(.secondary)
      if let photo = draft.photo {
        let destinations = draft.mediaFields?.filter { $0.value.contains(.photo) }.keys.sorted()
        Label(
          "Image in \(destinations?.joined(separator: ", ") ?? photo.field)", systemImage: "photo"
        )
        .font(.caption).foregroundStyle(.secondary)
      }
      Text(item.status).font(.subheadline).foregroundStyle(.secondary)
      if case .missingAudio = item.state {
        Button("Send Without Word Audio") {
          Task {
            do {
              var repaired = item.note.draft
              repaired.attachments.removeAll { if case .pending = $0.audio { true } else { false } }
              try await session.store?.requeue(id: item.note.id, replacingDraft: repaired)
              session.requestSync(in: context)
            } catch { self.error = AnkiSession.message(error) }
          }
        }.buttonStyle(.borderless)
      }
      if item.retryable {
        Button("Retry") {
          Task {
            do {
              try await session.store?.requeue(id: item.note.id)
              session.requestSync(in: context)
            } catch { self.error = AnkiSession.message(error) }
          }
        }.buttonStyle(.borderless)
      }
    }
  }
}

extension OutboxItem {
  fileprivate var status: String {
    switch state {
    case .pending: "Queued"
    case .inFlight: "Checking delivery"
    case .sent: "Waiting for Anki sync"
    case .confirmed: "Sent to Anki"
    case .missingAudio: "Check the word audio server and sources, or send without pronunciation."
    case .conflict(let reason), .failed(let reason): reason
    case .needsVerification: "Check the delivery tag in Anki before syncing again."
    }
  }
  fileprivate var retryable: Bool {
    switch state {
    case .failed, .missingAudio, .conflict: true
    default: false
    }
  }
  fileprivate var editable: Bool { retryable || state == .pending }
}
