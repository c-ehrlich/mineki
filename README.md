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
When you stop a sentence or word recording, Mineki trims the silence before
and after your voice, keeping a short margin so the first and last sounds
stay intact. Recordings without clear silence keep their full length.
Mineki saves new photos as JPEGs of at most 200 KB, so they upload quickly
even through a Tailscale relay. It limits the longest side to 1200 pixels and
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
The sentence keeps 食べた. Anki uses the same headword and reading for
`{{ word }}`, `{{ reading }}` and pronunciation lookup. If you clear all the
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
- Only cards finished in a language that sends to Anki enter the outbox.
  Autosave and **Finish Later** never queue notes. Deleting a library copy
  leaves its Anki delivery unchanged.

[Restored editor](docs/screenshots/editor/recovery.png) ·
[Record a word](docs/screenshots/editor/record-word.png) ·
[Two recordings](docs/screenshots/editor/pronunciation.png) ·
[Anki preview](docs/screenshots/editor/preview.png)

Run the app tests with Product → Test. Use a physical iPhone to check camera
capture and microphone quality. In Simulator, use Photo Library to try a photo.

### Connect to Anki

1. Open Anki on your laptop with AnkiConnect enabled. Connect both devices
   to Tailscale with MagicDNS enabled. AnkiConnect usually listens on
   `http://127.0.0.1:8765` on the laptop. To give your phone private HTTPS
   access, use [Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve).
   Check `tailscale serve status` first. If HTTPS port 443 is unused, run
   `tailscale serve --bg http://127.0.0.1:8765` on the laptop. Restrict
   access to your devices and keep AnkiConnect bound to loopback.

   Tap the gear in **New Card** to open **Settings**. Under **Sync**, enter
   the computer name shown in Tailscale, such as `study-mac`. Tap **Connect to Anki**. Mineki uses
   MagicDNS to find the full name and checks AnkiConnect over HTTPS on
   port 8765, then 443. If neither answers, enter a custom HTTPS port.
   You can also paste a complete HTTPS URL to use just that address,
   including any port and path. Mineki only asks for an API key if
   AnkiConnect requires one. It saves the connection in Keychain after
   verifying the API and downloading the deck and note type catalog.

   [Setup](docs/screenshots/anki-setup/start.png) ·
   [Custom port](docs/screenshots/anki-setup/port.png) ·
   [API key](docs/screenshots/anki-setup/key.png)

   For Simulator testing, run `python3 Tools/mock_anki.py` on the Mac,
   then tap **Use Local Mock Server** and **Connect to Anki**.
2. Languages unlock once sync works. Open a language under **Languages** and
   turn on **Send New Cards to Anki**. Mineki picks the deck named after the
   language and the Basic note type when they exist. Change the deck and note
   type, then choose what fills each field, such as **Sentence Audio** for a
   `Recording` field. Choose **Custom Template** to combine placeholders and
   text in one field. Photos and audio stay on the phone unless a field
   uses them. Changes save as you make them. Turn the switch
   off to keep new cards on the iPhone; turning it back on restores the fields.
   In **New Card**, the line above **Add Card** shows the deck, or
   **On iPhone only · Choose Anki Deck** when the language isn't set up.

   [Settings](docs/screenshots/settings/settings.png) ·
   [Language](docs/screenshots/settings/language.png) ·
   [Field menu](docs/screenshots/settings/field-menu.png) ·
   [New Card](docs/screenshots/settings/new-card.png)
3. Add a card. The selected definitions and typed meaning share a field
   with line breaks. Mineki copies mapped photos and sentence recordings
   into the outbox. Mapped pronunciation uses the ordered sources
   selected when the card was saved. Changes to the library copy do not
   change a queued note.
4. Mineki tries to deliver when a card is queued, the app becomes active,
   or connectivity returns. While the app is open and notes are waiting, a
   failed try is repeated after 1, 2, 4 and 8 minutes, then every 15 minutes. Open **Settings → Sync → Outbox** to check
   pending notes, retry blocked notes, send without a missing pronunciation,
   or swipe to remove an unsent note. A note leaves the outbox once Anki has
   it. **Sync Now** retries manually. Use **Refresh Decks and Note Types**
   after changing the desktop collection.
5. The Library shows each saved card's status: **On iPhone only**,
   **Waiting to sync**, **Needs attention in Outbox** or **In Anki**. A card
   saved while its language didn't send to Anki stays on the iPhone. Open it
   and tap **Send to Anki**, or use **Send Cards to Anki** at the top of the
   Library to send all of them with each language's current fields. Removing
   a note from the outbox puts its card back to **On iPhone only**. While
   cards are waiting, the top of the Library and the card's page show the
   last error, the time of the next automatic try, and **Sync Now**.

   [Waiting cards](docs/screenshots/sync/library-waiting.png) ·
   [Waiting card](docs/screenshots/sync/card-waiting.png)

   [Library](docs/screenshots/library/send-all.png) ·
   [Card](docs/screenshots/library/card.png) ·
   [In Anki](docs/screenshots/library/in-anki.png) ·
   [Outbox](docs/screenshots/library/outbox.png)

The local SwiftData save includes a snapshot of the mapped note and its
delivery UUID. Mineki clears that snapshot after SQLite acknowledges the
same UUID. A restart between these writes resumes the transfer. Each server
URL gets a separate database and media directory. Finish or remove pending
notes before disconnecting.

### Preview a card

With Anki turned on for the language and a word, tap **Preview** beside **Finish Later**.
The preview uses the cached note type and the same templates as delivery.
It shows fields in Anki order, including empty fields, photos and playable
local recordings. **Word audio at sync** marks a pending pronunciation.
Preview works offline and never writes media or queues a note. Desktop Anki
applies its card layout and styles when you review.

### Anki field templates

Each field of an existing Anki note type gets one source: nothing, a single
value such as **Word Audio**, or a **Custom Template**. Mineki leaves the
desktop card design alone. A single value is the same as a template holding
only that placeholder, so `{{ sentence_audio }}` shows as **Sentence Audio**. For a **Basic** note with **Front** and **Back**
fields, tap **Add Photo and Audio** on the default layout to get these values.

**Front**

```text
{{ word }}
{{ word_audio }}
```

**Back**

```text
{{ photo }}
{{ definition }}
{{ sentence_audio }}
```

For a dedicated image field, choose **Vocabulary** in the mock and put
`{{ photo }}` in **Photo**. On your laptop, make sure the Anki card design
displays that field. You can reuse a placeholder in several fields.

| Placeholder | Content |
| --- | --- |
| `{{ word }}` | The word saved on the card |
| `{{ definition }}` | Selected definitions followed by the typed meaning |
| `{{ sentence }}` | Typed or transcribed sentence |
| `{{ translation }}` | English translation of a Thai or Japanese sentence |
| `{{ photo }}` | Context photo |
| `{{ word_audio }}` | Your pronunciation recording or, if requested, audio from the selected sources |
| `{{ sentence_audio }}` | Sentence recording |
| `{{ reading }}` | Reading when the lookup supplies one. Sample entries have none. |

Mix placeholders with plain text. Spaces inside the braces are optional.
Each nonempty line becomes a line in Anki. A missing photo or recording
on its own line leaves no gap. The first Anki field needs a value. Use
`{{ word }}` there for a reliable default. The editor supports substitutions
only. HTML, helpers and conditional blocks are outside the template syntax.
Queued cards keep the field assignments they were saved with. Editing a
language's fields only affects future captures.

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

The translation stays with the card in the Library. To send it to Anki,
choose **English Translation** for a field in the language’s settings or
add `{{ translation }}` to a custom template.

[Thai](docs/screenshots/translation/editor.png) ·
[Japanese](docs/screenshots/translation/japanese.png) ·
[Manual entry](docs/screenshots/translation/unavailable.png) ·
[Library](docs/screenshots/translation/library.png) ·
[Anki fields](docs/screenshots/translation/mapping.png) ·
[Preview](docs/screenshots/translation/preview.png)

### Record your own pronunciation

Tap **Record Word**, stop and then tap **Use Recording**. This works in every
language without configuring an audio server. Play the clip or open its
menu to record again or remove it. The sentence clip stays separate.
Your recording takes precedence over automatic lookup for this card.
It goes to Anki only when the language's fields include `{{ word_audio }}`. Removing
it before saving brings back the previous automatic audio preference.

### Try AnkiMobile delivery on iPhone

This experiment uses AnkiMobile’s [addnote URL](https://docs.ankiweb.net/ankimobile/url-schemes).
Only newly finished cards for the languages you enable enter the mobile queue.
Existing desktop requests keep their original destination. Open **Settings →
AnkiMobile → Connect to AnkiMobile** and approve the request. AnkiMobile
replaces the clipboard with its list. Mineki reads and clears that item and
saves suggestions on this iPhone. Connecting sends no cards. Refresh after
editing a note type or switching profiles.

Choose **Thai**, search for a deck and note type, and check the field mapping.
Selecting a different note type with known fields suggests common text fields
and resets optional media and ID mappings. If a list is missing, enter the
exact names manually. To require a particular profile, select it under
**Profile**. Tap **Save for AnkiMobile**.

1. In a Debug build, tap **Queue Thai Samples**. The three-card test queues
   ข้าว as rice, ข้าว as meal, and a copy of the first card. Each run gets
   a distinct label so you can repeat the test. These are real additions
   once you send them. Use a disposable deck or profile.
2. Open **Library** and tap **Send 3 to AnkiMobile**. Approve any iOS
   opening prompts. Expect two new notes and one skipped copy. Search for
   `tag:mineki` in AnkiMobile and verify any existing notes are unchanged.
3. Start with one note per handoff. Time 10 or 20 notes, then try experimental
   groups of two or five. Only the last note in a group returns to Mineki.
   Keep the phone unlocked. The timer measures callbacks, excluding AnkiWeb
   sync. Optional sync opens AnkiMobile without confirming cloud completion.
4. For media, provide separate fields for word audio, sentence audio and
   photo. Add a real card with a recording and a photo. To test automatic
   pronunciation, connect **Word Audio** first. Check playback and image
   display in AnkiMobile. Blank field mappings omit the corresponding data.
   Mineki hands AnkiMobile temporary file links on the iPhone. They expire
   after the handoff or 30 seconds. If AnkiMobile returns without fetching
   every file, Mineki stops the batch and keeps the group unconfirmed.
   Check the note and playback before marking it found.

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
interrupted handoff failed. The experiment deliberately offers no blind retry.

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
appears in **New Card**. Play it there before saving. Desktop sources also
work while the laptop is reachable. Turn off **Get Word Audio** to skip a
word, or record your own pronunciation to override the download.

**Add Card** saves the clip with the card. If the download is still running,
it continues in the Library. The finished clip also survives **Finish Later**
and editor recovery. Map **Word Audio** to include it in Anki.
If you were offline, use **Settings → Word Audio → Sync Word Audio** before
sending to AnkiMobile. AnkiMobile delivery uses saved recordings and waits for
any download already in progress. Desktop delivery can retry unresolved requests.

[Cloud setup](docs/screenshots/cloud-audio/setup.png) ·
[Connected sources](docs/screenshots/cloud-audio/connected.png) ·
[Thai audio](docs/screenshots/cloud-audio/thai.png) ·
[Source priority](docs/screenshots/cloud-audio/priority.png) ·
[Play downloaded audio](docs/screenshots/word-audio/editor-available.png) ·
[No audio](docs/screenshots/word-audio/editor-missing.png)

### Desktop word audio

1. Install [Local Audio Server for Yomichan](https://ankiweb.net/shared/info/1045800357)
   in desktop Anki. Follow the [add-on setup](https://github.com/yomidevs/local-audio-yomichan)
   to install and index your own MP3 or M4A clips. The add-on alone has no
   recordings. Leave Anki running while choosing words.
2. On the laptop, run `curl http://127.0.0.1:5050/`. Expect a Local Audio
   Server version. If the [add-on port](https://github.com/yomidevs/local-audio-yomichan/blob/master/plugin/consts.py)
   differs, use your port instead of 5050 in both commands. Check
   `tailscale serve status`. If HTTPS port 8443 is free, run
   `tailscale serve --bg --https=8443 http://127.0.0.1:5050`. This gives the
   phone a separate [Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve)
   route for audio alongside AnkiConnect. Limit access to your devices.
   The add-on has no authentication.
3. Open **Settings → Word Audio**. If you connected to Anki with a Tailscale
   name, leave the address blank to use the same computer on port 8443.
   Otherwise enter the audio HTTPS origin printed by Serve, including its
   port. A custom address takes priority. Simulator on the same Mac can use
   `http://127.0.0.1:5050`. Tap **Check Connection** to verify the add-on
   version without sending a word. This checks connectivity only.
4. Enter source IDs from your add-on configuration for each language.
   For example, use `forvo` if that collection contains your Thai recordings,
   or `jpod,nhk16` for Japanese. The first compatible recording wins. Use
   distinct collections for different languages because the add-on has no
   language filter. Leave a language blank to disable automatic requests.
5. In **Settings**, open the language and map **Word Audio** to a field or
   include `{{ word_audio }}` in a template. **Add Card** saves the clip or
   its pending request offline. Turn off **Get Word Audio** to skip a card.
   Desktop delivery uploads the clip and adds the note before asking
   Anki to sync with AnkiWeb.
   No separate audio sync is needed. If the server is down, the note stays
   queued and other cards with no pending downloads can still go through.

**Already saved cards.** For a note blocked by an earlier miss, tap **Retry**
in **Settings → Sync → Outbox** after fixing the server. Queued notes keep
their source IDs. To change them, remove the unsent note from the outbox,
update the request in the Library and send the card again.

**Sync Word Audio** in Settings or Library downloads missing clips to the
phone, including previous misses. It leaves queued and delivered notes
unchanged. A card sent from the Library later uses its saved MP3 or M4A.

[Settings](docs/screenshots/word-audio/settings.png) ·
[Connection check](docs/screenshots/word-audio/connected.png)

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

The package implements note composition, SQLite storage, shared media,
AnkiConnect discovery and delivery. WordAudio supports the desktop add-on and, on Apple
platforms, a private cloud catalog with on-device lookup. The Dictionaries module imports Yomitan v3 text
entries and form links for local lookup. The share extension is still to come.

## Modules

Each row is a separate SwiftPM library target. Only the app wires up concrete
services. The share extension can enqueue notes without linking the delivery
worker or contacting the laptop.

| Module | Responsibility | Depends on |
| --- | --- | --- |
| [MinekiCore](Sources/MinekiCore) | Language profiles, words, editable drafts, captured notes and durable media references | Foundation |
| [Deinflection](Sources/Deinflection) | Generate Japanese dictionary candidates with grammatical tags and inflection steps | Foundation |
| [Dictionaries](Sources/Dictionaries) | Index Yomitan v3 dictionaries and look up English, Thai and Japanese terms locally | MinekiCore, MinekiDeinflection, SQLite, ZIPFoundation, optional NaturalLanguage |
| [Composer](Sources/Composer) | Map definitions into editable Anki fields | MinekiCore, Dictionaries |
| [WordAudio](Sources/WordAudio) | Resolve pronunciations from the desktop add-on or a private cloud catalog | MinekiCore, CSQLite |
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
- Render sound markers and image tags only when preparing the Anki payload
  so retries never append them twice.

## Setup and delivery

The app opens `SQLiteOutbox(directory:)` under Application Support.
The store manages a versioned database and a `Media` directory. A future
share extension will need the store in a shared App Group container.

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

To use the same desktop source with the package outbox, pass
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

### Offline capture and delivery test

On a Mac with Xcode, run
`python3 -B Tools/test_offline_delivery.py <simulator-UDID>`. The runner
uses a separate test app and a temporary loopback port. Its first launch
mines 食べた with the server offline, queues the note and exits. The second
launch syncs with a mock that accepts the note but returns HTTP 503. The
test checks for a single note, the original sentence, selected meaning,
headword and reading, the ordered pronunciation request and the hashes
of all three media files. The mock pronunciation is test data.
Append `--manual` to run the same scenario with a generated M4A
pronunciation. Both runs check the preview before saving. The manual
run also checks that there were no desktop pronunciation requests.

Run `swift test --filter interruptedDelivery` for the recovery scenarios.
Tests bind ephemeral ports and leave any manual development server alone.
Use a disposable desktop Anki profile for the first live compatibility check.
See [stack research](docs/stack-research.md) for longer-term sync plans.
