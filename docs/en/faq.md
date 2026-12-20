# FAQ

[Français](../fr/faq.md) · [Contents](README.md)

## Trust and privacy

### Can I trust the app?

It is a good question to ask: PhotoRestore requests access to your whole photo library.

There are two ways to get the apps:

- **The official apps** (App Store or TestFlight for the iPhone, a signed download for the Mac). This is the easy route. **They are not published yet: this is coming.**
- **Build it yourself.** The code is open, under the MIT license. If you would rather not hand your photos to an app compiled by someone else, you can read the code, fork the repository and build it yourself: you then install exactly what you read. It is the only route available today, described in [Installation](installation.md).

Either way, do not take our word for it: everything below can be checked in the code.

### Do my photos go anywhere?

No. Files go from the iPhone to the Mac, or from the Mac to the iPhone, and nowhere else: over the cable, or over your local network with Wi-Fi. In that second case the connection is encrypted, and only opens with the code shown on the iPhone; an export also needs your approval on the iPhone. The app contacts no server on the Internet; there is no account to create, no analytics, no ads.

Only one thing goes through the Internet, and it sends nothing out: during an export, if an original is no longer stored on the iPhone, iOS downloads it from your own iCloud.

### Is Wi-Fi transfer safe?

Yes, on a network you trust. What protects it:

- **The code.** The iPhone only accepts someone who knows its 12-character code, stored in its keychain (outside backups).
- **Encryption.** The whole connection is encrypted, with ephemeral keys: a recorded connection cannot be decrypted later, even if the code eventually becomes known.
- **Approval on the iPhone.** For an export, the iPhone shows "Allow the export?": you have to tap "Allow", once per launch of the iPhone app.
- **Confinement.** The service only gives access to the app's working folder, never directly to the photo library, and deletes nothing.

The limit: someone posing as your iPhone on the network could get enough to try codes offline. With 60 bits and a deliberately slow computation on each try, that is out of practical reach, but on a shared network, prefer the cable or a network you trust. If in doubt, tap "New code" on the iPhone. See [how well Wi-Fi is protected](installation.md#how-well-wi-fi-is-protected).

### What exactly does the app read?

With full access:

- to spot duplicates: the name, date, dimensions or duration of each item;
- for an export: the original files, the albums and the favorites.

The app's log (`log.txt`) contains file, batch and album names. It stays on the iPhone unless you copy it yourself.

### Can the app delete my photos?

No. Exporting never changes the photo library. Restoring only adds: it deletes nothing, removes nothing from an album, removes no favorite. And nothing is changed in the source folder on the Mac.

## Hardware and installation

### Why is Xcode needed?

Until the official apps are published, Xcode is what builds both apps and installs the iPhone one. For the transfer itself, Xcode is only needed with the "Cable" link: it provides `devicectl`, the tool that carries the files over the cable. Over Wi-Fi, the two apps talk to each other directly.

Xcode is free. You do not need to know how to program: copying a few commands is enough.

### Do I need a paid developer account?

No, a free Apple Account is enough. The only constraint: the app expires after 7 days and then has to be reinstalled. That is plenty for a transfer.

### Wi-Fi or cable, which one?

Both work, for exporting and for restoring.

- **Wi-Fi**: no cable and no Xcode during the transfer. The Mac and the iPhone just need to be on the same network, and you type on the Mac the code shown by the iPhone.
- **Cable**: faster. On the one setup that was measured, a 300 MB file takes about 8 seconds over the cable (close to 37 MB/s), versus about 17 seconds over Wi-Fi (close to 17 MB/s). Wi-Fi depends a lot on the network.

For a large library, prefer the cable. And keep Wi-Fi for a network you trust: see [how well it is protected](installation.md#how-well-wi-fi-is-protected).

### Can I use the iPhone during the transfer?

Not for a restore (for an export, see the next question). PhotoRestore has to stay open in the foreground, with the iPhone unlocked. If you switch apps or the iPhone locks, the transfer pauses; it resumes when you come back to the app. The app keeps the iPhone awake as long as it is on screen.

### Can I use my iPhone during an export?

Yes, on iOS 26 and later, if iOS accepts. When you tap "Allow" in the export alert, the app asks iOS to keep the export going off screen. If iOS accepts, the export can continue when you switch apps or lock the screen, and iOS shows its progress. iOS can interrupt it at any time: the export then pauses, and resumes when you reopen the app. Before iOS 26, the app has to stay in the foreground. This feature is still being tested: if in doubt, keep PhotoRestore in the foreground. See [Exporting](export.md#using-the-iphone-during-an-export).

### How long does the Mac wait for the iPhone during an export?

With no time limit, as long as the Mac app stays open. It tries again every 10 seconds (5 seconds while waiting for a batch), even if the iPhone app is closed while a batch is being copied, and the export resumes by itself when the iPhone is back (if the iPhone app was relaunched, once the "Allow the export?" alert is accepted). Only real copy or verification failures stop after five attempts, losing nothing. If the Mac gives no sign for 15 minutes, the iPhone frees the space of the batch it was keeping ready; the Mac requests it again when it returns. See [Resuming after an interruption](export.md#resuming-after-an-interruption).

### How do I find the version of the apps?

It is shown at the bottom of the screen of both apps ("v0.8.0 (1)", for example). Both must show the same one; give it when you ask for help.

## Libraries and files

### Does it cope with a large library?

It is designed for it:

- everything moves in **batches**, one at a time, so the iPhone does not fill up;
- files are written **as a stream**, never loaded whole into memory;
- an unreadable file **stops nothing**: it is recorded and the transfer carries on;
- after an interruption, you **resume** at the first unfinished batch.

What has been measured: a restore of 17,751 files (66 GB) in 57 minutes, over the cable, to an iPhone 14. Exporting, on the other hand, has only been tried on samples of at most 120 items: a full export of a large library still has to be validated. Start with a trial, and look at the summary at the end.

### How much space do I need?

- **Restore**: on the iPhone, the size of the photos you put back. Each file is moved into the photo library and then disappears from the app's folder: you do not need twice the space.
- **Export**: on the Mac or drive, the size of the library. On the iPhone, enough to prepare one batch (1 GB by default) while keeping 500 MB free.

### What if my originals are in iCloud?

With "Optimize iPhone Storage", the iPhone only keeps lightweight versions. During an export, the app asks iOS to download the originals. If nothing arrives for 2 minutes for an item, it is recorded as a failure and the export carries on; it will be retried on the next run.

This case has not been tested in real conditions. Keep the iPhone connected to the Internet, and check the failures at the end.

### Are Live Photos preserved?

Yes. When exporting, a Live Photo yields two files with the same name: the image and its video (`IMG_1234.HEIC` and `IMG_1234.MOV`). When restoring, an image and a `.mov` with the same name in the same folder become a Live Photo again.

If iOS rejects the pair, both files are imported separately: nothing is lost.

### Which formats are accepted when restoring?

- Images: HEIC, HEIF, JPG, JPEG, PNG, WEBP, GIF, AVIF, TIF, TIFF, DNG.
- Videos: MOV, MP4, M4V.

Other files are ignored. A file in an accepted format can still be rejected by iOS; it is then recorded as a failure, see [Troubleshooting](troubleshooting.md#a-file-failed).

### Are my edits preserved?

No. The original is what gets exported and restored. The export only flags edited items.

### Are dates preserved?

Yes. The date comes from the file itself; if it has none, from its modification date on the Mac; and for a folder that comes from a PhotoRestore export, from the exact date recorded at export time. See [Restoring](restore.md#what-happens-to-each-file).

### Are my hidden photos exported?

Only if the "Hidden" album is not locked. By default iOS locks it with Face ID, and then hides these photos from every other app: the export finishes without error, but without them. Turn off "Use Face ID" in Settings > Apps > Photos for the duration of the export: see [Export](export.md).

### Will I get duplicates?

Not if the app has full access: what is already on the iPhone is skipped. The rule is strict, so that a photo is never wrongly left out; a photo that was renamed or converted in the meantime can therefore come back twice. See [Duplicates](albums-favorites-duplicates.md#duplicates).

## Other uses

### I am coming from Android, or I just have a folder of photos. Does it work?

Yes for putting photos onto an iPhone: restoring accepts any folder of images and videos in the formats above. Copy the photos to the Mac first, then [restore](restore.md) the folder.

Photos come back at their dates. There will be no albums or favorites, since the folder does not carry that information.

### Can I export in order to move to Android?

The exported folder contains the original files, which you can copy wherever you like. But nothing is provided for another phone for now: albums and favorites are recorded in `photorestore.json` files that only PhotoRestore can read, and a Live Photo is an image with a separate video next to it.

### Can I go from one iPhone to another?

Yes, that is the main use case: [export](export.md) from the old iPhone, then [restore](restore.md) the folder to the new one. The app has to be installed on both.

### Is it a full backup of the iPhone?

No. PhotoRestore only deals with the photos and videos of the photo library.

## Another question?

See [Getting help](help.md).
