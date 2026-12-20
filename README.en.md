<p align="center">
  <img src="assets/banner.svg" alt="PhotoRestore" width="100%">
</p>

<p align="center">
  <a href="https://github.com/Hotfirenet/PhotoRestore/actions/workflows/build.yml"><img src="https://github.com/Hotfirenet/PhotoRestore/actions/workflows/build.yml/badge.svg" alt="Build"></a>
  <img src="https://img.shields.io/badge/iOS-17%2B-009EE0" alt="iOS 17+">
  <img src="https://img.shields.io/badge/Swift-5-007AAD" alt="Swift 5">
  <img src="https://img.shields.io/badge/macOS-Xcode-1D4D60" alt="macOS, Xcode">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2EA44F" alt="MIT license"></a>
</p>

<p align="center"><a href="README.md">Français</a> · <b>English</b></p>

<p align="center">
  📖 <b><a href="https://hotfirenet.github.io/PhotoRestore/en/">Full documentation</a></b>
  · <a href="https://hotfirenet.github.io/PhotoRestore/en/troubleshooting.html">Troubleshooting</a>
  · <a href="https://hotfirenet.github.io/PhotoRestore/en/help.html">Getting help</a>
</p>

# PhotoRestore

Put photos and videos backed up on a Mac or an external drive back into an iPhone's photo library, **over Wi-Fi or the cable, without iCloud and without paid software**.

Unlike Finder sync, the photos land in the real camera roll:

- at their original date;
- with **Live Photos rebuilt** (`IMG_1234.HEIC` + `IMG_1234.MOV` become a single Live Photo again);
- deletable and editable on the iPhone as usual;
- **without duplicates**: whatever is already in the photo library is skipped.

And the other way round, it can also **get the photos out of the iPhone** onto the Mac, with their **albums** and **favorites**: see [Exporting from the iPhone](#exporting-from-the-iphone).

## How it works

iOS does not let a computer write into the photo library. This project works around that with two pieces:

1. **A tiny iOS app** (`PhotoRestore/`) that watches its `Documents/inbox` folder and saves whatever it finds there to the photo library through the official PhotoKit API. It asks for full access to your photos so it can spot the ones that are already there; permission to *add* photos is enough to import, without duplicate detection.
2. **A Mac-side script** (`restore.sh`) that sends the files into the app's folder, over the cable with `xcrun devicectl` or over Wi-Fi (see [Wi-Fi or cable](#wi-fi-or-cable)), one folder at a time, and waits for the app to finish before sending the next one.

Sending in batches means you don't need twice the space on the iPhone: each file is moved into the photo library and disappears from the app's folder.

## Requirements

- A Mac with **Xcode** (tested with Xcode 27.3).
- An **Apple Account** added to Xcode (Settings > Apple Accounts). A free account is enough; the app then expires after 7 days, which is plenty of time.
- An iPhone connected by cable to install the app, with **Developer Mode** turned on (Settings > Privacy & Security > Developer Mode). Tested on an iPhone 14 running iOS 27.2. The photos can then be transferred over the cable or over Wi-Fi.
- Enough free space on the iPhone for the photos you are restoring.

## Installing the app

1. Get the iPhone's identifier:

   ```sh
   xcrun devicectl list devices
   ```

2. Open `PhotoRestore.xcodeproj` in Xcode once, then get your signing team identifier (`teamID`):

   ```sh
   defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier
   ```

3. Pick a **unique** app identifier (for example `com.yourname.photorestore`), then build and install with the iPhone unlocked:

   ```sh
   DEVICE="<iPhone identifier>"
   TEAM="<teamID>"
   BUNDLE_ID="<unique app identifier>"

   xcodebuild -project PhotoRestore.xcodeproj -scheme PhotoRestore -configuration Debug \
     -destination "id=$DEVICE" -derivedDataPath build -allowProvisioningUpdates \
     DEVELOPMENT_TEAM="$TEAM" PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" build

   xcrun devicectl device install app --device "$DEVICE" \
     build/Build/Products/Debug-iphoneos/PhotoRestore.app
   ```

4. On the iPhone: Settings > General > **VPN & Device Management** > trust your developer certificate.
5. Open **PhotoRestore** and allow **full access** to your photos (see [Duplicate detection](#duplicate-detection)). The app shows "Waiting for the Mac (import or export)…". The apps and the scripts follow the system language: French on a device set to French, English otherwise.

## Mac app (no command line)

The repository also contains a small macOS app, `PhotoRestoreMac`, which runs the two scripts for you: an "Export from the iPhone…" button, a "Restore to the iPhone…" button, a folder picker, progress and a summary. It does nothing more than the scripts, which it bundles and runs as they are.

It does not replace everything: **the iPhone app is still installed with Xcode**, as described above, and the Mac app is built with Xcode too. The transfer itself, however, can do without Xcode: see [Wi-Fi or cable](#wi-fi-or-cable).

To build it (macOS 14 or later):

```sh
xcodebuild -project PhotoRestoreMac.xcodeproj -scheme PhotoRestoreMac -configuration Release \
  -derivedDataPath build build
open build/Build/Products/Release/PhotoRestoreMac.app
```

Or open `PhotoRestoreMac.xcodeproj` in Xcode and click ▶. The app is signed locally, for your Mac only.

Both apps show their version at the bottom of the screen ("v0.8.0 (1)"): it is the same on both sides, and matches the repository's git tag (`v0.8.0`).

With the "Cable (with Xcode)" link, it lists the connected iPhones and finds the identifier of the PhotoRestore app installed on them by itself (the field stays editable). No `config.local` is needed. During a transfer, the Mac does not go to sleep; "Stop" interrupts the transfer, and running the same action again on the same folder resumes it.

For a restore, the app remembers finished batches per iPhone and per folder, in `~/Library/Application Support/PhotoRestore/`. Untick "Resume an interrupted restore (do not send again the batches already done)" to send everything again: whatever is already on the iPhone is still skipped as a duplicate.

## Wi-Fi or cable

Files travel between the Mac and the iPhone in one of two ways, chosen in the Mac app ("Link"):

- **Wi-Fi**: the two apps talk to each other directly on the local network. Neither Xcode nor `devicectl` takes part in the transfer, and there is no device identifier to provide.
- **Cable**: through `xcrun devicectl`, the tool that ships with Xcode. This is the original mode, and the scripts' default.

For Wi-Fi:

1. Put the Mac and the iPhone on the same network, and open PhotoRestore on the iPhone. On first launch, iOS asks for **local network** access: allow it (macOS may ask too, for the Mac app).
2. The iPhone shows an **12-character code** in three groups, such as `ABCD-2345-EFGH`. The iPhone keeps this code from one launch to the next, in its keychain; the "New code" button draws another one.
3. In the Mac app, pick the iPhone, type the code, click "Check", then export or restore as usual. The code is formatted as you type: capital letters, and a dash added by itself after each group of 4 characters. You can type it with or without the dash. If the iPhone disappears and comes back (app relaunched, Wi-Fi dropped), the Mac app re-checks the already accepted code by itself.

The iPhone must stay unlocked, with PhotoRestore in the foreground: iOS cuts the network of an app that goes to the background. This is the rule for a restore and for iPhones older than iOS 26; for an export, see [Exporting from the iPhone](#exporting-from-the-iphone).

**Resuming.** The iPhone keeps its code from one launch to the next: if the iPhone app is relaunched in the middle of a transfer, the Mac finds it again and resumes by itself. Measured once: relaunch in the middle of a 60-item export, automatic resume about 30 seconds later, 60 items received, none twice. The trade-off is that a lasting code protects a little less than a throwaway one: the "New code" button draws another one, after a confirmation, and the Mac is then refused until the new one is typed.

**Security.** The iPhone app only opens its service to someone who knows the code: the connection is encrypted (TLS 1.2 with a pre-shared key derived from the code, with ephemeral key exchange), and without the right code no operation is possible. A recorded connection cannot be decrypted later, even if the code eventually becomes known. For an export, the iPhone also asks for your approval (the "Allow the export?" alert), once per launch of the app; after the iPhone app is relaunched during an export, the export only resumes once the alert is accepted. The service only gives access to the app's working folder (the batches in transit), never directly to the photo library. This is not as strong a pairing as AirDrop's: someone posing as the iPhone on your network could get enough to try codes offline, but with 60 bits and a deliberately slow key derivation (200,000 iterations per try), that is out of practical reach. Both apps must be on the same version (0.8.0 here): an old one and a new one do not talk to each other. After the update, the iPhone draws a new code to type once on the Mac. Use it on a network you trust, not on public Wi-Fi.

**Speed.** On a 300 MB file, between an iPhone 14 and a MacBook Pro on the same Wi-Fi network: about 17 s over Wi-Fi (close to 17 MB/s) versus about 8 s over the cable (close to 37 MB/s), in both directions. Only one setup was measured; Wi-Fi depends a lot on the network.

The scripts can use Wi-Fi too, with the built Mac app as the copy tool:

```sh
export PHOTORESTORE_TRANSPORT=network
export PHOTORESTORE_COPY=build/Build/Products/Release/PhotoRestoreMac.app/Contents/MacOS/PhotoRestoreMac
export PHOTORESTORE_CODE=ABCD-2345-EFGH        # the code shown on the iPhone
./export.sh --limit 20 ~/Pictures/trial
```

`PHOTORESTORE_PEER` gives the iPhone's name when there are several (`$PHOTORESTORE_COPY --copy list` prints them). `DEVICE` and `BUNDLE_ID` are then unused. Without these variables, the scripts use the cable as before.

## Restoring

Create a `config.local` file next to the script (it is ignored by git):

```sh
DEVICE="<iPhone identifier>"
BUNDLE_ID="<unique app identifier>"
```

Then run the script, keeping the app **open in the foreground** and the iPhone unlocked:

```sh
# A full backup: one batch per subfolder (100APPLE, 101APPLE…)
./restore.sh "/Volumes/MyDrive/iPhone Photos"

# Or only some folders
./restore.sh /path/to/100APPLE /path/to/101APPLE
```

Tip: start with a small folder of a few photos, and check in Photos that dates and Live Photos are right before sending the rest.

The script prints a summary for each batch (photos, Live Photos, videos, skipped duplicates, failures) and keeps it in `state/<batch>.json`. It can be run again after an interruption: finished batches are skipped. **Nothing is modified or deleted in the source folder.**

## Exporting from the iPhone

The other direction exists too: `export.sh` pulls the originals of the photo library onto the Mac, with no Finder backup and no iCloud. The same app does the work, and it needs **full access** to the photos.

```sh
./export.sh /Volumes/MyDrive/iPhoneExport

# To try it on a few items first
./export.sh --limit 50 /Volumes/MyDrive/iPhoneExport

# Only what was taken from a given date on
./export.sh --since 2024-01-01 /Volumes/MyDrive/iPhoneExport
```

The app walks the photo library from the oldest item to the newest and drops the original files in batches into its folder; the script copies each batch, checks the number of files and the size of each one, then acknowledges it: the app then deletes the batch from the iPhone and prepares the next one. There is only ever one batch in transit, of at most 1 GB or 500 items by default (`--lot-size` in MB, `--lot-count`), and the app keeps 500 MB free on the iPhone.

The resulting folder holds one subfolder per batch (`export-YYYYMMDD-0001`, `-0002`…), and **can be restored as is with `restore.sh`**. Each batch carries a `photorestore.json` file describing its items: files, capture date, **favorite**, hidden, and the user's **albums**, with their album folders (`albumPaths` field). When restoring, the app uses it to put back the exact date, favorites, the hidden state and albums (an album of the same name is reused, otherwise it is created; folders with the same name are reused, the others are created again, and the album is looked up in its folder). An export made before version 0.8 has no such field: its albums come back at the top level. An item that is already there is not imported again, but it is still filed into its albums and marked as favorite: so you can replay an export onto an iPhone that was already restored to get the albums back. Nothing is ever removed from an album or from favorites.

What is in place for large photo libraries:

- **Nothing is loaded into memory.** Files are written as a stream, and the app only keeps identifiers.
- **Resuming.** The list of what was received and checked is kept in `<destination>/.photorestore/done.txt`. After an interruption (cable, app closed, Mac asleep), running the same command again resumes at the first unconfirmed batch. If the app is relaunched while the script is waiting, the script notices and sends its request again.
- **A missing iPhone does not stop the export.** If the iPhone disappears, even with the app closed while a batch is being copied, the script tries again every 10 s, with no time limit, and resumes by itself when the iPhone is back; the Mac app shows "Next connection attempt in x s". Only real copy or verification failures are limited to five tries.
- **Background (iOS 26 and later).** When you tap "Allow" on the export alert, the app asks iOS for a continued task (`BGContinuedProcessingTask`). If iOS grants it, the export can continue when you switch apps or lock the screen, and iOS shows its progress ("Export to the Mac", "x / y received by the Mac"). iOS can refuse or interrupt it at any time: the export then pauses with the app and resumes when it comes back on screen, where the app asks for the task again. Before iOS 26, nothing changes. Checked on one iPhone over Wi-Fi with the screen locked; if in doubt, keep the app in the foreground. What iOS decides is written in `log.txt` ("Arrière-plan :" lines). Restoring stays in the foreground.
- **Abandoned batch.** If the Mac gives no sign for 15 minutes, the iPhone deletes the ready batch to free the space; the export resumes when the Mac is back.
- **An unreadable item stops nothing.** It is recorded in `<destination>/.photorestore/failed.txt` and in the app's log, and will be retried on the next run.
- **Originals left in iCloud** ("Optimize iPhone Storage"): the app downloads them. If nothing arrives for 2 minutes, the item is recorded as failed and the export goes on.
- **Summary.** At the end, the script prints the number of items in the photo library, received, already received and failed, and says whether the count adds up. During the export, "Items received" on the Mac and "Received by the Mac" on the iPhone show the same number, earlier exports included; "Prepared on the iPhone" is one batch ahead.

What is not exported: edits made on the iPhone (the original is what gets sent, and `photorestore.json` flags edited items), shared albums, empty albums and empty album folders. Folders that contain albums are kept. Hidden photos are exported only if the "Hidden" album is not locked with Face ID (Settings > Apps > Photos): when it is locked, iOS hides them from the app.

## What the app does with each file

| Files | Result |
|---|---|
| Image + `.mov` with the same name in the same folder | One Live Photo. If iOS rejects the pair, both files are imported separately. |
| Image alone (HEIC, JPG, PNG, WEBP, GIF, AVIF, TIFF, DNG) | One photo |
| Video alone (MOV, MP4, M4V) | One video |
| Other files (`.AAE`, etc.) | Skipped |

The date is the one stored in the file (EXIF or video metadata). For files without one, such as screenshots, the app uses the modification date of the original file, passed along by the script.

Files that iOS refuses to import are moved to the app's `Documents/failed/` folder, and a log is kept in `Documents/log.txt`. Both are visible in the Files app on the iPhone (On My iPhone > PhotoRestore).

## Duplicate detection

Before each batch, the app re-reads the list of items in the photo library ("Analyzing the photo library…", 24 seconds for 13,600 items on an iPhone 14). A file that is already there is not imported: it is removed from the app's folder, recorded in `log.txt` ("Doublon sauté") and counted in the `duplicates` field of the summary. So you can re-run an interrupted batch, or restore onto an iPhone that already holds some of the photos.

A file is considered already present only if **everything** matches an item in the photo library:

- the original file name, extension included (for a Live Photo, both the image's and the video's);
- the capture date, to the second. A photo's EXIF does not always say which time zone its time is in, so the app accepts a difference that is a possible UTC offset (an exact multiple of 15 minutes, 14 hours at most), and nothing else;
- the pixel dimensions for an image, the duration for a video, unless the item was edited on the iPhone.

One exception: for some images, those received through a messaging app for instance, Photos does not store the file name but a technical identifier (`34869bea-….jpg`). The app then recognizes them by their exact date and their dimensions, only among items named that way.

The name alone is not enough, because iPhone `IMG_1234` counters wrap around and overlap from one device to another. When in doubt, the app imports: a duplicate is better than a missing photo.

This detection requires the app to *read* the photo library, hence the request for **full access** on first launch. The app only reads names, dates and dimensions; nothing leaves the iPhone. If full access is denied or limited to a selection, the app needs at least "Add Photos Only" (Settings > PhotoRestore > Photos): it then imports everything without comparing, without putting albums or favorites back, and says so on screen.

## Limitations

- Duplicate detection is strict on purpose: a photo that is already present but was renamed, re-dated or re-saved in another format or size is added a second time. The "Duplicates" album in Photos can merge them afterwards. Items in "Recently Deleted" do not count as present.
- Edits made on the original iPhone (`.AAE` files) are not reapplied; the version present in the backup is imported.
- Albums and favorites are only put back if the folder comes from `export.sh` (`photorestore.json` files) and the app has full access to the photos. A backup made another way does not contain them.
- Restoring pauses if the app goes to the background or the iPhone locks (for an export, see above). The app prevents auto-lock while it is in the foreground.
- A batch is a folder that directly contains the files. Files placed in subfolders of a batch are copied and imported too, but the script does not pass on their modification date: those without an internal date (screenshots, for instance) then have no fallback date.

## License

MIT, see [LICENSE](LICENSE).
