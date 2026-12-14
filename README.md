# Mineki

Mineki is a personal iOS app for creating vocabulary notes in Anki.
Look up a word locally, choose definitions and audio, and save the note even
when both the phone and laptop are offline. Desktop Anki receives notes through
AnkiConnect over Tailscale and handles AnkiWeb sync. Review stays in Anki.

## Build

Open [Package.swift](Package.swift) in Xcode or run `swift test` with Swift 6.
For a single module, use `swift build --target WordAudio` or
`swift test --filter DeliveryTests`. No credentials, dictionaries or live Anki
profile are needed for the tests.

The package contains the interfaces, note composer and pre-delivery audio
preparation. The iOS app, share extension, storage and service implementations
are still to come.

## Modules

Each row is a separate SwiftPM library target. Only the app wires up concrete
services. The share extension can enqueue notes without linking the delivery
worker or contacting the laptop.

| Module | Responsibility | Depends on |
| --- | --- | --- |
| [MinekiCore](Sources/MinekiCore) | Language profiles, words, editable drafts, captured notes and durable media references | Foundation |
| [Dictionaries](Sources/Dictionaries) | Import Yomitan archives and look up inflected words locally | MinekiCore |
| [Composer](Sources/Composer) | Map definitions into editable Anki fields | MinekiCore, Dictionaries |
| [WordAudio](Sources/WordAudio) | List voices from a local index and resolve a choice from cache or S3 | MinekiCore |
| [Recording](Sources/Recording) | Record, finish or cancel a microphone clip | MinekiCore |
| [Outbox](Sources/Outbox) | Queue captured notes, track delivery state and save resolved audio | MinekiCore |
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

Next, implement the SQLite outbox and shared media directory, then exercise
delivery against a fake Anki client before trying a disposable desktop profile.
See [stack research](docs/stack-research.md) for the proposed sync sequence.
