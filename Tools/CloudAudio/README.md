# Private pronunciation hosting

Mineki asks a private Cloudflare Worker for a recording. The phone sends the
word, language, optional reading and ordered source IDs in an authenticated
HTTPS request body. Cloudflare processes these fields. The Worker doesn't log
them. The request excludes the sentence, deck, voice recording and photograph.

The build machine keeps the SQLite database for future imports. Only the
Worker reads the lookup data in R2. It hashes the language and normalized
word to select one of 4,096 small JSON pages, matches the complete word and
reading, then reads the MP3 byte range from the first matching source.
A hit uses three R2 reads for the manifest, lookup page and audio. The phone
verifies the returned MP3 against the SHA-256 digest supplied by the Worker.

## Build

Use Python 3.9 or newer. Keep the output outside the checkout and only include
recordings you can store privately. No recordings or credentials ship in the app.

For Thai and Japanese, pass the Local Audio Server add-on's `user_files`
directory with `entries.db` and the installed source folders. The Thai importer
reads Paiboon ThaiDict (`paiboon`). The Japanese importer reads the seven
sources listed in [pack.py](pack.py). The packer preserves aliases, reading restrictions
and source order, normalizes Unicode and omits unreferenced files.
The database and audio directories must come from the same installation.

For US English, extract [Wikimedia Commons Pronunciation (eng-wcp-us)](https://fsi-languages.yojik.eu/audiocollections/audiocollections.html#eng-wcp-us)
and pass the directory containing the FLACs. Install FFmpeg with ffprobe and
libmp3lame. The converter reads SWAC_TEXT and keeps attribution metadata when
transcoding to MP3. Recordings by Dvortygirl (Betsy Megas), SWAC packaging by
Nicolas Vion. See the [collection credits](https://fsi-languages.yojik.eu/audiocollections/detailled/eng-wcp-us/readme.txt)
and individual file tags for licensing. Coverage is partial.

From the repository root, choose a new output directory for each build.

```sh
python3 Tools/CloudAudio/pack.py "$HOME/MinekiAudio" \
  --thai "$HOME/Library/Application Support/Anki2/addons21/1045800357/user_files" \
  --japanese "$HOME/Library/Application Support/Anki2/addons21/1045800357/user_files" \
  --english "$HOME/eng-wcp-us/flac"
python3 Tools/CloudAudio/verify.py "$HOME/MinekiAudio/index.sqlite"
```

Any language may be omitted. To add another language separately, use
`--base /path/to/first/index.sqlite` and supply only the new language. Keep
the first build's packs in R2. To replace a language, build a fresh catalog.

## Add another source

For example, put an English MP3 collection and a UTF-8 TSV file in a private
folder. Use three tab-separated columns, with paths relative to the manifest.
Leave the reading empty for English. Japanese accepts an optional kana reading.

```text
word	reading	file
hello		clips/hello.mp3
```

```sh
python3 Tools/CloudAudio/pack.py "$HOME/MoreAudio" \
  --base "$HOME/MinekiAudio/index.sqlite" \
  --source en british "$HOME/EnglishUK/index.tsv"
node Tools/CloudAudio/deploy.mjs packs "$HOME/MoreAudio"
node Tools/CloudAudio/deploy.mjs publish "$HOME/MoreAudio"
```

Pass `--source` multiple times for different collections in Thai (`th`),
Japanese (`ja`) or English (`en`). Use stable IDs such as
`british` or `ja-news`. The upload only needs the new packs. Existing packs are
still referenced. Newly published recordings in existing sources are available
on the next lookup. Open **Word Audio** to discover additional sources. They
start at the bottom of the priority list. Disabled sources stay disabled.
In **Settings → Word Audio**, tap a language and drag the sources into order.
Mineki tries the next source on a lookup miss. If a matched download fails,
it stays pending for retry so a network outage cannot change the chosen voice.

## Deploy

Use Node.js 22 or later. Supply `CLOUDFLARE_ACCOUNT_ID` and
`CLOUDFLARE_API_TOKEN` via a trusted credential manager. The deployment
token needs Workers Scripts Edit and Workers R2 Storage Edit for the account.
Configure a workers.dev subdomain. Check storage and usage against
[Cloudflare's R2 pricing](https://developers.cloudflare.com/r2/pricing/) before uploading.

Create the private Standard bucket once. Generate a separate 32-byte random
read key in a private directory. Replacing the key and deploying again revokes
previous setup codes. Keep the bucket private and leave public R2 access off.

```sh
umask 077
mkdir -p "$HOME/.config/mineki"
key="$HOME/.config/mineki/audio.key"
test -e "$key" || openssl rand -hex 32 > "$key"
node Tools/CloudAudio/deploy.mjs create
node Tools/CloudAudio/deploy.mjs packs "$HOME/MinekiAudio"
node Tools/CloudAudio/deploy.mjs publish "$HOME/MinekiAudio"
node Tools/CloudAudio/deploy.mjs worker "$key"
```

The script manages the Worker and bucket named `mineki-word-audio`.
`publish` builds the lookup pages locally, checks every referenced pack size
against R2, uploads the immutable lookup files, then replaces `v1/lookup.json`
in one write. Keep the previous files for any in-flight requests. Keep the
build database private and use it as the base for future additions.

The Worker receives only a hash of the read key. Both routes require
`Authorization: Bearer <read-key>`.

- `GET /v1/sources` returns source IDs grouped by language.
- `POST /v1/audio` accepts JSON such as
  `{"language":"th","word":"แมว","sources":["paiboon"]}`. Include `reading`
  when matching Japanese kana. A hit returns the MP3, `X-Audio-Source` and
  `X-Audio-SHA256`. HTTP 204 means no match. Missing objects and storage errors
  return 503 so the app can retry.

In **Settings → Word Audio**, paste the HTTPS Worker origin followed by
`#` and the lowercase hex read key as a single setup code. Tap **Connect**.
Treat this code like a password. Keep the Cloudflare API token on the
deployment machine. Mineki stores the setup code in device-only Keychain
after validating the source list. Use **Disconnect** to forget the key and
return new cards to desktop sources. Previously queued cloud requests
require a working connection to finish.

## Test without Cloudflare

```sh
python3 -B Tools/CloudAudio/test_pack.py
node --test Tools/CloudAudio/worker.test.mjs
swift test --filter CloudAudioTests
```
