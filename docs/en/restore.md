# Restoring to the iPhone

[Français](../fr/restore.md) · [Contents](README.md)

Restoring puts a folder of photos and videos back into the iPhone's photo library, at their original dates. **Nothing is changed or deleted in the source folder.**

Restoring works over Wi-Fi or over the cable, your choice: see [Choosing the link](installation.md#6-choosing-the-link-wi-fi-or-cable).

## Which folders can be restored?

- **A folder produced by PhotoRestore's [export](export.md).** Albums (with their folders) and favorites come back too.
- **Any folder of photos**: a backup extracted from an iPhone (`100APPLE`, `101APPLE`…), photos from another phone, a folder you organized by hand. Photos come back at their dates, without albums or favorites.

The folder is split into **batches**:

- if it contains subfolders, **each subfolder is a batch**;
- otherwise, the folder itself is a single batch.

Put the files directly in the batch folder, not in deeper subfolders.

## What happens to each file

| Files | Result |
|---|---|
| An image and a `.mov` with the same name in the same folder (`IMG_1234.HEIC` + `IMG_1234.MOV`) | A Live Photo. If iOS rejects the pair, both files are imported separately. |
| An image on its own (HEIC, HEIF, JPG, JPEG, PNG, WEBP, GIF, AVIF, TIF, TIFF, DNG) | A photo |
| A video on its own (MOV, MP4, M4V) | A video |
| Any other file (`.AAE`, etc.) | Ignored |

**The date** is the one stored in the file (EXIF for an image, metadata for a video). If the file has none, like a screenshot, the app uses the file's modification date on the Mac. For a folder that comes from a PhotoRestore export, the exact date recorded at export time is put back.

**What is already on the iPhone is not imported a second time**, provided you granted full access to photos. See [Albums, favorites and duplicates](albums-favorites-duplicates.md).

## Before you start

- The PhotoRestore app is [installed](installation.md) on the iPhone.
- The iPhone is **unlocked**, with PhotoRestore **open in the foreground**, plugged into the Mac or on the same Wi-Fi as the Mac. If the app goes to the background or the iPhone locks, the import pauses. This holds for every iPhone: restoring does not continue in the background.
- The iPhone has enough **free space** for the photos you put back.

## Tip: start small

First try with a folder of a few files, one of each kind if you can (photo, Live Photo, video, screenshot). Check in Photos that dates and Live Photos are right. Then send the rest.

## With the Mac app

1. Open **PhotoRestoreMac** and choose the link. Over Wi-Fi, type the code shown on the iPhone and click "Check". Wait for a message that starts with "Ready.".
2. Click **"Restore to the iPhone…"**.
3. Choose the folder, then **"Restore this folder"**.

The window shows the current batch, a progress bar and these counters:

| Counter | Meaning |
|---|---|
| Batches processed / Batches to process | Batches done / batches to do. |
| Batches already done, skipped | Batches finished in an earlier restore (resume). |
| Photos, Live Photos, Videos | What was added to the photo library. |
| Duplicates skipped | What was already on the iPhone. |
| Failures | Files iOS rejected. |
| Files ignored | Files that are neither images nor videos. |

**"Stop"** interrupts the restore; running the same action again on the same folder resumes it.

### The "Reprendre une restauration interrompue" checkbox

It means "resume an interrupted restore" and is checked by default. The Mac app remembers, for each iPhone and each folder, the batches already finished, and does not send them again.

**Uncheck it to send everything again**, for instance if the iPhone has been erased since, or if you want to replay an export to put the albums back. What is already on the iPhone is still skipped as a duplicate.

That memory is stored in `~/Library/Application Support/PhotoRestore/`.

## With the script

```sh
# A whole folder: one batch per subfolder
./restore.sh ~/Photos-iPhone

# Only some folders, each one being a batch
./restore.sh ~/Photos-iPhone/100APPLE ~/Photos-iPhone/101APPLE
```

Over the cable, the script needs `DEVICE` and `BUNDLE_ID`; over Wi-Fi, three environment variables. See [Installation](installation.md#7-if-you-prefer-the-command-line). You can also put `SOURCE="<folder>"` in `config.local`: the script uses it when you give no argument.

For each batch, it prints lines like these (the numbers are an example):

```
[100APPLE] sending 830 files (3,1G)… 15:41:50
[100APPLE] copy finished, import in progress on the iPhone… 15:43:02
[100APPLE] done 15:45:10: {"batch":"100APPLE","total":505,"photos":120,…}
```

That is: sending the files, copy finished and import running on the iPhone, then done. The last line is the batch summary:

| Field | Meaning |
|---|---|
| `total` | Items found in the batch (a Live Photo counts as one). |
| `photos`, `livePhotos`, `videos` | Items added to the photo library. |
| `duplicates` | Items already present, skipped. |
| `skipped` | Files ignored (neither image nor video). |
| `failed` | Names of the files iOS rejected. |
| `brokenLivePairs` | Image + video pairs iOS did not accept as a Live Photo; both files were imported separately. |
| `metadata` | "appliquées" (applied) or "ignorées" (ignored) for a batch that comes from an export; absent otherwise. |
| `favorites`, `albumEntries`, `albumsCreated` | Favorites set, additions to albums, albums created. |

### Resuming with the script

The summary of each finished batch is kept in `state/<batch>.json`, next to the script. Run again, the script skips those batches ("already done, skipped") and resumes at the first unfinished one.

To send a batch again, delete its file in `state/`.

Note that a batch is recognized by its **folder name**. Two different folders with the same name are taken for the same batch. Rename one of them, or delete the matching file in `state/`.

## Files rejected by iOS

A file iOS refuses to import does not stop the restore. It is counted as a failure, recorded in the app's log, and moved to the app's `failed/<batch>/` folder on the iPhone. The original stays untouched on the Mac.

See [Troubleshooting](troubleshooting.md#a-file-failed) to find it and send it again.

## How long does it take?

As an example, a restore of 17,751 files (66 GB) in 16 batches, over the cable, to an iPhone 14, took 57 minutes. Before each batch, the app re-reads the photo library to spot duplicates: 24 seconds for 13,600 items on that same iPhone.

## If something goes wrong

See [Troubleshooting](troubleshooting.md#during-a-restore).
