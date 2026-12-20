# Overview

[Français](../fr/overview.md) · [Contents](README.md)

## What PhotoRestore is for

PhotoRestore does two things, over Wi-Fi or the cable, and without iCloud:

- **Export**: copy the photos and videos of an iPhone into a folder on the Mac (or on an external drive), with their albums and favorites.
- **Restore**: put a folder of photos back into an iPhone's photo library, at their original dates.

It is a transfer tool. It does not replace the Photos app: it does not organize, display or continuously sync anything.

Typical uses:

- switching iPhones when your iCloud plan is too small for your library;
- keeping a copy of your photos on a drive, then putting them back later;
- putting a folder of photos from somewhere else (another phone, an old backup) onto an iPhone.

## How it works

iOS does not let a computer write into the photo library. So PhotoRestore goes through a small app installed on the iPhone:

1. The Mac drops files into that app's folder, or fetches them from it.
2. The app is allowed to read and write the photo library. It is the bridge.

Everything moves in batches, one at a time, so the iPhone never fills up.

During a transfer, keep PhotoRestore open in the foreground on the unlocked iPhone. For an export, on iOS 26 and later, the export can continue in the background if iOS accepts: see [Exporting](export.md#using-the-iphone-during-an-export).

The project has three parts:

| Part | Role |
|---|---|
| The iPhone app `PhotoRestore` | Reads and writes the photo library. |
| The Mac app `PhotoRestoreMac` | Two buttons: export, restore. It runs the scripts for you. |
| The scripts `export.sh` and `restore.sh` | The same thing from the command line. |

The Mac and the iPhone can talk in two ways, your choice:

- **Wi-Fi**: the two apps exchange files directly on your local network, once you have typed on the Mac the code shown by the iPhone. Xcode plays no part in the transfer.
- **Cable**: through `devicectl`, a tool that comes with Xcode. About twice as fast on the one setup that was measured.

Details are in [Choosing the link](installation.md#6-choosing-the-link-wi-fi-or-cable).

## Two ways to get the apps

**1. The official apps.** This is the easy route: the iPhone app through the App Store or TestFlight, the Mac app as a signed download. **They are not published yet: this is coming.**

**2. Build it yourself.** The code is open, under the MIT license. PhotoRestore asks for access to all your photos: if you would rather not trust an app compiled by someone else with that, the caution is fair. You can read the code, fork the repository and build it yourself. It is the only route available today, and it is the one the [Installation](installation.md) page describes.

Either way, nothing leaves the iPhone and the Mac: files go from one to the other, over the cable or over your local network, and nowhere else. You do not have to take our word for it, you can check it in the code.

## What you need

To build it yourself, the only route for now:

- A **Mac** with **Xcode** installed (free, from the App Store). Xcode installs the app on the iPhone. For the transfer itself, it is only needed with the "Cable" link, because it provides the `devicectl` tool. The Mac app requires macOS 14 or later.
- An **iPhone running iOS 17 or later**, connected to the Mac with its **cable** to install the app. For the transfer: the cable, or the **same Wi-Fi network** as the Mac.
- An **Apple Account** added to Xcode. A free account is enough.
- **Developer Mode** turned on on the iPhone.
- **Free space**: on the iPhone for a restore (the size of the photos you put back), on the Mac or drive for an export.

[Installation](installation.md) covers each point.

## What is preserved

| | Export | Restore |
|---|---|---|
| Original files (HEIC, JPG, MOV…) | Yes, untouched | Yes |
| Capture date | Yes | Yes |
| Live Photos | Yes: the image and its video, side by side | Yes: the pair becomes a Live Photo again |
| Favorites | Yes | Yes, if the folder comes from a PhotoRestore export |
| Albums you created | Yes (the album's name, with its folders) | Yes, if the folder comes from a PhotoRestore export |
| "Hidden" state | Yes | Yes for a newly imported item |

## What is not preserved

- **Edits made on the iPhone.** The original is exported; the item is only flagged as edited.
- **Shared albums, empty albums and empty album folders.**
- **Items in "Recently Deleted".**
- **Albums and favorites from a backup made another way** (Finder backup, manual copy): a plain folder of photos does not carry that information.

The precise rules are in [Albums, favorites and duplicates](albums-favorites-duplicates.md).

## What has been checked, and what has not

As an example, a real restore of 17,751 files (66 GB) over the cable to an iPhone 14 took 57 minutes.

The following are written in the code but **have not been tested in real conditions**:

- putting favorites back during a restore;
- exporting originals that are still in iCloud ("Optimize iPhone Storage");
- what happens when the iPhone is almost full;
- a full export of a very large library: trials covered samples of a few dozen up to 120 items;
- over Wi-Fi: Wi-Fi dropping in the middle of a transfer, and several iPhones on the same network. Transfers with an iPhone with no cable at all have been tried (a few batches of about 1 GB, then small batches), not a full export.

So always start with a small trial, as the [Export](export.md) and [Restore](restore.md) pages explain.
