[Français](../fr/installation.md) · [Contents](README.md)

# Installation

## Before you start: two ways to get the apps

**1. The official apps.** The easy route: the iPhone app through the App Store or TestFlight, the Mac app as a signed download. **They are not published yet: this is coming.**

**2. Build it yourself.** It is the only route available today, and it is what this page describes. It is also the route to keep if you are wary: PhotoRestore reads your whole photo library, and not wanting to hand that to an app compiled by someone else is a perfectly reasonable position. The code is open (MIT license): you can read it, fork the repository, and install exactly what you read.

Nothing leaves the iPhone and the Mac, and you can check it in the code: the iPhone app contacts no server, and the scripts only copy files between the Mac and the iPhone. The one exception, which sends nothing out: during an export, iOS may download from your iCloud an original that is no longer stored on the iPhone.

There are two apps to build: the iPhone one (required) and the Mac one (optional, it spares you the command line).

## 1. Prepare the Mac

1. Install **Xcode** from the App Store, then open it once so it finishes installing.
2. In Xcode, go to **Settings > Apple Accounts** and add your Apple Account. A free account is enough.
3. Get the project:

   ```sh
   git clone https://github.com/Hotfirenet/PhotoRestore.git
   cd PhotoRestore
   ```

   If you would rather build your own copy, fork the repository on GitHub first and clone your fork.

## 2. Prepare the iPhone

1. Connect the iPhone to the Mac with its cable, unlock it and accept "Trust This Computer".
2. Turn on **Developer Mode**: Settings > Privacy & Security > Developer Mode. The iPhone restarts.

   If the "Developer Mode" row is missing, open Xcode with the iPhone connected, then look again.

## 3. Install the app on the iPhone

All commands run in Terminal, from the project folder.

1. Note your **iPhone's identifier**:

   ```sh
   xcrun devicectl list devices
   ```

2. Open `PhotoRestore.xcodeproj` once in Xcode, then note your **signing team identifier** (`teamID`):

   ```sh
   defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier
   ```

3. Pick a **unique app identifier** of your own, for example `com.yourname.photorestore`. The one in the project, `com.example.PhotoRestore`, is only a placeholder.

4. Build and install, with the **iPhone unlocked**:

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

5. On the iPhone, **trust your certificate**: Settings > General > VPN & Device Management > your Apple Account > Trust. Without this step, the app refuses to open.

### The app expires after 7 days

With a free Apple account, an app installed this way stops opening after 7 days. Your photos are not affected. Just redo step 4 to reinstall it.

## 4. First launch and photo access

Open **PhotoRestore** on the iPhone. iOS asks for access to your photos. Choose **full access**.

What that choice changes:

| Your choice | Restore | Duplicates, albums, favorites | Export |
|---|---|---|---|
| **Full access** | Yes | Yes | Yes |
| Limited access, or "Add Photos Only" | Yes | No: everything is imported, even what is already there | No |
| Denied | No | No | No |

With full access, the app reads the names, dates, dimensions, albums and favorites of your library, and the files themselves during an export. It sends them nowhere except its own folder, where the Mac comes to fetch them.

The screen says which of the two modes is active:

- "Accès complet aux photos : doublons détectés, albums et favoris remis, export possible." (full access: duplicates detected, albums and favorites restored, export available)
- "Accès complet aux photos non accordé : tout est importé, même ce qui est déjà présent, sans albums ni favoris, et l'export est impossible." (full access not granted: everything is imported, even what is already there, without albums or favorites, and export is unavailable)

You can change your mind later in Settings > PhotoRestore > Photos, then relaunch the app.

When everything is ready, the app shows "En attente du Mac (import ou export)…" (waiting for the Mac, import or export).

## 5. Install the Mac app (optional)

The Mac app runs the scripts for you. It requires macOS 14 or later.

```sh
xcodebuild -project PhotoRestoreMac.xcodeproj -scheme PhotoRestoreMac -configuration Release \
  -derivedDataPath build build
open build/Build/Products/Release/PhotoRestoreMac.app
```

Or open `PhotoRestoreMac.xcodeproj` in Xcode and click ▶.

The app is signed locally, for your Mac only. It does not remove the need for Xcode, which provides `devicectl`, the tool that talks to the iPhone.

When it opens, it lists the connected iPhones and finds the identifier of the PhotoRestore app installed on them by itself. There is nothing to configure. Once it shows "Prêt. Garde l'iPhone déverrouillé, avec PhotoRestore ouverte au premier plan." (ready: keep the iPhone unlocked, with PhotoRestore open in the foreground), you can move on to [exporting](export.md) or [restoring](restore.md).

## 6. If you prefer the command line

The scripts need to know your iPhone and your app. Create a `config.local` file next to them (git ignores it):

```sh
DEVICE="<iPhone identifier>"
BUNDLE_ID="<unique app identifier>"
```

You can also pass these two values as environment variables.

## If something goes wrong

See [Troubleshooting](troubleshooting.md).
