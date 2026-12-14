# Stack research (2026-12-14)

## TL;DR

**Recommend: native Swift/SwiftUI**, with:

| Concern | Approach | Prior art |
|---|---|---|
| Anki collection, review, scheduling (FSRS), sync, media | Embed Anki's Rust core (`rslib`) as an xcframework behind a 4-function C bridge taking protobuf bytes, the same pattern as AnkiDroid's `Anki-Android-Backend` (`open` / `close` / `runMethodRaw`) | [antigluten/amgi](https://github.com/antigluten/amgi) (SwiftUI + rslib, AGPL, active) |
| Sync target | Self-hosted `anki --syncserver` (over Tailscale). **AnkiWeb only allows approved clients**: Anki, AnkiMobile, AnkiDroid and AnkiUniversal, all official or semi-official. No new client has been approved, so desktop and AnkiMobile need to point at the same self-hosted server | Amgi removed AnkiWeb sync 2026-12-13 after talking to the Anki team |
| Yomitan dictionaries (import, deinflection, lookup) | [hoshidicts](https://github.com/Manhhao/hoshidicts), a C++ library packaged with Swift Package Manager that imports Yomitan zips and does Yomitan-style deinflection. Alternative: run [yomitan-core](https://github.com/louismollick/yomitan-core) in JavaScriptCore | Hoshi Reader (App Store, GPL) |
| Glossary rendering (structured content) | WKWebView + Yomitan's `structured-content-generator.js`, ported to emit HTML strings (as Hoshi does) | Hoshi `Features/Popup/popup.js` |
| Audio sources | S3 bucket holds the raw files; the app ships or downloads `entries.db` (the local-audio-yomichan SQLite index) and builds signed URLs locally. Optionally add a tiny Worker/Lambda that speaks the Yomitan `audioSourceList` JSON so desktop Yomitan can share the bucket | [local-audio-yomichan](https://github.com/yomidevs/local-audio-yomichan) |
| Recording | AVAudioRecorder → AAC `.m4a` → `addMediaFile` via the backend | n/a |

Behavior reference: **AnkiDroid**. It is the authoritative example of a non-desktop client on rslib: which calls go through the backend (scheduler, rendering, sync, media) versus native UI (reviewer chrome, note editor), and how it reuses Anki's web pages (deck options, stats) in a WebView by forwarding `/_anki/*` POSTs to the backend.

## Why not Expo/TypeScript?

The hope was that TypeScript would let us reuse Yomitan code. It would, but:

- **The Yomitan side is solved in both stacks.** yomitan-core already packages Yomitan's modules for React Native/Hermes (op-sqlite storage). It has one maintainer, a 2.x rewrite in progress, and 1 star. For Swift, hoshidicts is in production in Hoshi Reader.
- **The Anki side only has prior art in Swift.** No RN/Expo project wraps rslib. We'd be first: a custom Expo module vendoring a prebuilt xcframework, protobuf-ts codegen, and a JS bridge hop per call. Doable, but it's new ground and an extra build layer to maintain.
- **Yomitan JS still runs in a Swift app.** Glossary rendering happens in a WKWebView anyway, so Yomitan's renderer and templates can run there verbatim. If hoshidicts falls short, yomitan-core's translator can run in `JSContext`.

Expo remains a credible plan B. It would use yomitan-core + op-sqlite for dictionaries, a local Expo module wrapping rslib, and `expo-audio` for recording. It needs a dev build (`npx expo run:ios`); current SDK is 58.

## Biggest decision: fork Amgi, or start fresh?

Amgi is already a SwiftUI Anki client on rslib with review, decks, sync, and widgets. Options:

1. **Fork Amgi** and add the mining features (dictionary lookup, recording, audio sources, note editor upgrades). This is the fastest route to a working client. We inherit its architecture and AGPL license, and it's moving fast (pushed today).
2. **Fresh app, borrowing Amgi's xcframework build and bridge.** More work up front, but the structure is ours.

## Licensing

Anki (rslib) is AGPL-3.0, while Yomitan, hoshidicts `main` and AnkiDroid are GPL-3.0. AnkiMobile can be on the App Store because Ankitects owns the copyright. They aren't bound by the AGPL they grant to others, and outside contributors license their code under BSD-3 (see `CONTRIBUTORS`) so it can be reused in AnkiMobile and AnkiWeb. The AGPL only restricts *us* as licensees. Personal use and sideloading carry no obligations. Sharing builds via TestFlight means publishing the source. The App Store is effectively off the table: GPL/AGPL conflicts with Apple's terms, and the Anki team objects.

## Fallback without the rslib engine

AnkiMobile's `anki://x-callback-url/addnote` can add notes, but it is add-only and media must be a downloadable URL. That doesn't fit recorded audio unless we upload to S3 first. Use it only if we drop the "Anki client" part.

## Data sizes

- JMdict (Yomitan zip): 15.7 MB zipped, 165 MB raw, ~530k term rows. Estimated 100–300 MB after import with indexes.
- Local audio collection: ~4.9 GiB as MP3, ~2.5 GiB as Opus. Use MP3, because AnkiMobile can't play Opus.

## Sources

- https://github.com/antigluten/amgi
- https://github.com/ankidroid/Anki-Android-Backend (docs/ARCHITECTURE.md)
- https://github.com/ankitects/anki (rslib/src/sync/version.rs)
- https://docs.ankiweb.net/sync-server.html
- https://ankiweb.net/account/terms
- https://docs.ankiweb.net/ankimobile/url-schemes
- https://github.com/yomidevs/yomitan
- https://github.com/louismollick/yomitan-core
- https://github.com/Manhhao/Hoshi-Reader
- https://github.com/Manhhao/hoshidicts
- https://github.com/yomidevs/local-audio-yomichan
- https://docs.expo.dev/versions/latest/sdk/audio/
