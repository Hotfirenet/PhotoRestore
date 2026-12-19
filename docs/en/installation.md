# Installation

[Français](../fr/installation.md) · [Contents](README.md)

> The apps' interface is being translated to English. For now it is in French, so the texts are quoted here as they appear, with their meaning.

## Before you start: two ways to get the apps

**1. The official apps.** The easy route: the iPhone app through the App Store or TestFlight, the Mac app as a signed download. **They are not published yet: this is coming.**

**2. Build it yourself.** It is the only route available today, and it is what this page describes. It is also the route to keep if you are wary: PhotoRestore reads your whole photo library, and not wanting to hand that to an app compiled by someone else is a perfectly reasonable position. The code is open (MIT license): you can read it, fork the repository, and install exactly what you read.

Nothing leaves the iPhone and the Mac, and you can check it in the code: the iPhone app contacts no server on the Internet, and the scripts only copy files between the Mac and the iPhone, over the cable or over your local network (an encrypted connection, opened by a code shown on the iPhone). The one exception, which sends nothing out: during an export, iOS may download from your iCloud an original that is no longer stored on the iPhone.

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

The app is signed locally, for your Mac only. Once built, it transfers over Wi-Fi without Xcode. With the "Câble" (cable) link it needs Xcode, which provides `devicectl`, the tool that talks to the iPhone.

What remains is choosing how the Mac and the iPhone talk to each other: that is the next section.

## 6. Choosing the link, Wi-Fi or cable

Files travel between the Mac and the iPhone in two ways. In the Mac app, this is the "Liaison" (link) setting at the top of the window.

| | Wi-Fi | Cable |
|---|---|---|
| Xcode needed to transfer | No | Yes (the `devicectl` tool) |
| What you need | Mac and iPhone on the same network, and the code shown by the iPhone | iPhone plugged in; the Mac app finds the iPhone and the app by itself |
| Measured speed (one 300 MB file) | about 17 s, close to 17 MB/s | about 8 s, close to 37 MB/s |

These speeds come from a single setup (an iPhone 14 and a MacBook Pro on the same network): Wi-Fi depends a lot on the network. For a large library, the cable remains the safer choice.

### Over Wi-Fi

1. Put the Mac and the iPhone on the **same Wi-Fi network**, and open PhotoRestore on the iPhone. On first launch, iOS asks for access to the **local network**: allow it. macOS may ask too, for the Mac app.
2. The iPhone shows "Code pour le Mac (Wi-Fi)" (code for the Mac) followed by an **8-character code**, such as `ABCD-2345`. The iPhone keeps this code from one launch to the next; the "New code" button draws another one.
3. In the Mac app, choose **"Wi-Fi"** (it is the default). If there are several iPhones, pick yours under "Appareil" (device). Type the code into "Code affiché sur l'iPhone" (code shown on the iPhone), then click **"Vérifier"** (check).
4. Once the Mac app shows "Prêt. Garde PhotoRestore ouverte au premier plan sur l'iPhone, écran allumé." (ready: keep PhotoRestore open in the foreground on the iPhone, screen on), you can move on to [exporting](export.md) or [restoring](restore.md). On the iPhone, "En attente du Mac sur le Wi-Fi" (waiting for the Mac) turns into "Mac connecté par le Wi-Fi" (Mac connected) while files are being exchanged.

The iPhone has to stay unlocked, with PhotoRestore in the foreground: iOS cuts the network of an app that goes to the background.

### Over the cable

1. Plug in the iPhone and unlock it.
2. In the Mac app, choose **"Câble (avec Xcode)"** (cable, with Xcode). It lists the connected iPhones and finds by itself the identifier of the PhotoRestore app installed on them (the "App sur l'iPhone" field stays editable). There is nothing to configure.
3. Once it shows "Prêt. Garde l'iPhone déverrouillé, avec PhotoRestore ouverte au premier plan." (ready: keep the iPhone unlocked, with PhotoRestore open in the foreground), you can move on to [exporting](export.md) or [restoring](restore.md).

### How well Wi-Fi is protected

- The iPhone app only opens its service to someone who knows the code. The connection is **encrypted**, with a key derived from that code; without the right code, no operation is possible.
- The service only gives access to the **app's working folder** (the batches in transit), never directly to the photo library. It cannot delete files.
- Everything stays on your **local network**: no outside server is involved.
- **A limit worth knowing.** This is not pairing as robust as AirDrop's. Someone who recorded a connection on your network could then try the codes one by one, offline; computing the key is deliberately slow, to make that very costly. So use Wi-Fi on a network you trust (at home), not on public Wi-Fi.

What has not been tried over Wi-Fi: an iPhone with no cable at all (it stayed plugged in during the trials), Wi-Fi dropping in the middle of a transfer, refusing the "local network" permission, several iPhones on the same network.

## 7. If you prefer the command line

**Over the cable** (the scripts' default), they need to know your iPhone and your app. Create a `config.local` file next to them (git ignores it):

```sh
DEVICE="<iPhone identifier>"
BUNDLE_ID="<unique app identifier>"
```

You can also pass these two values as environment variables.

**Over Wi-Fi**, the scripts use the built Mac app as their copy tool. `DEVICE` and `BUNDLE_ID` are then not used; three environment variables are needed instead:

```sh
export PHOTORESTORE_TRANSPORT=network
export PHOTORESTORE_COPY=build/Build/Products/Release/PhotoRestoreMac.app/Contents/MacOS/PhotoRestoreMac
export PHOTORESTORE_CODE=ABCD-2345        # the code shown on the iPhone
```

If there are several iPhones on the network, add `PHOTORESTORE_PEER` with the name of the one to use; this command prints the names it finds:

```sh
"$PHOTORESTORE_COPY" --copy list
```

Before starting, the scripts check the iPhone and the code. A wrong code is reported after about ten seconds.

## If something goes wrong

See [Troubleshooting](troubleshooting.md).
