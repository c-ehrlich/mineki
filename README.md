# Mineki

Mineki is a personal iOS app for creating vocabulary notes in Anki.
Look up words and save cards offline. Cloudflare provides optional word
audio. Send cards to AnkiMobile on the same iPhone and use AnkiMobile for
review and AnkiWeb sync.

## iPhone app

Open [Mineki.xcodeproj](Apps/Mineki/Mineki.xcodeproj) in Xcode 16 or later
and run the **Mineki** scheme on iOS 17 or later. For a physical iPhone,
choose your signing team and a unique bundle identifier. The app references
the Swift package at the repository root.

**New Card** opens in Thai on first launch. Take a photo or choose one from
the system picker, record and replay a sentence, and type a word in any order.
When you stop a sentence or word recording, Mineki trims the silence before
and after your voice, keeping a short margin so the first and last sounds
stay intact. Recordings without clear silence keep their full length.
Mineki saves new photos as JPEGs of at most 200 KB.
It limits the longest side to 1200 pixels and
keeps smaller photos at their original size. A detailed photo is saved at
lower quality first (75%, 60%, then 50%), then at 1000, 800 or 640 pixels
until it fits.

On iPhones with Image Playground available, add sentence text and tap
**Generate** beside **Photo Library**. On iOS 18.4 or later, choose
**Cartoon**, **Illustration** or **Sketch**. iOS 27 also offers **Realistic**
and uses Apple's Private Cloud Compute, which requires a connection.
Mineki opens Apple's editor inside the app with the English translation
if you have one, or the original sentence otherwise. You can change the
style and prompt before choosing an image. To replace an existing photo,
tap **…** on the photo and choose **Generate from Sentence**. Canceling
keeps the current photo.

Open **Dictionaries** from the language menu, Library, or English Lookup.
Select Thai, Japanese or English and choose **Import Yomitan ZIP** to add one
or more format 3 dictionaries from Files. Each language keeps its own switches
and lookup order. A declared source language must match your selection.

Tap **Edit** and drag to set priority among equally ranked results. Importing
the same title in the same language updates it in place and keeps its switch
and position. Swipe left and confirm to remove a dictionary. Saved cards and
queued Anki notes keep their definitions. If no definitions are enabled for
a language, New Card offers sample entries and manual input.

For English, import a dictionary such as the English-to-English
[WTY edition](https://yomidevs.github.io/wiktionary-to-yomitan/download/).
Choose **English Lookup**, use the card’s sentence or paste a new one, then
choose **Look Up** and tap a word or select a phrase. The headword picker
offers alternatives from your enabled English dictionaries.

For all three languages, New Card checks every line of the first entry
on a fresh lookup. Compare entries by source, tap **Select all** to add
another entry, or toggle individual lines. **Clear** affects just that entry.
Drafts remember your choices, including an empty selection. Identical checked
text appears once on the saved card. English Lookup uses the same controls.
Tap **Use on Card** there to apply your choices. Use **Add Sentence Text**
to save the sentence.

**Add Card** saves the headword and reading of the first checked entry.
For example, searching for 食べた saves 食べる with the reading たべる.
The sentence keeps 食べた. Mineki uses that headword and reading for both
pronunciation lookup and the corresponding AnkiMobile fields. If you clear all the
definitions, the top match supplies the headword. With no match, Mineki
keeps the word you typed. **Finish Later** keeps the original search text.

- **Finish Later** saves a draft even if you only have a photo or recording.
  Open the tray, select a draft and tap **Resume Draft** to continue.
- **Add Card** requires a word. It saves locally and clears the form for the
  next word. Use the tray to review cards or swipe to delete.
- Mineki autosaves the open editor on this iPhone. Reopening the app restores
  text, checked meanings, the photo and completed recordings, including edits
  in the sentence sheet. **Clear Card** discards the recovery copy.
  **Discard Changes** leaves a resumed Library draft as it was.
- Cards for languages with an AnkiMobile destination enter the Library queue.
  **Finish Later** and autosave never queue cards. Deleting a queued card
  removes it from the queue. Deleting a sent card leaves the Anki note intact.

[Restored editor](docs/screenshots/editor/recovery.png) ·
[Record a word](docs/screenshots/editor/record-word.png) ·
[Two recordings](docs/screenshots/editor/pronunciation.png)

Run the app tests with Product → Test. Use a physical iPhone to check camera
capture and microphone quality. In Simulator, use Photo Library to try a photo.

### Settings

Open the gear on **New Card**. Set up [AnkiMobile](#ankimobile-delivery)
to choose decks and fields, and [Word Audio](#cloud-word-audio) to download
pronunciations. Either feature works independently. Without a destination
for a language, finished cards stay on this iPhone.

[Settings](docs/screenshots/mobile-only/settings.png) ·
[Thai field mapping](docs/screenshots/mobile-only/thai.png) ·
[Library](docs/screenshots/mobile-only/library.png)

### Record audio

A short tone and a tap mark the start of each recording. Mineki waits for
the tone to end so it isn't recorded. A live waveform shows that the
microphone is picking up your voice. Tap anywhere on the row to stop.

When you tap Stop, Mineki reduces steady hum and background noise on the
device, trims quiet edges, and adjusts the volume so word and sentence
recordings play at a similar level. Listen back before choosing **Use
Recording**, **Retake** or the trash button. Retaking or discarding a new
recording keeps the previous clip. Downloaded pronunciations stay as supplied.

Mineki keeps the original take if cleanup appears to remove too much speech
or the recording exceeds one minute. An interruption or moving to the
background skips review and keeps the original if cleanup is still running.
At larger text sizes **Retake** shows only its icon and **Use Recording**
moves to its own line.

[Recording](docs/screenshots/recording/recording.png) ·
[Review](docs/screenshots/recording/review.png) ·
[Review in Dark Mode](docs/screenshots/recording/review-dark.png) ·
[Review with large text](docs/screenshots/recording/review-large-text.png) ·
[Saved clips](docs/screenshots/recording/saved.png)

### Choose a word from a sentence

Tap **Record Sentence**, stop, then tap **Use Recording**. Mineki opens the
sentence editor and starts transcription if the sentence is empty. Use **Edit Text**
to correct the transcript. Tap a word in the transcript or select a phrase
to narrow the list. The highlight shows the first match. **All Words**
restores the full list.

Choose a suggestion to add the headword and every line of the top entry
to the card, keeping the recording and full sentence. **Done** saves the
sentence without changing your vocabulary word.

Mineki [requires on-device recognition](https://developer.apple.com/documentation/speech/sfspeechrecognitionrequest/requiresondevicerecognition).
Support varies by device and language. If recognition is unavailable or
permission is denied, the audio stays on the card. Type the sentence or
retry from the editor. A new recording never replaces existing sentence
text without confirmation. Interrupted recordings and reopening a draft
do not trigger a speech permission prompt.

You can also tap **Add Sentence Text**, type or paste a sentence and choose
**Look Up in Sentence**. With a suitable English dictionary, tapping either
“handed” or “over” in “She handed it over.” offers **handed … over → hand over**
alongside the individual word. The picker uses the same enabled dictionaries
for typed and transcribed text.

Try **มะม่วงลูกนี้หวานอร่อยมาก** in Thai. Tap **หวาน** to look up “sweet”
and keep the full sentence as context. **Done** keeps the current word.
**Finish Later** also works with just a sentence. A draft can be resumed
from the library.

Word suggestions combine Apple's word tokenizer with the enabled
dictionaries. In Thai, [ThaiLookup](Packages/ThaiLookup) ranks overlapping
matches offline. **Choose a Word** shows the preferred words in sentence
order. **Other Matches** keeps alternate splits and compounds available.
For example, **เธอมีตากลมโต** (“She has big round eyes”) suggests **ตา** and
**กลม**, with **ตาก** among the alternatives. The previews show up to three
dictionary entries. Choose a word to review its full definitions.
Japanese deinflects tokens before lookup. The word field stays editable
when the suggestions miss a word or split it incorrectly.

[Record](docs/screenshots/record-to-word/start.png) ·
[All words](docs/screenshots/record-to-word/picker.png) ·
[Tap an expression](docs/screenshots/record-to-word/focused.png) ·
[Review definitions](docs/screenshots/record-to-word/selected.png) ·
[Saved card](docs/screenshots/record-to-word/saved.png) ·
[Choose a Thai word](docs/screenshots/thai-ranking/picker.png) ·
[Other matches](docs/screenshots/thai-ranking/alternatives.png) ·
[Review the card](docs/screenshots/sentence/selected.png) ·
[Open it in the library](docs/screenshots/sentence/library.png)

### Translate a sentence into English

On iOS 18 or later, choose a word or tap **Done** in a Thai or Japanese
sentence. Mineki uses [Apple Translation](https://developer.apple.com/videos/play/wwdc2024/10117/)
to fill in English below the sentence on **New Card**. If a language pack
is missing, tap **Download Languages** and approve the download. Once installed,
translation runs automatically on the iPhone and works offline.

Tap the English text to correct it. Changing the sentence or study language
clears the translation and starts again. Choosing a different word keeps
your edits. Tap **Skip** to save without waiting. You can also enter English
by hand on iOS 17 or when translation is unavailable.

The translation stays with the card in the Library. In **Settings →
AnkiMobile**, choose the language and map **Translation** to its own field.

[Thai](docs/screenshots/translation/editor.png) ·
[Japanese](docs/screenshots/translation/japanese.png) ·
[Manual entry](docs/screenshots/translation/unavailable.png) ·
[Library](docs/screenshots/translation/library.png)

### Record your own pronunciation

Tap **Record Word**, stop and then tap **Use Recording**. This works in every
language without configuring an audio server. Play the clip or open its
menu to record again or remove it. The sentence clip stays separate.
Your recording takes precedence over automatic lookup for this card.
It goes to AnkiMobile when you map **Word audio** for the language. Removing
it before saving brings back the previous automatic audio preference.

### AnkiMobile delivery

Mineki uses AnkiMobile’s [addnote URL](https://docs.ankiweb.net/ankimobile/url-schemes).
Open **Settings → AnkiMobile → Connect to AnkiMobile** and approve the request. AnkiMobile
replaces the clipboard with its list. Mineki reads and clears that item and
saves suggestions on this iPhone. Connecting sends no cards. Refresh after
editing a note type or switching profiles.

Choose **Thai**, search for a deck and note type, and check the field mapping.
Selecting a different note type with known fields suggests common text fields
and resets optional media and ID mappings. If a list is missing, enter the
exact names manually. To require a particular profile, select it under
**Profile**. Tap **Save for AnkiMobile**.

**Add Card** queues new cards for each enabled language using its current
mapping. Open **Library** and tap **Send … to AnkiMobile**. Keep the phone
unlocked and allow any iOS prompts as the apps switch. One note per handoff
is the default. Experimental groups of two or five only confirm at the end
of each group. **Start AnkiWeb sync afterward** opens AnkiMobile to sync
after a successful batch. Mineki receives no confirmation of AnkiWeb sync.

To include older cards saved only on this iPhone, choose **Queue Saved Cards**
in Library or **Queue for AnkiMobile** on an individual card. This snapshots
the current fields. Cards marked **Previous delivery** have an earlier
delivery record. Mineki keeps them in the Library and excludes them from
the queue because they may already be in Anki. Check those notes in Anki.

Map each attachment to a separate field. Leave fields blank to omit them.
Mineki serves the files on the iPhone for up to 30 seconds per handoff.
If AnkiMobile returns without fetching every file, Mineki stops the batch
and leaves the group unconfirmed. Check the note and playback before
marking it found.

Mineki saves a fingerprint of the language and mapped content, including media,
before each handoff. This history survives removal of a Library card. By default
`dupes=1` allows another note with the same word. Mineki only requests new notes
and never updates or merges existing notes. It cannot inspect earlier imports
from another installation or desktop. For an additional check in Anki, use a
note type whose first field is dedicated to a unique ID, and set **First field
ID** to its name. Mineki supplies the fingerprint and leaves Anki’s own duplicate
check enabled. Keep the ID field off your review template.

To test interruption, return to Mineki without a success callback and tap
**Stop Batch** if needed. The unconfirmed group stays excluded from all future
sends, even after restarting. Open each affected card and use **Find Note in
AnkiMobile**. Only mark it found if its unique tag exists. Never assume an
interrupted handoff failed.

### Cloud word audio

Open **Settings → Word Audio** and paste your private Mineki setup code.
Tap **Connect**. Mineki loads the list of sources and refreshes it when you
open Word Audio. Tap Thai, Japanese or English to enable sources and drag them into
priority order. Mineki uses the first source with a matching word and reading.
Turn off all sources to skip a language. The importer supports Paiboon ThaiDict,
seven Japanese collections, US English from Wikimedia Commons and custom MP3
collections. [Build and deploy a private server](Tools/CloudAudio/README.md).

When you choose a word, Mineki sends the headword, language, optional
reading and source order to your private Worker. The first matching MP3
appears in **New Card**. Play it there before saving. Turn off **Get Word Audio** to skip a
word, or record your own pronunciation to override the download.

**Add Card** saves the clip with the card. If the download is still running,
it continues in the Library. The finished clip also survives **Finish Later**
and editor recovery. Map **Word Audio** to include it in Anki.
If you were offline, use **Settings → Word Audio → Sync Word Audio** before
sending to AnkiMobile. AnkiMobile delivery uses saved recordings and waits for
any download already in progress. For a card with an old audio source, open
its Library entry and select **Use Current Audio Sources** or cancel the request.
Mineki never sends old source IDs to the Worker.

[Cloud setup](docs/screenshots/mobile-only/word-audio.png) ·
[Connected sources](docs/screenshots/mobile-only/sources.png) ·
[Thai audio](docs/screenshots/cloud-audio/thai.png) ·
[Source priority](docs/screenshots/cloud-audio/priority.png) ·
[Play downloaded audio](docs/screenshots/word-audio/editor-available.png) ·
[No audio](docs/screenshots/word-audio/editor-missing.png)

### Dictionaries

Mineki includes Jitendex (Japanese–English) and two Thai–English dictionaries,
LEXiTRON and [ThaiReader](https://thaireader.app/words/downloads). They work
offline. Mineki imports new bundled dictionaries once, including on upgrade.
You can reorder or disable them. Removing one frees its index and Mineki
remembers the deletion. Its original archive remains in the app bundle.

English dictionaries share a local SQLite index of terms and form links.
Thai and Japanese use a separate SQLite file per dictionary. Their importer
accepts an enclosing folder in a ZIP. Japanese lookup uses the rules column
to filter deinflections, including generic verb tags. Frequency dictionaries
can rank homographs. Pitch dictionaries are stored for future use.
The app shows plain text and saves the lines you choose.

Jitendex is © Stephen Kraus, licensed CC BY-SA 4.0. LEXiTRON is published by
NECTEC. Its open-data portal marks the dataset public but does not state a
license, so review that before distributing a build outside personal use.
The [Thai learner word list, release v52, by ThaiReader](Apps/Mineki/Mineki/ThaiReader-Credits.txt)
is adapted under CC BY-SA 4.0 and includes AI-assisted definitions.
The three archives total about 39 MiB. The Jitendex and LEXiTRON indexes
take about 610 MB after first launch. Delete the files in
`Apps/Mineki/Mineki/BundledDictionaries` before building to ship an app with
no bundled dictionaries.

Under **Dictionaries → Thai → Word ranking**, leave **General** on for mixed
text or try [**Fiction**](docs/screenshots/thai-reader/settings.png) for novels
and dialogue. Both keep [alternative matches](docs/screenshots/thai-reader/sentence.png)
available. [Selecting a word](docs/screenshots/thai-reader/selected.png) keeps
the original sentence. See the [evaluation and rebuild steps](docs/thai-fiction.md).

The [two ranking models](Apps/Mineki/Mineki/ThaiAdaptive-Credits.txt) total
10.6 MiB and are licensed separately under CC BY-SA 4.0. The MIT-licensed
ThaiLookup package ships without data. Mineki loads the selected profile on
first use. If Fiction cannot load, Mineki tries General. If General cannot
load, it uses dictionary ranking with Apple's tokenizer.

To prepare Thai and Japanese dictionaries from the command line, pass the app’s `Application Support/Dictionaries` folder:

```sh
swift run dictionary-import \
  "/path/to/.../Library/Application Support/Dictionaries" ~/Documents/thai/dicts/*.zip
```

Use `--lookup <folder> ja 食べた` to check a lookup from the terminal.

[Manage dictionaries](docs/screenshots/shared-dictionaries/manager.png) ·
[Set priority](docs/screenshots/shared-dictionaries/priority.png) ·
[Thai](docs/screenshots/shared-dictionaries/thai.png) ·
[Japanese](docs/screenshots/shared-dictionaries/japanese.png) ·
[Compare entries](docs/screenshots/shared-dictionaries/definitions.png)

## Swift package

Open [Package.swift](Package.swift) in Xcode or run `swift test` with Swift 6.
For a single module, use `swift build --target WordAudio` or
`swift test --filter DeliveryTests`. No credentials, dictionaries or live Anki
profile are needed for the tests. On macOS and Linux the HTTP tests start
isolated local servers using Python 3. Linux also needs SQLite development
and zlib headers (`libsqlite3-dev` and `zlib1g-dev` on Debian).

## Modules

The iPhone app links MinekiCore, Dictionaries, WordAudio and ThaiLookup.
Its queue and receipts live in SwiftData. The standalone Swift package
also contains [desktop delivery libraries and tests](docs/desktop-package.md).
Those targets are separate from the app.

| Module | Responsibility | Depends on |
| --- | --- | --- |
| [MinekiCore](Sources/MinekiCore) | Language profiles, words, editable drafts, captured notes and durable media references | Foundation |
| [Deinflection](Sources/Deinflection) | Generate Japanese dictionary candidates with grammatical tags and inflection steps | Foundation |
| [Dictionaries](Sources/Dictionaries) | Index Yomitan v3 dictionaries and look up English, Thai and Japanese terms locally | MinekiCore, MinekiDeinflection, SQLite, ZIPFoundation, optional NaturalLanguage |
| [Composer](Sources/Composer) | Map definitions into editable Anki fields | MinekiCore, Dictionaries |
| [WordAudio](Sources/WordAudio) | Download verified recordings from the private Cloudflare Worker | MinekiCore |
| [Recording](Sources/Recording) | Record, finish or cancel a microphone clip | MinekiCore |
| [Outbox](Sources/Outbox) | Persist notes, media, delivery state, settings and cached metadata | MinekiCore, system SQLite |
| [AnkiConnect](Sources/AnkiConnect) | Talk to desktop Anki and upload completed notes and files | MinekiCore |
| [Delivery](Sources/Delivery) | Standalone desktop audio lookup, delivery, retries and duplicate checks | MinekiCore, WordAudio, Outbox, AnkiConnect |

## Language profiles

English, Japanese and Thai are the initial study languages. Each
[profile](Sources/MinekiCore/LanguageProfile.swift) uses a language tag and
lists local dictionaries and pronunciation sources in priority order.
Lookup uses the selected profile's dictionaries and language-specific rules.
Readings and their destination fields are optional.

With no audio source configured, Mineki skips automatic pronunciation.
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
