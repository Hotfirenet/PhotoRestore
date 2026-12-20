# Technical reference

[Français](../fr/reference.md) · [Contents](README.md)

This page describes the internals, for anyone who wants to understand, verify or contribute. The `CLAUDE.md` file at the root of the repository holds the development rules (in French, like the code comments).

## The parts

| Path | Role |
|---|---|
| `PhotoRestore/PhotoRestoreApp.swift` | iPhone app: entry point and single screen. |
| `PhotoRestore/Importer.swift` | `Importer` (displayed state) and `Worker` (processes batches, indexes the photo library, writes to it with PhotoKit). |
| `PhotoRestore/Export.swift` | Export to the Mac (an extension of `Worker`) and the `LotMetadata` format. |
| `PhotoRestore/NetServer.swift` | iPhone app: file server for the Wi-Fi transfer. |
| `Shared/NetTransport.swift` | Shared by both apps: key, connection parameters, message format for Wi-Fi. |
| `PhotoRestoreMac/` | Mac app: iPhone detection, running the scripts, reading their output. |
| `PhotoRestoreMac/NetClient.swift` | Mac app: Wi-Fi client, and the `--copy` mode the scripts use as their copy tool. |
| `Config/` | Info.plist additions for both apps (Bonjour service). |
| `restore.sh`, `export.sh` | zsh scripts: they carry the protocol on the Mac side. |

The Mac app **does not reimplement the protocol**. At build time it copies `restore.sh` and `export.sh` into its bundle, then runs them and reads what they print. Changing the text of a line printed by a script therefore means adapting `PhotoRestoreMac/Transfer.swift`.

In the code and the file names, a batch is called a *lot*.

## The transport

The transport does one thing only: copy files to and from the iPhone app's `Documents/` folder. There are two, interchangeable; the protocol described below is the same in both cases.

### Over the cable

This is the scripts' default:

```sh
xcrun devicectl device copy to|from --device "$DEVICE" \
  --domain-type appDataContainer --domain-identifier "$BUNDLE_ID" \
  --source … --destination …
```

### Over Wi-Fi

With `PHOTORESTORE_TRANSPORT=network`, the scripts call the Mac app's binary instead, with the same arguments:

```sh
"$PHOTORESTORE_COPY" --copy to|from --source … --destination …
"$PHOTORESTORE_COPY" --copy check     # checks the iPhone and the code
"$PHOTORESTORE_COPY" --copy list      # prints the iPhones found on the network
```

The iPhone and the code are passed through the environment (`PHOTORESTORE_PEER`, `PHOTORESTORE_CODE`), so they do not show up in the process list. Exit codes: 0 success, 1 failure, 2 bad arguments, 3 code refused, 4 iPhone not found.

On the iPhone, `NetServer` listens with Network.framework and advertises itself over Bonjour as `_photorestore._tcp`. On a connection, messages follow one another: a header (4 length bytes, big-endian, then JSON), followed by content when the operation carries some.

| Operation | Effect |
|---|---|
| `stat` | Says whether a path exists, and whether it is a folder. |
| `list` | Lists the files of a folder, with their size. |
| `get` | Sends a file. |
| `put` | Receives a file, written under a temporary name and renamed once complete. Refused if fewer than 200 MB would remain free on the iPhone. |
| `mkdir` | Creates a folder. |

Server rules:

- **Confinement.** A path must start with `Documents`; empty components, `.` and `..` are refused, as is any path that would leave the folder once links are resolved.
- **No deletion.** No operation deletes a file; a `put` can only replace the one it writes.
- **Streaming.** Reads and writes go in 1 MB chunks: nothing bigger is kept in memory.

Pairing and encryption:

- On its first launch the iPhone app draws a code, which it then keeps until "New code" is tapped: a 12-character code displayed as "XXXX-XXXX-XXXX" (a 32-symbol alphabet, without `I`, `O`, `0` or `1`), that is 60 bits.
- The code is kept in the iPhone's keychain (readable only while the device is unlocked, no backup or sync), no longer in the app's settings. "New code" draws another one and restarts the service: any Mac using the old one is refused. This is what lets a script find the iPhone again after the app is relaunched; the trade-off is that a lasting code leaves more time to anyone trying to find it.
- The key is derived from the code with PBKDF2-HMAC-SHA256, 200,000 iterations.
- The connection uses TLS 1.2 with a pre-shared key and ephemeral key exchange (`TLS_ECDHE_PSK_WITH_CHACHA20_POLY1305_SHA256`). Each side refuses a connection that negotiated another suite: a recorded connection therefore cannot be decrypted later, even if the code eventually becomes known. Both apps must be on the same version (0.8.0 here): an old one and a new one do not talk to each other, and the Mac shows that the code is refused. With a wrong code the handshake never completes: the client concludes "code refused" when its 10 s timeout expires while the iPhone is visible over Bonjour.
- **Limit.** This is still not a PAKE-style exchange: someone posing as the iPhone on the network gets enough to try codes offline. At 60 bits and 200,000 PBKDF2 iterations per try, that is out of practical reach.
- **Approval on the iPhone.** When a Mac asks for an export, the iPhone shows the alert "Allow the export?" (buttons "Allow" and "Refuse"); the approval holds for one launch of the app, and a refusal lasts until the app is closed and reopened. A restore does not ask for this approval.
- **Bounds.** The iPhone's server refuses to write over a folder, bounds the announced sizes and limits the number of simultaneous connections; the Mac refuses a file whose announced size does not fit on its disk.

### What does not depend on the transport

The whole protocol relies on files dropped into that folder. In each direction, **a signal file goes last** to say the rest is complete, and **a run identifier** (a UUID drawn by the script) keeps a response from being confused with one from an earlier run.

Layout of `Documents/` on the iPhone:

```
Documents/
├── inbox/            batches to import, dropped by the Mac
├── done/             import results (one JSON per batch)
├── failed/           files rejected by iOS, per batch
├── export/
│   ├── request       export request, dropped by the Mac
│   ├── status        identifier of the export in progress, or "idle"
│   └── out/          export batch waiting, with its .ready / .ack files
└── log.txt           log
```

## Restore protocol

1. The script copies the batch folder to `inbox/<lot>/`.
2. It then copies the manifest `inbox/<lot>.ready`. That is the signal: the batch is complete.
3. The app re-reads the photo library (if it has full access), imports the batch while skipping what is already there, writes `done/<lot>.json`, then deletes the batch and its manifest.
4. The script polls `done/<lot>.json` every 10 seconds until it finds its run identifier in it, then stores it in its state folder.

### The `<lot>.ready` manifest

Text, tab-separated fields:

```
#id	<run identifier>
IMG_0001.HEIC	1700000000
IMG_0001.MOV	1700000000
…
```

One line per file placed directly in the batch folder: its name and its modification date, in seconds since 1970. The app uses it as the date for files that carry none.

### The `done/<lot>.json` result

```json
{
  "batch": "100APPLE",
  "runId": "<run identifier>",
  "total": 505,
  "photos": 120,
  "livePhotos": 300,
  "videos": 40,
  "duplicates": 45,
  "skipped": 12,
  "failed": [],
  "brokenLivePairs": [],
  "metadata": "appliquées",
  "favorites": 8,
  "albumEntries": 60,
  "albumsCreated": ["Vacances"]
}
```

The numbers are an example. `metadata` is "appliquées" (applied), "ignorées" (ignored: no full access), in French whatever the language, or absent when the batch has no `photorestore.json`. Field order is not guaranteed.

Files in `done/` stay on the iPhone: that is why the script checks `runId`.

### How the import date is chosen

In order:

1. the date from `photorestore.json`, if the batch has one: it is enforced;
2. otherwise the file's internal date (EXIF `DateTimeOriginal`, `DateTimeDigitized` or the TIFF date for an image; creation date for a video): Photos reads it by itself;
3. otherwise the manifest date: it is enforced.

## Export protocol

1. The script copies `export/request`.
2. The app reads the request, counts what there is to send, then writes the originals of the first batch into `export/out/<lot>/`, with a `photorestore.json`.
3. It writes `export/out/<lot>.ready` last.
4. The script copies the batch to `<destination>/<lot>.partial`, checks the number of files and the size of each, renames the folder to `<lot>`, appends the received identifiers to `done.txt`, then sends `export/out/<lot>.ack`.
5. The app deletes the batch and prepares the next one. Only one batch exists on the iPhone at a time.

The app walks the library by ascending capture date. It does not write to the photo library.

### The `export/request` file

```
#id	<run identifier>
#prefix	export-20260115
#first	1
#limit	0
#max	1073741824
#count	500
#since	1704063600
done	<identifier of an item already received>
done	…
```

| Line | Meaning |
|---|---|
| `#prefix` | Prefix of the batch names. |
| `#first` | Number of the first batch to produce. |
| `#limit` | Maximum number of items to send, 0 for everything. |
| `#max` | Maximum size of a batch, in bytes. |
| `#count` | Maximum number of items per batch. |
| `#since` | Optional: only take items from this instant on (seconds since 1970). |
| `done` | An item the Mac has already received and verified: the app skips it. |

A new request replaces the export in progress: whatever was waiting in `out/` is discarded and will be exported again.

### An export's `<lot>.ready` file

```
#id	<run identifier>
#end	0
#library	13600
#before	0
file	IMG_0001.HEIC	2345678	1700000000
file	IMG_0001.MOV	3456789	1700000000
asset	<item identifier>
failed	<identifier>	IMG_0002.JPG	<reason>
file	photorestore.json	1234	1768000000
```

| Line | Meaning |
|---|---|
| `#end` | 1 for the last batch. |
| `#library` | Number of photos and videos in scope (the whole library, or from `#since` on). |
| `#before` | Among them, those the Mac already had. |
| `#error` | Optional: the app stops the export, with the reason. |
| `file` | A file of the batch: name, size in bytes, capture date. |
| `asset` | An exported item. The script records it in `done.txt` once the batch is verified. |
| `failed` | An item the app could not read: identifier, name, reason. |

### The `<lot>.ack` acknowledgment and the `status` file

`<lot>.ack` contains the run identifier.

`status` contains the identifier of the export in progress, or `idle`. When the app is relaunched, it forgets the export and writes `idle`. The script re-reads this file about every 30 seconds while waiting for a batch; if its identifier is no longer there, it sends its request again. If the iPhone does not answer, it tries again every 5 or 10 seconds with no limit: only copy or verification failures of a batch count in the five attempts.

While the app waits for an acknowledgement, it abandons the ready batch if the Mac gives no sign (acknowledgement or Wi-Fi exchange) for 15 minutes: it deletes `export/out/`, forgets the export and writes `idle`. The script sends its request again when it returns.

### How a batch is built

- A batch closes when it reaches `#count` items or `#max` bytes. Size is checked before each item: an item larger than the cap still goes through.
- Two items with the same stem (name without extension, ignoring case) never share a batch: the second goes to the head of the next batch. This avoids overwriting a file, and wrongly pairing an unrelated photo and video.
- A Live Photo's video is written under its image's stem, so the pair is rebuilt on import.
- Before each item, the app checks that 500 MB remain free. If not, it closes the batch; if the batch is empty, it stops the export with `#error`.
- Resources are written in chunks, never loaded whole. If no data arrives for 120 seconds, the item is dropped and recorded as `failed`.
- Only the original resource is written, not the edited version.

## The `photorestore.json` file

One per exported batch. It describes the items of the batch.

```json
{
  "items" : [
    {
      "albums" : [ "Vacances" ],
      "albumPaths" : [ [ "Voyages", "Vacances" ] ],
      "date" : 1700000000.5,
      "edited" : false,
      "favorite" : true,
      "files" : [ "IMG_0001.HEIC", "IMG_0001.MOV" ],
      "hidden" : false,
      "id" : "<identifier of the item in the original library>",
      "type" : "live"
    }
  ],
  "version" : 1
}
```

| Field | Meaning |
|---|---|
| `version` | Format version: 1. |
| `id` | Identifier of the item in the original photo library. Used to resume an export. |
| `type` | `photo`, `live` or `video`. |
| `files` | The item's files in the batch folder: the image then the video for a Live Photo. |
| `date` | Capture date, in seconds since 1970. May be missing. |
| `favorite`, `hidden` | State of the item. |
| `edited` | True if the item was edited on the iPhone. Only the original is exported. |
| `albums` | Names of the user-created albums that contain the item. |
| `albumPaths` | The same albums with their folders: for each, the folders from outermost to innermost, then the album name. Absent before version 0.8; restore then falls back to `albums`. |

When reading, every field is optional: a missing field takes its default value. In principle, you can therefore write this file by hand for any folder; this has only been tried on a small test batch. The app finds a file by its name in `files`, ignoring case.

## Mac side: configuration and state files

### Variables

Read from the environment, or from a `config.local` file placed next to the scripts (ignored by git). When launched by the Mac app, the scripts do not load `config.local`. They also validate what they receive from the iPhone (sizes, dates, numeric totals, file names without a path) and the batch prefix.

| Variable | Script | Meaning |
|---|---|---|
| `DEVICE` | both | iPhone identifier (`xcrun devicectl list devices`). Cable only. |
| `BUNDLE_ID` | both | Identifier of the installed PhotoRestore app. Cable only. |
| `PHOTORESTORE_TRANSPORT` | both | `network` to go over Wi-Fi. Absent or any other value: the cable. |
| `PHOTORESTORE_COPY` | both | Wi-Fi: path of the Mac app's binary (`…/PhotoRestoreMac.app/Contents/MacOS/PhotoRestoreMac`). |
| `PHOTORESTORE_CODE` | both | Wi-Fi: code shown by PhotoRestore on the iPhone. |
| `PHOTORESTORE_PEER` | both | Wi-Fi: name of the iPhone on the network. Optional if there is only one. |
| `SOURCE` | `restore.sh` | Folder used when no argument is given. |
| `PHOTORESTORE_STATE` | `restore.sh` | Folder where finished batches are recorded. Default: `state/` next to the script. |
| `PHOTORESTORE_LANG` | both | Language of the messages: `fr` or `en`. Defaults to the terminal's (`LC_ALL`, `LC_MESSAGES`, `LANG`), otherwise the Mac's; anything that is not French gives English. |
| `PHOTORESTORE_MACHINE` | both | Non-empty: the script also prints `@pr` lines (see below). Set by the Mac app. |

### State files of a restore

| File | Meaning |
|---|---|
| `state/<lot>.json` | Summary of a finished batch. Its presence makes the script skip the batch. |
| `state/<lot>.ready` | Manifest being sent, deleted at the end of the batch. |

The Mac app passes its own `PHOTORESTORE_STATE`: a folder under `~/Library/Application Support/PhotoRestore/state/`, specific to the iPhone + source folder pair. When the "Reprendre une restauration interrompue" box is unchecked, it uses a fresh folder.

### State files of an export

In `<destination>/.photorestore/`:

| File | Meaning |
|---|---|
| `done.txt` | One identifier per line: the items received and verified. |
| `failed.txt` | Failures of the last export: identifier, name, reason. Emptied on every run. |
| `prefix` | Batch prefix, set at the first export to this folder (`export-YYYYMMDD`). |
| `request`, `<lot>.ready`, `ack`, `status` | Working files, deleted as the export goes. |

A `<lot>.partial` folder is a batch being copied, not yet verified. The script discards leftover ones at startup.

### `@pr` machine lines

With `PHOTORESTORE_MACHINE` non-empty, the scripts print, on top of their messages, lines that start with `@pr`, followed by an event and its fields, separated by tabs. They do not depend on the language: the Mac app reads only these to follow progress, and copies the translated messages as they are into its log.

| Script | Event and fields | Meaning |
|---|---|---|
| both | `link-error` code | Wi-Fi link refused before starting; the field is the copy tool's exit code (3: code refused, 4: iPhone not found). |
| `export.sh` | `retry-in` seconds | Printed before each wait: feeds "Next connection attempt in x s". |
| `export.sh` | `unreachable` [batch] | Cannot reach the iPhone, the script retries. |
| `export.sh` | `app-restarted` batch | The iPhone app was relaunched, the request is sent again. |
| `export.sh` | `total` library already-received | Number of items to export, and number already received. |
| `export.sh` | `copy-retry` batch | Copy of a batch failed or incomplete, trying again. |
| `export.sh` | `lot-lost` batch | Batch given up after five attempts. |
| `export.sh` | `lot-received` batch items files failures | Batch received and verified. |
| `export.sh` | `stopped-by-app` reason | The iPhone app stopped the export. |
| `export.sh` | `failures` count | Total failures, at the end of the export. |
| `restore.sh` | `lot-skipped` batch | Batch already done, skipped. |
| `restore.sh` | `lot-start` batch files size | A batch is being sent. |
| `restore.sh` | `lot-copied` batch | Copy finished, import in progress on the iPhone. |
| `restore.sh` | `lot-done` batch JSON | Batch done; the last field is the summary, on one line. |
| `restore.sh` | `lot-error` batch `missing-folder` or `copy-failed` | Folder not found, or copy failed. |

If these lines change, `PhotoRestoreMac/Transfer.swift` must change with them.

### Mac app arguments for testing

These arguments (`-PRAuto…`, `-PRReplay`, `-PRFixedCode`, `-PRAbandonSeconds`, and `-PRAutoAllowExport 1` on the iPhone side, which accepts the export alert) only exist in development builds (Debug configuration).

To check the app without clicking:

```sh
open PhotoRestoreMac.app --args -PRAutoExport <folder> -PRAutoLimit 5
open PhotoRestoreMac.app --args -PRAutoRestore <folder>
```

The action starts as soon as the iPhone and the app are detected. Without `-PRAutoLimit`, the export is a full one.

For Wi-Fi, add `-PRAutoLink wifi -PRAutoCode <code>` (`-PRAutoLink cable` for the cable; the chosen link is remembered as the default). On the iPhone side, launching the app with `-PRFixedCode <code>` (in the `XXXX-XXXX-XXXX` form) forces the code for that launch, without touching the stored one.

To check the display without an iPhone, `-PRReplay <file>` (with `-PRReplayKind export` or `restore`) replays in the window a script output saved to a file with `PHOTORESTORE_MACHINE=1`. Add `-AppleLanguages "(en)"` or `"(fr)"` to choose the app's language.

## Building and checking

Without signing or a device, to check that the code compiles:

```sh
xcodebuild -project PhotoRestore.xcodeproj -scheme PhotoRestore -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build

xcodebuild -project PhotoRestoreMac.xcodeproj -scheme PhotoRestoreMac -configuration Debug \
  -derivedDataPath build build
```

Every push to the repository runs these builds automatically (GitHub Actions).

There are no automated tests. A change is validated on a real iPhone, with small batches:

- **Restore**: a few files of each kind; check dates and Live Photos in Photos; send the same batch again, everything must be skipped as a duplicate.
- **Export**: `./export.sh --limit 20 <temporary folder>`; run it again to check resuming; restore that folder, everything must be skipped as a duplicate.

## Rules for contributors

- **The repository is public**: never put a device identifier, an Apple team identifier, an email address or a personal path in tracked files.
- The protocol is shared: any change touches the iPhone app and the scripts together. The Wi-Fi transport (`Shared/NetTransport.swift`) is common to both apps.
- Duplicate detection must stay strict: when in doubt, import.
- `restore.sh` never changes the source folder; exporting never changes the photo library.
- No private APIs.
- Swift in language mode 5; targets iOS 17 and macOS 14.
- `README.md` and `README.en.md` stay in sync, as do `docs/fr` and `docs/en`.
- Code comments and commit messages are in French. Interface texts are written in English in the code and translated to French in the string catalogs (`Localizable.xcstrings`, `InfoPlist.xcstrings`); script messages live in two tables, French and English, at the top of each script. Any new text needs both languages.
