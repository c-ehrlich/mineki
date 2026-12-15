# Standalone desktop package

These SwiftPM targets and their mock server support standalone clients and
integration tests. The iPhone app uses [AnkiMobile](../README.md#ankimobile-delivery)
and has no dependency on these targets. Run `swift test --filter DeliveryTests`
from the repository root to exercise the desktop client.

## Offline behavior

- Capture saves the chosen definition HTML and the local calendar day. A later
  dictionary update or time zone change cannot alter a queued note.
- A recording or downloaded clip has a durable file ID. A requested clip that
  has not downloaded yet retains either the word and reading or an exact
  source and key. A note without an audio request needs no download.
- During delivery, save each resolved file reference before continuing. Network
  failures leave outstanding requests retryable. A definite missing match
  should let the user choose another clip or send without it. Other notes can
  proceed.
- Render sound markers and image tags only when preparing the Anki payload
  so retries never append them twice.

## Setup and delivery

Open `SQLiteOutbox(directory:)` in a directory owned by the standalone client.
The store manages a versioned database and a `Media` directory.

1. Construct an `AnkiConnection` with the laptop endpoint and optional API key.
   Call `connection.client(media: store.media)`, then `checkConnection()` and
   `DeliveryWorker.refreshCatalog()`. Only complete catalogs replace the cache.
   On Apple platforms use `KeychainConnectionStore(profile: .laptop)` to save
   and load the connection. Simulator builds use `.development`. Both use
   device-local Keychain items available when unlocked.
2. Save profiles and named mining presets with `saveSettings(_:)`. Compose
   offline using the cached catalog. Each draft keeps its own deck, note type
   and mapped fields. Before enqueueing, save recordings with `store.media.save`
   and context photos with `store.media.saveJPEG`.
3. Keep one `SyncCoordinator(worker:)` for the active connection. Call
   `startMonitoring()` for network changes on Apple platforms and `sync()` on
   foreground, enqueue or manual retry. Call `stop()` before switching connections.
   The coordinator checks for
   work before contacting Anki. Use `refreshCatalog()` for setup and manual refresh.
4. A delivery pass syncs the laptop, refreshes metadata, checks duplicates,
   uploads files and adds notes in capture order. A successful final sync
   response marks sent notes confirmed. This records AnkiConnect's response
   without independently checking AnkiWeb.
5. Transient connection errors, HTTP 408, 429 and 5xx trigger retries after
   2, 4, 8, 16 and 32 seconds. New sync requests interrupt a pending delay.
   A permanent error or exhausted retries stop that pass. The next trigger
   starts fresh. Retry timers live in memory and the queue survives restarts.

### Queue management

Use `outstanding()` for pending and blocked items and `history(limit:)` for
recent confirmations. Use `requeue(id:replacingDraft:)` to edit pending notes,
repair mappings, change duplicate fields or omit missing audio. Omit the draft
to retry unchanged. Use `discard(id:)` to remove an unsent note.

Delivery reserves the snapshot before preparing audio. An edit or discard
before reservation makes the worker skip the stale snapshot. In-flight, sent,
unverified and confirmed notes are locked against edits and discards.
Interrupted adds are checked by delivery tag. If the tag is ambiguous or a
known desktop ID disappears, fix it in Anki and sync again. Mineki only
rechecks the tag for those notes.

Call `prune(orphanedBefore:)` to remove old managed audio files and JPEGs with no
remaining references. Files modified within the last day are protected.
Pass `confirmedBefore:` explicitly to expire history by confirmation time.
No history expires by default. Version 1 databases get a fresh retention
window for existing confirmations when migrated to version 2.

For local audio, import `Delivery` and pass
`LocalAudioResolver(server: try LocalAudioServer(endpoint: audioURL), media: store.media)`
to the worker. The composer queues the profile’s source IDs, word and optional
reading when the preset maps a pronunciation field. The resolver also accepts
a specific source ID and a file key relative to that source. The worker
checkpoints the file before upload, so an interrupted upload can resume
without another lookup.

## Local development server

Run `python3 Tools/mock_anki.py` from the repository root. It listens only
on `http://127.0.0.1:18765/` and starts with English, Japanese and Thai decks.
Inspect `/state` for the catalog, action log, notes and SHA-256 media hashes.
Restart to clear all data. The [mock](../Tools/mock_anki.py) implements the v6
actions used by the package. Sync is a no-op and duplicate detection compares trimmed
first fields within a note type. It never connects to desktop Anki or AnkiWeb.

```sh
curl -sS http://127.0.0.1:18765/ -H 'Content-Type: application/json' \
  -d '{"action":"modelNamesAndIds","version":6}'
curl -sS http://127.0.0.1:18765/state
# Save the next note but return HTTP 503 instead of its ID.
curl -sS http://127.0.0.1:18765/mock -d '{"fault":"afterAdd"}'
```

Use `{"fault":"push"}` to fail the first sync after an add, or an action name
such as `{"fault":"storeMediaFile"}` to fail the next matching invocation.
Pass `--key test-only` to exercise authentication with a dummy key.
Use `--catalog path/to/catalog.json` to load a custom catalog, or POST
`{"catalog": ...}` to `/mock` to replace it while the server is running.
A catalog file has this shape.

```json
{
  "decks": {"Japanese": 102},
  "noteTypes": {
    "JP Mining": {"id": 202, "fields": ["Expression", "Reading", "Meaning", "Voice"]}
  }
}
```
