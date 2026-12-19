[Français](../fr/reference.md) · [Contents](README.md)

# Technical reference

This page describes the internals, for anyone who wants to understand, verify or contribute. The `CLAUDE.md` file at the root of the repository holds the development rules (in French, like the code comments).

## The parts

| Path | Role |
|---|---|
| `PhotoRestore/PhotoRestoreApp.swift` | iPhone app: entry point and single screen. |
| `PhotoRestore/Importer.swift` | `Importer` (displayed state) and `Worker` (processes batches, indexes the photo library, writes to it with PhotoKit). |
| `PhotoRestore/Export.swift` | Export to the Mac (an extension of `Worker`) and the `LotMetadata` format. |
| `PhotoRestoreMac/` | Mac app: iPhone detection, running the scripts, reading their output. |
| `restore.sh`, `export.sh` | zsh scripts: they carry the protocol on the Mac side. |

The Mac app **does not reimplement the protocol**. At build time it copies `restore.sh` and `export.sh` into its bundle, then runs them and reads what they print. Changing the text of a line printed by a script therefore means adapting `PhotoRestoreMac/Transfer.swift`.

In the code and the file names, a batch is called a *lot*.

## The transport

Transfer over the cable only for now.

The scripts copy files to and from the iPhone app's `Documents/` folder with:

```sh
xcrun devicectl device copy to|from --device "$DEVICE" \
  --domain-type appDataContainer --domain-identifier "$BUNDLE_ID" \
  --source … --destination …
```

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

The numbers are an example. `metadata` is "appliquées" (applied), "ignorées" (ignored: no full access), or absent when the batch has no `photorestore.json`. Field order is not guaranteed.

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

`status` contains the identifier of the export in progress, or `idle`. When the app is relaunched, it forgets the export and writes `idle`. The script re-reads this file about every 30 seconds while waiting for a batch; if its identifier is no longer there, it sends its request again.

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

When reading, every field is optional: a missing field takes its default value. In principle, you can therefore write this file by hand for any folder; this has only been tried on a small test batch. The app finds a file by its name in `files`, ignoring case.

## Mac side: configuration and state files

### Variables

Read from the environment, or from a `config.local` file placed next to the scripts (ignored by git).

| Variable | Script | Meaning |
|---|---|---|
| `DEVICE` | both | iPhone identifier (`xcrun devicectl list devices`). |
| `BUNDLE_ID` | both | Identifier of the installed PhotoRestore app. |
| `SOURCE` | `restore.sh` | Folder used when no argument is given. |
| `PHOTORESTORE_STATE` | `restore.sh` | Folder where finished batches are recorded. Default: `state/` next to the script. |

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

### Mac app arguments for testing

To check the app without clicking:

```sh
open PhotoRestoreMac.app --args -PRAutoExport <folder> -PRAutoLimit 5
open PhotoRestoreMac.app --args -PRAutoRestore <folder>
```

The action starts as soon as the iPhone and the app are detected. Without `-PRAutoLimit`, the export is a full one.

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
- The protocol is shared: any change touches the iPhone app and the scripts together.
- Duplicate detection must stay strict: when in doubt, import.
- `restore.sh` never changes the source folder; exporting never changes the photo library.
- No private APIs.
- Swift in language mode 5; targets iOS 17 and macOS 14.
- `README.md` and `README.en.md` stay in sync, as do `docs/fr` and `docs/en`.
- The interface, code comments and commit messages are in French.
