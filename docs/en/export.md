# Exporting from the iPhone

[Français](../fr/export.md) · [Contents](README.md)

Exporting copies the **original files** of the photo library to the Mac, with their albums and favorites. It never changes the iPhone's photo library.

Exporting works over Wi-Fi or over the cable, your choice: see [Choosing the link](installation.md#6-choosing-the-link-wi-fi-or-cable).

## Before you start

- The PhotoRestore app is [installed](installation.md) on the iPhone, with **full access** to photos. Without it, exporting is not possible.
- The iPhone is **unlocked**, with PhotoRestore **open in the foreground**, plugged into the Mac or on the same Wi-Fi as the Mac. The app keeps the iPhone awake as long as it is on screen. This is the safe choice; on iOS 26 and later, the export can also continue in the background (see [Using the iPhone during an export](#using-the-iphone-during-an-export)).
- The destination has enough room for the whole library.
- At least **500 MB are free on the iPhone**: the app prepares each batch there before the Mac fetches it.

## With the Mac app

1. Open **PhotoRestoreMac** and choose the link. Over Wi-Fi, type the code shown on the iPhone and click "Check". Wait for a message that starts with "Ready.".
2. Click **"Export from the iPhone…"**. Over Wi-Fi as over the cable, the iPhone then shows the alert "Allow the export?": tap **"Allow"**. You only need to do it once per launch of the iPhone app. If you tap "Refuse", the export stays refused until you close and reopen the iPhone app.
3. Choose the destination folder (you can create one), then **"Export here"**.

During the export, the window shows the current state, a progress bar and these counters:

| Counter | Meaning |
|---|---|
| Items received | Photos and videos received and verified, earlier exports included. This is the number the iPhone shows as “Received by the Mac”. |
| Of which during this export | The share received since the last start (shown when resuming). |
| Items to export in total | Size of the photo library. |
| Failures | Items the iPhone could not read. |

If the iPhone stops answering, the window shows "Next connection attempt in x s". On the iPhone, under the bar, "Prepared on the iPhone: x / y" is always one batch ahead of "Received by the Mac". After the iPhone app is relaunched, its counters restart from zero for a few seconds, until the Mac sends its request again.

"Detailed log" shows what the script prints. **"Stop"** stops the export cleanly; running the same action again on the same folder resumes it. The Mac does not go to sleep during a transfer.

The Mac app exports the whole library with the default settings. For a trial on a few items, a start date or another batch size, use the script.

## With the script

```sh
# The whole library
./export.sh ~/Photos-iPhone

# A trial on 50 items
./export.sh --limit 50 ~/Photos-iPhone

# Only what was taken from a given date on
./export.sh --since 2024-01-01 ~/Photos-iPhone
```

Over the cable, the script needs `DEVICE` and `BUNDLE_ID`; over Wi-Fi, three environment variables. See [Installation](installation.md#7-if-you-prefer-the-command-line).

### Options

| Option | Effect | Default |
|---|---|---|
| `--limit N` | Exports only the next N items. Run again, the script takes the N after those. | Everything |
| `--since YYYY-MM-DD` | Only items taken from that date on. | Everything |
| `--lot-size MB` | Maximum size of a batch, in MB. | 1024 |
| `--lot-count N` | Maximum number of items per batch. | 500 |
| `-h`, `--help` | Prints the help. | |

A batch ends as soon as either limit is reached. Size is checked before each item: a video larger than the limit still goes through, alone or at the end of a batch.

### Tip: start small

Run `--limit 50` to a trial folder first and look at the result in Finder. Then run the full export.

## How an export proceeds

1. The Mac sends its request to the app.
2. The app walks the library **from the oldest item to the newest** and prepares a batch in its folder.
3. The Mac copies the batch, checks the **number of files** and the **size of each one**, then acknowledges it.
4. The app deletes the batch from the iPhone and prepares the next one.

There is never more than one batch in transit on the iPhone.

Exported: photos, videos, Live Photos, bursts, and hidden items if the "Hidden" album is not locked (see below). Not exported: items in "Recently Deleted" and the contents of shared albums.

**Hidden photos: a setting to check before exporting.** While the "Hidden" album is locked with Face ID, Touch ID or the passcode, iOS hides these photos entirely from other apps: the export does not contain them, with no error message, and PhotoRestore cannot detect it. To export them, turn off "Use Face ID" in Settings > Apps > Photos (under "Albums" on recent iOS versions; Settings > Photos on older ones), relaunch the app and the export, then turn the setting back on. An export already made is completed by running it again to the same folder: only the missing photos are copied, recorded as hidden.

## What the resulting folder contains

```
Photos-iPhone/
├── export-20260115-0001/
│   ├── IMG_0001.HEIC
│   ├── IMG_0001.MOV          ← the video of Live Photo IMG_0001
│   ├── IMG_0002.JPG
│   ├── IMG_0003.MP4
│   └── photorestore.json     ← dates, favorites, albums for this batch
├── export-20260115-0002/
│   └── …
└── .photorestore/            ← export bookkeeping (hidden folder)
```

- One subfolder per batch. The date in the name is that of the first export to this folder.
- Files keep their **original name** and get their **capture date** as modification date.
- Two items with the same name are never put in the same batch: the second goes into the next one. Nothing is renamed or overwritten.
- `photorestore.json` describes each item of the batch. It is used when restoring; see the [reference](reference.md#the-photorestorejson-file).

This folder **can be restored as is**: see [Restoring](restore.md).

## Using the iPhone during an export

When you tap "Allow" in the "Allow the export?" alert, the app asks iOS to keep the export going off screen. This only applies to the export, and only on iOS 26 and later.

- If iOS accepts, the export can continue when you switch apps or lock the screen. iOS then shows its progress: "Export to the Mac", then "x / y received by the Mac".
- iOS can refuse the task, or stop it at any time. The export then pauses with the app, and resumes when you bring the app back on screen: the app asks for the task again at that point.
- Before iOS 26, nothing changes: PhotoRestore has to stay in the foreground.

If in doubt, keep PhotoRestore in the foreground, with the iPhone unlocked. Restoring always needs the app in the foreground.

This feature was checked on one iPhone over Wi-Fi, screen locked, for the end of a 13,000-item export; it was not checked on every model, nor over the cable. The app writes what iOS decides in `log.txt`, on lines that start with "Arrière-plan :" (see [the log](troubleshooting.md#reading-the-iphone-apps-log)).

## Resuming after an interruption

Cable unplugged, app closed, Mac shut down, "Stop": nothing is lost. Resuming works the same over Wi-Fi, but Wi-Fi dropping in the middle of a transfer has not been tried.

**Run the same command, or the same action, to the same folder again.** The export resumes at the first unconfirmed batch, without asking again for what was already received and verified. The list of what has been received is kept in `.photorestore/done.txt`.

If the iPhone app is relaunched while the Mac is waiting, the script notices (within about 30 seconds) and sends its request again. Over Wi-Fi this works because the iPhone keeps its code from one launch to the next. **However, the export only resumes once the "Allow the export?" alert has been accepted on the iPhone**: the approval only holds for one launch of the app. Measured once: app relaunched in the middle of a 60-item export, automatic resume about 30 seconds later, 60 items received, none twice. If you tapped "New code" in the meantime, type the new code and run the export again.

If the iPhone disappears (app closed, Wi-Fi off, cable unplugged), the Mac waits for it **with no time limit**, even if the iPhone app is closed while a batch is being copied. It tries again every 10 seconds (5 seconds while waiting for a batch) and shows "Next connection attempt in x s". When the iPhone comes back, the export resumes by itself and the batch in progress is requested again. Only real copy or verification failures (iPhone reachable, batch incomplete) are limited to five attempts: the export then stops, losing nothing. For all this, the Mac app (or the script) must stay open.

On the iPhone side, if the Mac gives no sign for 15 minutes, the app deletes the batch it was keeping ready to free the space, and shows that the export is paused. When the Mac comes back, it requests the batch again.

Over Wi-Fi, if the iPhone disappears and comes back, the Mac app checks the already accepted code again by itself and goes back to "Ready": there is no need to type it again or to click "Check".

Do not delete the `.photorestore` folder or rename the batches until the export is finished.

## The summary

At the end, the script prints a summary like this one (the numbers are an example):

```
Export finished.
  iPhone photo library      : 13600 items
  Received during this run  : 13600
  Already received before   : 0
  Failures                  : 0
  Count checks out: 13600 + 0 + 0 = 13600.
```

- **"Count checks out"**: received + previously received + failures equals the size of the library. This line only appears for an export without `--limit`.
- **"WARNING: … does not make …"**: the count does not add up. Run the script again to complete it.
- **Failures**: the details (identifier, name, reason) are in `.photorestore/failed.txt`. Failed items are retried on the next run.

An unreadable item never stops the export: it is recorded, and the export carries on.

## Originals still in iCloud

If "Optimize iPhone Storage" is on, some originals are no longer on the iPhone. The app then asks iOS to download them from your iCloud. If no data arrives for 2 minutes, the item is recorded as a failure and the export carries on.

This case has not been tested in real conditions. If it applies to you, keep the iPhone connected to the Internet during the export, and check the failures at the end.

## What is not exported

- **Edits** made on the iPhone. The original is exported; `photorestore.json` flags the item as edited.
- **Shared albums**, **empty albums** and **empty album folders**.

## If something goes wrong

See [Troubleshooting](troubleshooting.md#during-an-export).
