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

For full English lookup choose **English → English Lookup → Import Yomitan ZIP**
and select an English v3 dictionary from Files. The English-to-English
[WTY download](https://yomidevs.github.io/wiktionary-to-yomitan/download/) supports
inflected forms. Reimporting the same title replaces its local entries.
Paste a sentence, choose **Look Up**, then tap a word or select a phrase.
The headword picker offers alternatives. Choose a meaning to set the card
word and definition. The sentence is temporary lookup context.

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
and zlib headers (`libsqlite3-dev` and `zlib1g-dev` on Debian).

The package implements note composition, SQLite storage, shared media,
AnkiConnect discovery and delivery. The share extension,
pronunciation provider and app integration with delivery are still to come.

## Modules

Each row is a separate SwiftPM library target. Only the app wires up concrete
services. The share extension can enqueue notes without linking the delivery
worker or contacting the laptop.

| Module | Responsibility | Depends on |
| --- | --- | --- |
| [MinekiCore](Sources/MinekiCore) | Language profiles, words, editable drafts, captured notes and durable media references | Foundation |
| [Deinflection](Sources/Deinflection) | Generate Japanese dictionary candidates with grammatical tags and inflection steps | Foundation |
| [Dictionaries](Sources/Dictionaries) | Index Yomitan v3 terms and rank English words and expressions locally | MinekiCore, SQLite, ZIPFoundation, optional NaturalLanguage |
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

### English lookup

`LocalDictionary` implements `DictionaryImporter`, `DictionaryLookup` and
`TextLookup`. Supply original UTF-16 offsets. Results include the dictionary
entry, the matched ranges in the source string and any transformation steps.

```swift
let local = try LocalDictionary(url: databaseURL)
let id = try await local.importYomitanArchive(at: zipURL, language: .english)
let profile = LanguageProfile(language: .english, dictionaryIDs: [id])
let matches = try await local.lookup("She handed it over.", target: .tap(15), in: profile)
```

Import once and reuse the returned ID. Lookup consults enabled dictionaries,
uses available system language assets and works offline. The importer keeps
text senses and structured form links, omitting images, CSS and media.
See the [English benchmark](Benchmarks/English) for coverage and limits.

### Japanese lookup

The independently MIT-licensed [MinekiDeinflection](Packages/Deinflection)
package has its own SwiftPM manifest. Run `swift test --package-path Packages/Deinflection`
to test it. See the [reproducible benchmark](Benchmarks/Deinflection) for the
comparison with Jiten and the held-out results.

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

1. Configure `HTTPAnkiClient` with the laptop endpoint, optional API key and
   `store.media`. Call `checkConnection()` and `DeliveryWorker.refreshCatalog()`.
   The latter replaces the cached decks, note types and ordered fields only
   after all requests succeed.
2. Save profiles and named mining presets with `saveSettings(_:)`. Compose
   offline using the cached catalog. Each draft keeps its own deck, note type
   and mapped fields. Save recordings with `store.media.save` before enqueueing.
3. The app owns a single `DeliveryWorker`. Call `flush()` to sync the laptop,
   refresh metadata, check duplicates, upload files and add notes in capture
   order. A final successful sync response marks sent notes confirmed.
   This records the AnkiConnect response, not independent verification on AnkiWeb.
4. Retry a network failure by calling `flush()` again. The worker checks the
   delivery tag of an interrupted add before resending. Missing audio,
   renamed fields and duplicates stay visible in `outstanding()` for review.
   Use `requeue(id:replacingDraft:)` to repair failed notes or omit missing audio.
   Automatic retry scheduling and the review UI remain future work.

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
