<p align="center">
  <img src="assets/banner.svg" alt="PhotoRestore" width="100%">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-17%2B-5B5BF0" alt="iOS 17+">
  <img src="https://img.shields.io/badge/Swift-5-E0489B" alt="Swift 5">
  <img src="https://img.shields.io/badge/macOS-Xcode-8E52C8" alt="macOS, Xcode">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2EA44F" alt="MIT license"></a>
</p>

<p align="center"><a href="README.md">Français</a> · <b>English</b></p>

# PhotoRestore

Put photos and videos backed up on a Mac or an external drive back into an iPhone's photo library, **over the cable, without iCloud and without paid software**.

Unlike Finder sync, the photos land in the real camera roll:

- at their original date;
- with **Live Photos rebuilt** (`IMG_1234.HEIC` + `IMG_1234.MOV` become a single Live Photo again);
- deletable and editable on the iPhone as usual.

## How it works

iOS does not let a computer write into the photo library. This project works around that with two pieces:

1. **A tiny iOS app** (`PhotoRestore/`) that watches its `Documents/inbox` folder and saves whatever it finds there to the photo library through the official PhotoKit API. It only asks for permission to *add* photos, not to read yours.
2. **A Mac-side script** (`restore.sh`) that sends the files into the app's folder with `xcrun devicectl`, one folder at a time, and waits for the app to finish before sending the next one.

Sending in batches means you don't need twice the space on the iPhone: each file is moved into the photo library and disappears from the app's folder.

## Requirements

- A Mac with **Xcode** (tested with Xcode 27.3).
- An **Apple Account** added to Xcode (Settings > Apple Accounts). A free account is enough; the app then expires after 7 days, which is plenty of time.
- An iPhone connected by cable, with **Developer Mode** turned on (Settings > Privacy & Security > Developer Mode). Tested on an iPhone 14 running iOS 27.2.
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
5. Open **PhotoRestore** and allow it to add photos. The app shows "En attente d'un lot envoyé depuis le Mac…" (waiting for a batch from the Mac). The app's interface is in French.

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

The script prints a summary for each batch (photos, Live Photos, videos, failures) and keeps it in `state/<batch>.json`. It can be run again after an interruption: finished batches are skipped. **Nothing is modified or deleted in the source folder.**

## What the app does with each file

| Files | Result |
|---|---|
| Image + `.mov` with the same name in the same folder | One Live Photo. If iOS rejects the pair, both files are imported separately. |
| Image alone (HEIC, JPG, PNG, WEBP, GIF, AVIF, TIFF, DNG) | One photo |
| Video alone (MOV, MP4, M4V) | One video |
| Other files (`.AAE`, etc.) | Skipped |

The date is the one stored in the file (EXIF or video metadata). For files without one, such as screenshots, the app uses the modification date of the original file, passed along by the script.

Files that iOS refuses to import are moved to the app's `Documents/failed/` folder, and a log is kept in `Documents/log.txt`. Both are visible in the Files app on the iPhone (On My iPhone > PhotoRestore).

## Limitations

- The app does not detect duplicates: a photo already on the iPhone is added a second time. The "Duplicates" album in Photos can merge them afterwards.
- Edits made on the original iPhone (`.AAE` files) are not reapplied; the version present in the backup is imported.
- Albums are not recreated.
- Importing pauses if the app goes to the background or the iPhone locks. The app prevents auto-lock while it is in the foreground.
- The script does not descend into subfolders of a batch: a batch is a folder that directly contains the files.

## License

MIT, see [LICENSE](LICENSE).
