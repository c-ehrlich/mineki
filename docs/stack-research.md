# Stack research (2026-12-14, revised)

## TL;DR

Mineki is an **add-only mining client** for iOS: look up a word, pick a definition and audio, optionally record yourself, and hand the finished note to Anki. It never speaks the Anki sync protocol and never touches AnkiWeb.

**Recommend: native Swift/SwiftUI**, with:

| Concern | Approach | Prior art |
|---|---|---|
| Sync | **AnkiConnect** over Tailscale + a local SQLite outbox that flushes when the desktop is reachable | desktop Yomitan already uses the same API |
| Anki collection, review, scheduling, sync | **None.** Desktop Anki owns that | — |
| Yomitan dictionary import, deinflection, lookup | `hoshidicts` (SPM, C++), or an own importer — the format is just JSON | Hoshi Reader |
| Glossary rendering (structured content) | WKWebView + Yomitan's `structured-content-generator.js`, ported to emit HTML | Hoshi `Features/Popup/popup.js` |
| Audio sources | Look up and fetch word clips from desktop Anki at sync over a private connection | [Local Audio Server](https://ankiweb.net/shared/info/1045800357) |
| Recording | AVAudioRecorder → AAC `.m4a` → `storeMediaFile` on flush | — |
| Capture entry point | Share extension (text from Safari/readers) + in-app lookup | — |

## Why add-only, and what it removes

Dropping the "Anki client" half removes the three expensive parts of the original plan:

- **No `rslib`** → no xcframework, no protobuf bridge, no AGPL engine in the app.
- **No sync server** → desktop Anki and AnkiMobile keep syncing through AnkiWeb exactly as today, legitimately, because Mineki isn't a client.
- **No AnkiWeb approval question** → the approved-client list stops being a blocker for Mineki. (It also means no impersonating AnkiDroid: the sync header's `client_ver` is a self-declared string with no attestation, so it would work until someone looked, but it's the exact thing the terms forbid and the account at risk is the real collection's.)

AnkiConnect is called as plain JSON over HTTP. That creates no licence obligation on Mineki — nothing is linked or vendored.

## Sync design: the outbox

One SQLite table, one row per captured card, media as files in the app container.

`pending → inflight → sent → confirmed`, plus `conflict` and `failed`.

Rules that matter:

1. **Idempotency by tag.** AnkiConnect's `addNote` takes no client-supplied id, so a timeout after a successful add would duplicate on retry. Every queued card gets a unique tag, `mineki_<uuid>`. Before retrying, `findNotes("tag:mineki_<uuid>")`; one hit means it landed. This is the rule that makes retries safe.
2. **Pull before dedupe.** Flush sequence is `sync` (pull AnkiWeb into the desktop collection) → `canAddNotes` → `addNotes` → `sync` (push). Pulling first means cards mined on AnkiMobile since the desktop last synced are visible to the duplicate check.
3. **Dedupe at flush.** `canAddNotes` with `duplicateScope: "collection"`; a false becomes `conflict` and is surfaced for review, never silently skipped or duplicated.
4. **Capture works offline.** Dictionaries live on the phone. Desktop Anki keeps the pronunciation index and source files. Keep recordings and downloaded clips in shared storage. For missing word audio, queue the word and reading or a specific source and key. At flush, fetch missing clips, persist each file reference, then upload with `storeMediaFile`. Retry temporary failures and surface missing matches for a decision.
5. **Validate against the live note type at flush.** Field names are resolved then, not at capture; a renamed field is a `failed` row with a readable error, not a silent drop.
6. **Triggers:** app foreground, manual pull-to-refresh, and a `version` probe with a 3s timeout. No reliance on iOS background tasks.
7. **Order preserved, exponential backoff, capped retries** → `failed` with the last error.
8. **Stamp the capture date** in a tag (`mineki_captured_YYYY-MM-DD`), because Anki timestamps notes at flush time; a week-long backlog would otherwise all look added today and collapse new-card order into burst order.

Capacity: at 0–10 cards/day this is trivial. At a 100+/day peak, a several-day backlog is a few hundred rows and a handful of `addNotes` batches of 50 — well inside SQLite and AnkiConnect's comfort zone.

## Conflicts: why one node

AnkiWeb's merge is per-note by modification time. New notes are the benign case — distinct GUIDs merge cleanly, so an add-only node can flood cards without stepping on anything. What actually conflicts:

- the same note edited on two nodes since last sync (one side's fields lose),
- note-type or deck structure changed on two nodes (can force a full sync, where one collection overwrites the other),
- review history diverging enough that Anki demands a full sync.

A buffer-only design keeps **exactly one authoritative node** — the laptop. There is no second collection, no second notebook schema to keep in lockstep, and no way to force a full sync. That is the whole argument for buffering rather than hosting.

### The 24/7 box, considered

Running AnkiConnect on an always-on machine only helps if that machine *becomes* the desktop: it owns the collection, and the laptop and phone become ordinary clients syncing through AnkiWeb. That is coherent and removes the latency entirely, and it is no worse than today's laptop+AnkiMobile situation.

It is not free: the collection's authority moves to a box running GUI Anki (Xvfb on Linux, or a Mac mini), the schema has to be edited there, and if the box dies the collection is on it. The bad shape is a *second* adder beside the laptop, which is a second collection and a new conflict surface for no benefit at this volume.

Verdict: **buffer for v1.** Revisit the always-on box only if the laptop being off actually blocks you, which at 0–10 cards/day it shouldn't.

## Why not Expo/TypeScript

The TypeScript plan was paid for with "reuse Yomitan's code". With add-only that trade stops working:

- **The dictionary layer is the easy part in either language.** A Yomitan dictionary is a zip of `term_bank_*.json` plus `index.json`; deinflection is the rule tables plus a short loop. Owning that is a few hundred lines. `yomitan-core` is one maintainer, one star, mid-rewrite — the wrong foundation, and not worth choosing a stack for.
- **The app's distinctive work is native.** A share extension is what makes mining usable: select text in Safari or a reader, Share → Mineki → lookup → card. In Xcode that is a target and ~50 lines; in Expo it is a config plugin, a native module and the most fragile part of the build. Recording, Keychain and the outbox have the same shape.
- Yomitan's renderer still runs either way, because glossaries render in a WKWebView.

Expo remains right if Swift is a weak spot, or if Android matters later.

## Licensing

`hoshidicts` and `yomitan-core` are both **GPL-3.0**. Personal use and sideloading are unencumbered. Shipping through the App Store or TestFlight with a GPL-3 dependency is legally murky (Apple's terms add restrictions GPL-3 forbids), so if distribution is ever wanted, write the importer and deinflector in-house from the documented dictionary format instead — the format is data, not code. AnkiConnect is invoked over HTTP and imposes nothing.

## Data sizes

- JMdict (Yomitan zip): 15.7 MB zipped, 165 MB raw, ~530k term rows. Estimated 100–300 MB after import with indexes.
- Local audio collection: ~4.9 GiB as MP3, ~2.5 GiB as Opus. Use MP3; AnkiMobile can't play Opus.

## Sources

- https://github.com/FooSoft/anki-connect
- https://github.com/Manhhao/hoshidicts
- https://github.com/Manhhao/Hoshi-Reader
- https://github.com/yomidevs/yomitan
- https://github.com/louismollick/yomitan-core
- https://github.com/yomidevs/local-audio-yomichan
- https://github.com/ankitects/anki (rslib sync header: `client_ver` is self-declared)
- https://docs.ankiweb.net/sync-server.html
- https://ankiweb.net/account/terms
