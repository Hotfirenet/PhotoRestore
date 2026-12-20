# Installation

[Français](../fr/installation.md) · [Contents](README.md)

## Before you start: two ways to get the apps

**1. The official apps.** The easy route: the iPhone app through the App Store or TestFlight, the Mac app as a signed download. **They are not published yet: this is coming.**

**2. Build it yourself.** It is the only route available today, and it is what this page describes. It is also the route to keep if you are wary: PhotoRestore reads your whole photo library, and not wanting to hand that to an app compiled by someone else is a perfectly reasonable position. The code is open (MIT license): you can read it, fork the repository, and install exactly what you read.

Nothing leaves the iPhone and the Mac, and you can check it in the code: the iPhone app contacts no server on the Internet, and the scripts only copy files between the Mac and the iPhone, over the cable or over your local network (an encrypted connection, opened by a code shown on the iPhone). The one exception, which sends nothing out: during an export, iOS may download from your iCloud an original that is no longer stored on the iPhone.

There are two apps to build: the iPhone one (required) and the Mac one (optional, it spares you the command line).

Both apps and the scripts display in **English or French**, following the system language: French on a device set to French, English in every other case. This page quotes the texts in English.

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

- "Full access to photos: duplicates detected, albums and favorites restored, export available." (full access: duplicates detected, albums and favorites restored, export available)
- "Full access to photos not granted: everything is imported, even what is already there, without albums or favorites, and export is not available." (full access not granted: everything is imported, even what is already there, without albums or favorites, and export is unavailable)

You can change your mind later in Settings > PhotoRestore > Photos, then relaunch the app.

When everything is ready, the app shows "Waiting for the Mac (import or export)…".

## 5. Install the Mac app (optional)

The Mac app runs the scripts for you. It requires macOS 14 or later.

```sh
xcodebuild -project PhotoRestoreMac.xcodeproj -scheme PhotoRestoreMac -configuration Release \
  -derivedDataPath build build
open build/Build/Products/Release/PhotoRestoreMac.app
```

Or open `PhotoRestoreMac.xcodeproj` in Xcode and click ▶.

The app is signed locally, for your Mac only. Once built, it transfers over Wi-Fi without Xcode. With the "Cable" link it needs Xcode, which provides `devicectl`, the tool that talks to the iPhone.

What remains is choosing how the Mac and the iPhone talk to each other: that is the next section.

## 6. Choosing the link, Wi-Fi or cable

Files travel between the Mac and the iPhone in two ways. In the Mac app, this is the "Link" setting at the top of the window.

| | Wi-Fi | Cable |
|---|---|---|
| Xcode needed to transfer | No | Yes (the `devicectl` tool) |
| What you need | Mac and iPhone on the same network, and the code shown by the iPhone | iPhone plugged in; the Mac app finds the iPhone and the app by itself |
| Measured speed (one 300 MB file) | about 17 s, close to 17 MB/s | about 8 s, close to 37 MB/s |

These speeds come from a single setup (an iPhone 14 and a MacBook Pro on the same network): Wi-Fi depends a lot on the network. For a large library, the cable remains the safer choice.

### Over Wi-Fi

1. Put the Mac and the iPhone on the **same Wi-Fi network**, and open PhotoRestore on the iPhone. On first launch, iOS asks for access to the **local network**: allow it. macOS may ask too, for the Mac app.
2. The iPhone shows "Code for the Mac (Wi-Fi)" followed by a **12-character code** in three groups, such as `ABCD-2345-EFGH`. The iPhone keeps this code from one launch to the next (in its keychain, outside backups): you type it only once, and an interrupted transfer can resume by itself. After updating to version 0.7.0, the iPhone draws a new code: type it once on the Mac. The "New code" button, just below it, draws another one after a confirmation; the Mac is then refused until you type the new one.
3. In the Mac app, choose **"Wi-Fi"** (it is the default). If there are several iPhones, pick yours under "Device". Type the code into "Code shown on the iPhone": the field formats it as you type (capitals, a dash added by itself after each group of 4 characters, 12 characters at most), with or without the dash. Then click **"Check"**.
4. Once the Mac app shows "Ready. Keep PhotoRestore open in the foreground on the iPhone, with the screen on.", you can move on to [exporting](export.md) or [restoring](restore.md). On the iPhone, "Waiting for the Mac on Wi-Fi" turns into "Mac connected over Wi-Fi" while files are being exchanged.

The iPhone has to stay unlocked, with PhotoRestore in the foreground: iOS cuts the network of an app that goes to the background. This is the rule for a restore and for iPhones older than iOS 26. For an export, on iOS 26 and later, the app can ask iOS to keep going off screen; iOS can refuse or interrupt, and if in doubt the foreground is the safe choice (see [Exporting](export.md#using-the-iphone-during-an-export)).

### Over the cable

1. Plug in the iPhone and unlock it.
2. In the Mac app, choose **"Cable (with Xcode)"** (cable, with Xcode). It lists the connected iPhones and finds by itself the identifier of the PhotoRestore app installed on them (the "App on the iPhone" field stays editable). There is nothing to configure.
3. Once it shows "Ready. Keep the iPhone unlocked, with PhotoRestore open in the foreground.", you can move on to [exporting](export.md) or [restoring](restore.md).

### How well Wi-Fi is protected

- The iPhone app only opens its service to someone who knows the code (12 characters, that is 60 bits). The connection is **encrypted**, with a key derived from that code; without the right code, no operation is possible.
- A recorded connection **cannot be decrypted later**, even if the code eventually becomes known: each connection uses ephemeral keys.
- When a Mac asks for an export, the iPhone shows the alert "Allow the export?": you have to tap "Allow", once per launch of the iPhone app. Knowing the code is therefore not enough to take your library away. A restore does not ask for this approval.
- The service only gives access to the **app's working folder** (the batches in transit), never directly to the photo library. It cannot delete files.
- Everything stays on your **local network**: no outside server is involved.
- **A limit worth knowing.** This is not pairing as robust as AirDrop's. Someone posing as your iPhone on the network could get enough to try codes offline. With 60 bits and a deliberately slow key computation (200,000 iterations per try), that is out of practical reach. Still, use Wi-Fi on a network you trust (at home), not on public Wi-Fi.
- Both apps must be on the same version (0.8.0 here): an old one and a new one do not talk to each other, and the Mac shows that the code is refused.
- **A code that lasts protects a little less than a throwaway one**: the longer it is in use, the more time someone has to look for it. That is the price of automatic resuming. If you used PhotoRestore on a network you do not control, or if someone saw your code, tap "New code".

What has not been tried over Wi-Fi: Wi-Fi dropping in the middle of a transfer, several iPhones on the same network, a full export. Transfers with an iPhone with no cable at all have been tried on a few batches.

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
export PHOTORESTORE_CODE=ABCD-2345-EFGH        # the code shown on the iPhone
```

The scripts print their messages in the terminal's language, or failing that the Mac's: French, or English in every other case. To force a language, add `PHOTORESTORE_LANG=en` or `PHOTORESTORE_LANG=fr`.

If there are several iPhones on the network, add `PHOTORESTORE_PEER` with the name of the one to use; this command prints the names it finds:

```sh
"$PHOTORESTORE_COPY" --copy list
```

Before starting, the scripts check the iPhone and the code. A wrong code is reported after about ten seconds.

## If something goes wrong

See [Troubleshooting](troubleshooting.md).
