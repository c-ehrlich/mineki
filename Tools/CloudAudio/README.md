# Private pronunciation hosting

Mineki downloads a SQLite catalog over HTTPS, searches it on the phone and
fetches one recording at a time. The Worker knows which bytes were requested.
The phone sends no word, sentence, deck, voice recording or photograph.

Each R2 object holds up to 32 MiB of concatenated MP3s. Its name is the SHA-256
of the bytes. The index stores a pack ID, byte range and SHA-256 per clip.
Old catalogs continue to work after publication as long as their packs remain
in the bucket. Refresh the catalog on every phone before removing any old packs.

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
still referenced. Tap **Update Index** on the phone. New sources start at the
bottom of the priority list, with existing choices and disabled sources preserved.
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
`publish` checks referenced pack sizes against R2 before replacing the live
index. It fails closed if the object listing is incomplete. The Worker
receives only the hash of the read key. Its two authenticated GET routes are
`/v1/index` and `/v1/clips/<pack-hash>/<offset>/<length>`.

In **Settings → Word Audio**, paste the HTTPS Worker origin followed by
`#` and the lowercase hex read key as a single setup code. Treat this code
like a password. Keep the Cloudflare API token on the deployment machine.
Mineki stores the setup code in device-only Keychain after validating the
index. Use **Update Index** after publishing another catalog. Use
**Disconnect** to forget the key and return new cards to desktop sources.
Previously queued cloud requests require a working connection to finish.

## Test without Cloudflare

```sh
python3 -B Tools/CloudAudio/test_pack.py
node --test Tools/CloudAudio/worker.test.mjs
swift test --filter CloudAudioTests
```
