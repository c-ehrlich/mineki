# Mineki

Mineki is a personal iOS app for creating vocabulary notes in Anki.
Look up a word locally, choose definitions and audio, and save the note even
when both the phone and laptop are offline. Desktop Anki receives notes through
AnkiConnect over Tailscale and handles AnkiWeb sync. Review stays in Anki.

## iPhone app

Open [Mineki.xcodeproj](Apps/Mineki/Mineki.xcodeproj) in Xcode 16 or later
and run the **Mineki** scheme on iOS 17 or later. For a physical iPhone,
choose your signing team and a unique bundle identifier. The app references
the Swift package at the repository root.

**New Card** opens in Thai on first launch. Take a photo or choose one from
the system picker, record and replay a sentence, and type a word in any order.
Tap มะม่วง for an example. Thai, Japanese and English have small, built-in
sample dictionaries. You can also enter a meaning for any word.

- **Finish Later** saves a draft even if you only have a photo or recording.
  Open the tray, select a draft and tap **Resume Draft** to continue.
- **Add Card** requires a word. It saves locally and clears the form for the
  next word. Use the tray to review cards or swipe to delete.
- Use either save action before closing the app. The current form is in memory.
  Saved cards and media live in a local SwiftData library separate from the
  Anki outbox. This version does not sync them or fetch word pronunciations.

Run the app tests with Product → Test. Use a physical iPhone to check camera
capture and microphone quality. In Simulator, use Photo Library to try a photo.

## Swift package

Open [Package.swift](Package.swift) in Xcode or run `swift test` with Swift 6.
For a single module, use `swift build --target WordAudio` or
`swift test --filter DeliveryTests`. No credentials, dictionaries or live Anki
profile are needed for the tests. On macOS and Linux the HTTP tests start
isolated local servers using Python 3. Linux also needs SQLite development
headers (`libsqlite3-dev` on Debian).

The package implements note composition, SQLite storage, shared media,
AnkiConnect discovery and delivery. The share extension, dictionary engine,
pronunciation provider and app integration with delivery are still to come.

## Modules

Each row is a separate SwiftPM library target. Only the app wires up concrete
services. The share extension can enqueue notes without linking the delivery
worker or contacting the laptop.

| Module | Responsibility | Depends on |
| --- | --- | --- |
| [MinekiCore](Sources/MinekiCore) | Language profiles, words, editable drafts, captured notes and durable media references | Foundation |
| [Deinflection](Sources/Deinflection) | Generate Japanese dictionary candidates with grammatical tags and inflection steps | Foundation |
| [Dictionaries](Sources/Dictionaries) | Import Yomitan archives and look up inflected words locally | MinekiCore |
| [Composer](Sources/Composer) | Map definitions into editable Anki fields | MinekiCore, Dictionaries |
| [WordAudio](Sources/WordAudio) | List voices from a local index and resolve a choice from cache or S3 | MinekiCore |
| [Recording](Sources/Recording) | Record, finish or cancel a microphone clip | MinekiCore |
| [Outbox](Sources/Outbox) | Persist notes, media, delivery state, settings and cached metadata | MinekiCore, system SQLite |
| [AnkiConnect](Sources/AnkiConnect) | Talk to desktop Anki and upload completed notes and files | MinekiCore |
| [Delivery](Sources/Delivery) | Prepare notes and coordinate retries, duplicate checks and sync | MinekiCore, WordAudio, Outbox, AnkiConnect |

## Language profiles

English, Japanese and Thai are the initial study languages. Each
[profile](Sources/MinekiCore/LanguageProfile.swift) uses a language tag and
lists local dictionaries and pronunciation sources in priority order.
Lookup uses the selected profile's dictionaries and language-specific rules.
Readings and their destination fields are optional.

With no audio source configured, the composer skips automatic pronunciation.
You can still record your own clip. When automatic audio is requested, a
queued note keeps its original language and ordered source IDs even if you
switch profiles while offline.

### Japanese lookup

The independently MIT-licensed [MinekiDeinflection](Packages/Deinflection)
package has its own SwiftPM manifest. Run `swift test --package-path Packages/Deinflection`
to test it. Its ranked lookup API accepts a local spelling and part-of-speech
index and can scan prefixes. See the [comparison with Jiten and Yomitan](Benchmarks/Deinflection/Competition.md)
and the [coverage benchmark](Benchmarks/Deinflection).

The root package continues to expose the [Deinflection](Sources/Deinflection) target.
Create one `JapaneseDeinflector` and reuse it across lookups.

```swift
import Deinflection

let japanese = try JapaneseDeinflector()
let candidates = japanese.candidates(for: "読んじゃった")
// Includes 読む with the JMdict tag v5m.
```

The original input comes first. Filter candidates by dictionary spelling or reading
and part of speech before ranking them. Several tags can share one spelling.
The module handles one supplied span at a time. The dictionary engine will own
prefix scanning and ranking. See the [benchmark](docs/japanese-deinflection.md)
for coverage and limitations. Run `swift test --filter JapaneseDeinflectorTests`
to exercise the rules offline.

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
- Render sound markers only when preparing the Anki payload. Persisting those
  markers in the draft would append them again on retry.

## Setup and delivery

Open `SQLiteOutbox(directory:)` in the app and extension using the same App
Group directory. Each has its own connection. The store manages a versioned
database and a `Media` directory. Use a separate directory for mock data so
test notes cannot end up in a real collection.

1. Construct an `AnkiConnection` with the laptop endpoint and optional API key.
   Call `connection.client(media: store.media)`, then `checkConnection()` and
   `DeliveryWorker.refreshCatalog()`. Only complete catalogs replace the cache.
   On Apple platforms use `KeychainConnectionStore(profile: .laptop)` to save
   and load the connection. Use `.development` for the mock. Both use
   device-local Keychain items available when unlocked.
2. Save profiles and named mining presets with `saveSettings(_:)`. Compose
   offline using the cached catalog. Each draft keeps its own deck, note type
   and mapped fields. Save recordings with `store.media.save` before enqueueing.
3. Keep one `SyncCoordinator(worker:)` for the active connection. Call
   `startMonitoring()` for network changes on Apple platforms and `sync()` on
   foreground, enqueue or manual retry. Call `stop()` before switching connections.
   These hooks still need wiring into the iOS app. The coordinator checks for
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

Call `prune(orphanedBefore:)` to remove old managed audio files with no
remaining references. Files modified within the last day are protected.
Pass `confirmedBefore:` explicitly to expire history by confirmation time.
No history expires by default. Version 1 databases get a fresh retention
window for existing confirmations when migrated to version 2.

## Local development server

Run `python3 Tools/mock_anki.py` from the repository root. It listens only
on `http://127.0.0.1:18765/` and starts with English, Japanese and Thai decks.
Inspect `/state` for the catalog, action log, notes and SHA-256 media hashes.
Restart to clear all data. The [mock](Tools/mock_anki.py) implements the v6
actions Mineki uses. Sync is a no-op and duplicate detection compares trimmed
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

Run `swift test --filter interruptedDelivery` for the recovery scenarios.
Tests bind ephemeral ports and leave any manual development server alone.
Use a disposable desktop Anki profile for the first live compatibility check.
See [stack research](docs/stack-research.md) for longer-term sync plans.
