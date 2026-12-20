# Troubleshooting

[Français](../fr/troubleshooting.md) · [Contents](README.md)

The apps and scripts print their messages in English or in French, following the system language; they are quoted here in English. Only the iPhone app's log, `log.txt`, and the failure reasons in `failed.txt` are always in French: those lines are quoted as they appear.

First, check the three conditions that solve most blockages:

1. the iPhone is **connected** with its cable or, over Wi-Fi, **on the same network** as the Mac;
2. it is **unlocked**;
3. the **PhotoRestore app is open in the foreground** on the iPhone.

This is the rule for a restore and for iPhones older than iOS 26. For an export, on iOS 26 and later, iOS can let the export continue in the background, but it can also refuse or interrupt it: if in doubt, the foreground is the safe choice.

Nothing is lost when a transfer stops: running the same action again on the same folder resumes it.

If something behaves strangely, look at the version number shown at the bottom of the screen of both apps ("v0.8.0 (1)", for example): it must be the same on the iPhone and on the Mac. If not, rebuild and reinstall both apps together.

## During installation

| What you see | Cause | What to do |
|---|---|---|
| The build fails asking you to unlock the iPhone | The iPhone is locked. | Unlock it and run the command again. |
| The build fails asking for a development team | `DEVELOPMENT_TEAM` is empty or wrong, or no Apple Account is added to Xcode. | Add your account in Xcode (Settings > Apple Accounts), open the project once, then read the `teamID` again. |
| The build fails at signing and mentions the app identifier | The identifier you picked is probably already taken by someone else (the placeholder `com.example.PhotoRestore` is). | Pick another one of your own. |
| The app installs but refuses to open | Your developer certificate is not trusted on the iPhone. | Settings > General > VPN & Device Management > Trust. |
| The app no longer opens, a few days later | With a free account, it expires after 7 days. | Build and install it again. Your photos are not affected. |
| "Developer Mode" is missing from Settings | Xcode has not seen the iPhone yet. | Open Xcode with the iPhone connected, then look again. |

## Messages from the iPhone app

| Message | Cause | What to do |
|---|---|---|
| "Access to photos denied. In Settings > PhotoRestore > Photos, choose “Full Access” (or “Add Photos Only”, without duplicate detection), then relaunch the app." | Photo access was denied. The app cannot do anything. | In Settings > PhotoRestore > Photos, choose Full Access (or Add Photos Only, without duplicate detection), then close and reopen the app. |
| "Full access to photos not granted: everything is imported, even what is already there, without albums or favorites, and export is not available." | The app only has the right to add, or access limited to a selection. | If you want duplicates, albums, favorites or export: Settings > PhotoRestore > Photos > Full Access, then relaunch the app. |
| "Waiting for the Mac (import or export)…" | All is well: the app is waiting. | Start the export or restore from the Mac. |
| "Wi-Fi: local network access denied. Allow it in Settings > Privacy & Security > Local Network." | iOS has not allowed the app to use the local network. Wi-Fi transfer is impossible; the cable still works. | Allow PhotoRestore in Settings > Privacy & Security > Local Network, then relaunch the app. |
| "Wi-Fi unavailable: …" | The app's Wi-Fi service could not start; the reason follows. | Check that Wi-Fi is on on the iPhone, then relaunch the app. The cable can still be used. |
| "Waiting for the Mac on Wi-Fi" that never turns into "Mac connected over Wi-Fi" | The Mac has not exchanged anything with the iPhone yet, or cannot find it. | Look at the Mac app's message (next section). |
| "Export: batch … ready, waiting for the Mac…" that no longer moves | The Mac is not fetching the batch: Mac app stopped, cable unplugged or Wi-Fi link lost. | Keep the Mac app open: it retries by itself. After 15 minutes without a sign from the Mac, the iPhone deletes the batch and shows "Export paused: the Mac stopped fetching. Run the export again on the Mac to resume."; if the Mac app is still running, it requests the batch again when it returns. Otherwise, run the export again. |

## Messages from the Mac app

### With the "Wi-Fi" link

| Message | Cause | What to do |
|---|---|---|
| "macOS is blocking local network access: allow PhotoRestore in System Settings > Privacy & Security > Local Network, then refresh." | macOS has not allowed the Mac app to use the local network. | Allow PhotoRestore in System Settings > Privacy & Security > Local Network, then click "Refresh". |
| "No iPhone found. Open PhotoRestore on the iPhone, on the same Wi-Fi as this Mac, and allow local network access if it asks." | The iPhone is not visible: app closed or in the background, another network, local network access refused on the iPhone. | Bring PhotoRestore to the foreground, check both devices are on the same network, then refresh. Right after installing, the first search may find nothing: try again. |
| "Several iPhones have PhotoRestore open: choose the one to use." | Several iPhones are visible on the network. | Pick yours under "Device". |
| "Enter the code shown by PhotoRestore on the iPhone, then click Check." | All is well: the app is waiting for the code. | Type the code. |
| "The code is 12 characters long, like ABCD-2345-EFGH: copy the one shown on the iPhone." | The code you typed is incomplete. | Copy all 12 characters. |
| "Code refused by the iPhone. Copy the code shown by PhotoRestore." | The code is wrong, or it was changed on the iPhone since ("New code" button, or app reinstalled), or the two apps are not on the same version (an old one and a new one do not talk to each other). This refusal only shows up after about ten seconds. | Copy the code currently shown on the iPhone, then click "Check". If the versions differ, update both apps together. After updating to version 0.7.0, the iPhone draws a new code: type it. |
| "The iPhone is not responding (…). Check that PhotoRestore is open in the foreground on it and that it is on the same Wi-Fi." | The iPhone was visible but no longer answers. | Bring PhotoRestore back to the foreground, iPhone unlocked, then click "Check". |

### With the "Cable" link, and during a transfer

| Message | Cause | What to do |
|---|---|---|
| "Xcode was not found: the devicectl tool, which comes with Xcode, is used to talk to the iPhone. …" | Xcode is not installed, or was never opened. | Install Xcode, open it once, then click "Refresh". |
| "No iPhone detected. Plug it in with its cable, unlock it and accept “Trust This Computer”, then refresh." | No paired iPhone can be reached. | Connect it with its cable, unlock it, accept "Trust This Computer", then refresh. |
| "Several devices are connected: choose the one to use." | Several iPhones or iPads are visible. | Pick the right one in the "Device" list. |
| "The iPhone is not responding. Check that it is plugged in and unlocked, then refresh." | The iPhone is visible but does not answer the Mac. | Unlock it, replug the cable if needed, then refresh. |
| "The PhotoRestore app was not found on this iPhone. …" | The app is not installed, or you renamed it. | Install it ([Installation](installation.md)), or type its identifier in the "App on the iPhone" field and press Return. |
| "The iPhone is locked: unlock it and open PhotoRestore before starting a transfer." | The iPhone is locked. | Unlock it, open PhotoRestore, then refresh. |
| "Cannot reach the iPhone: …" during a transfer | The Mac can no longer reach the iPhone. | Check the cable or the Wi-Fi, the lock and that the app is in the foreground. The transfer resumes by itself. |
| "Next connection attempt in x s" | The Mac is waiting for the iPhone to come back, with no time limit (every 10 s, 5 s while waiting for a batch). | Nothing, as long as the Mac app stays open. The export resumes when the iPhone is back; the batch in progress is requested again. |
| "Ready." shows again by itself, over Wi-Fi | The iPhone disappeared then came back: the Mac app checked the accepted code again. | Nothing: no need to type the code again or to click "Check". |
| "The app was relaunched on the iPhone: the request is being sent again." | PhotoRestore was closed and reopened during an export. | Accept the "Allow the export?" alert on the iPhone: the export only restarts, from the first unconfirmed batch, after that. |
| "A Mac is asking to export your photos: answer on this screen." (iPhone) | A Mac asked for an export; the iPhone is waiting for your approval. | Tap "Allow" in the "Allow the export?" alert if you started the export yourself. |
| Hidden photos are missing from the export, or the Mac reports fewer items than Photos | The "Hidden" album is locked with Face ID: iOS hides these photos from the app. | Turn off "Use Face ID" in Settings > Apps > Photos, relaunch the iPhone app then the export to the same folder, and turn the setting back on afterwards. |
| The export stops when the iPhone locks or when I switch apps | iOS refused or stopped the background task, or the iPhone is older than iOS 26: the export then pauses with the app. | Unlock the iPhone and reopen PhotoRestore: the export resumes, and the app asks iOS for the task again. Look in `log.txt` at the lines that start with "Arrière-plan :" to see what iOS decided. If in doubt, keep the app in the foreground. |
| "Export refused on this iPhone. Close and reopen the app to allow one." (iPhone) | You tapped "Refuse": the export stays refused until the app is relaunched. | Close and reopen PhotoRestore on the iPhone, run the export again and tap "Allow". |
| "Batch …: the copy failed, trying again…" | A copy from the iPhone failed. | Nothing: the script retries. Check the cable if it keeps happening. |
| "Batch …: could not be retrieved. Nothing is lost, run the export again to resume." | Five copy attempts failed for this batch. | Check the cable and the space on the drive, then run the export again. |
| "Export stopped by the iPhone app: …" | The iPhone app refused to go on (see below). | Read the reason that follows. |
| "The transfer stopped on an error (see the log). Run the same action again to resume." | The script stopped. | Open "Detailed log": the last lines give the reason. |
| "Stopped. Run the same action on the same folder to resume." | You clicked "Stop". | Run it again whenever you like. |
| "The script … is missing from the app: rebuild it from the complete repository." | The Mac app was built without the repository's scripts. | Build it again from the full project folder. |
| "Could not create the app's state folder." | The app could not write to `~/Library/Application Support/PhotoRestore/`. | Check permissions and free space on the Mac's disk. |

## During a restore

| What you see | Cause | What to do |
|---|---|---|
| `DEVICE manquant : …` or `BUNDLE_ID manquant : …` | The script does not know which iPhone or which app to target. | Create `config.local` ([Installation](installation.md#7-if-you-prefer-the-command-line)). |
| `Give a folder as an argument, or set SOURCE` | No folder given. | Give the folder as an argument. |
| `[batch] folder not found: …` | The path does not exist (drive not mounted?). | Check the path. |
| `[batch] copy to the iPhone failed` | The copy failed: iPhone locked or unplugged, app not installed, wrong identifier, iPhone full. | Fix the cause, then run again: the script resumes at this batch. |
| `[batch] sending the manifest failed` | Same, right after the files were copied. | Run again. |
| The script stays on `copy finished, import in progress on the iPhone…` | The app is not in the foreground, or the iPhone locked: the import is paused. | Unlock the iPhone and reopen PhotoRestore. The script waits with no time limit. |
| `[batch] already done, skipped` when you want to send it again | The script kept this batch's summary. | Delete `state/<batch>.json`. In the Mac app, uncheck "Resume an interrupted restore". |
| A batch is skipped although it was never sent | Another folder with the same name was restored before. | Rename the folder, or delete `state/<batch>.json`. |
| Everything is imported twice | The app does not have full access: no duplicate detection. | Grant full access, then merge in the "Duplicates" album in Photos. |
| Some photos are duplicated despite full access | They were renamed, redated or converted since. | See [the duplicate rule](albums-favorites-duplicates.md#when-in-doubt-the-app-imports). |
| Albums and favorites do not come back | The folder does not come from a PhotoRestore export, or the app lacks full access. | See [Albums and favorites](albums-favorites-duplicates.md#albums-and-favorites). |
| A Live Photo comes back as two items | iOS rejected the pair (`brokenLivePairs` in the summary). | Nothing to do: the photo and the video are both there, separately. |

### A file failed

The batch summary gives its name under `failed`, and the app's log, always in French, has a line "ÉCHEC <name> : <reason given by iOS>" ("ÉCHEC" means failure).

The rejected file was moved to `failed/<batch>/`, in the app's folder on the iPhone. The original is still on the Mac.

What often works: **sending the file on its own**. Copy it into a new folder, then restore that folder.

```sh
mkdir ~/photo-retry
cp ~/Photos-iPhone/113APPLE/IMG_3001.PNG ~/photo-retry/
./restore.sh ~/photo-retry
```

## During an export

| What you see | Cause | What to do |
|---|---|---|
| `Unknown option: …`, `A number was expected: …`, `Cannot read the date: … (expected YYYY-MM-DD)`, `--lot-size and --lot-count must be greater than 0`, `Give the destination folder` | The command is malformed (unknown option, number expected, unreadable date, sizes must be above 0, destination missing). | See the [options](export.md#options), or `./export.sh --help`. |
| `Cannot reach the iPhone (locked, unplugged, or app not installed?). Trying again in 10 s…` | The script cannot deliver its request. | Check the cable or the Wi-Fi, the lock, that the app is installed, and the identifiers. The script retries by itself. |
| `[batch] iPhone injoignable, en attente…` | The link dropped during the export. | Same. The script resumes by itself. |
| `[batch] the app was relaunched, request sent again…` | PhotoRestore was closed and reopened. | Nothing. |
| `[batch] N files received instead of M` or `file missing or of the wrong size: …` | A batch was copied incompletely. | Nothing: the script copies the batch again, up to five attempts. |
| `[batch] this batch could not be retrieved. Nothing is lost: run the script again to resume.` | Five attempts failed. | Check the cable and the space at the destination, then run again. |
| `[batch] acknowledgement not sent, trying again in 10 s…` | The batch was received, but the Mac cannot tell the iPhone. | Check the link. The script retries. |
| `Export stopped by the app: The app does not have full access to photos (Settings > PhotoRestore > Photos).` | Without full access, the app cannot read the library. | Grant full access, relaunch the app, then the export. |
| `Export stopped by the app: Not enough free space on the iPhone to prepare a batch (at least 500 MB is needed).` | The iPhone is too full to prepare a batch (at least 500 MB needed). | Free up space on the iPhone, then run again. This case has not been tested in real conditions. |
| `WARNING: … does not make …. Run the script again to complete.` | The final count does not add up. | Run the script again to the same folder. |
| The script stops moving, with no message | The app is not in the foreground, or the iPhone locked. | Unlock the iPhone and reopen PhotoRestore. |

### Some items failed

The details are in `.photorestore/failed.txt`, in the destination folder: identifier, name, reason. The reasons are always in French. Possible reasons:

| Reason | Meaning |
|---|---|
| `pas de fichier d'origine` | The item has no readable original file in the library. |
| `aucune donnée reçue pendant 120 s (original dans iCloud et réseau absent ?)` | The original is in iCloud and could not be downloaded. Connect the iPhone to the Internet and run again. |
| `impossible de créer le fichier` | The app could not write to its folder (iPhone full?). |
| Any other text | The error iOS returned for that item. |

Failed items are **retried on every new run** of the export to the same folder.

## Scripts over Wi-Fi

These messages only appear with `PHOTORESTORE_TRANSPORT=network`.

| What you see | Cause | What to do |
|---|---|---|
| `PHOTORESTORE_COPY manquant : …`, `PHOTORESTORE_CODE manquant : …` | A variable of the Wi-Fi mode is not set. | See [Installation](installation.md#7-if-you-prefer-the-command-line). |
| `Code missing or incomplete: put in PHOTORESTORE_CODE the 12-character code shown by PhotoRestore on the iPhone.` | The code does not have 12 characters. | Copy the code shown on the iPhone. |
| `Code refused by the iPhone: check the code shown by PhotoRestore.` | The code is wrong or out of date. The script stops after about ten seconds. | Put the current code in `PHOTORESTORE_CODE` and run again. |
| `No iPhone found on the network: …` | No iPhone has PhotoRestore open on this network, or local network access is refused on one side. | Open the app in the foreground, same Wi-Fi, allow the local network on both sides. |
| `Several iPhones found (…): choose one with PHOTORESTORE_PEER.` | Several iPhones are visible. | Put the name you want in `PHOTORESTORE_PEER`. |
| `iPhone “…” not found on the network: …`, `Cannot reach iPhone “…” over the network (…): …` | The named iPhone is not visible, or does not answer. | PhotoRestore in the foreground, iPhone unlocked, same Wi-Fi as the Mac. |

## Reading the iPhone app's log

The app keeps a log, `log.txt`, in its folder. Each line starts with the date and time (in UTC).

**On the iPhone:** Files app > On My iPhone > PhotoRestore. You will see `log.txt` and the `failed` folder there.

**From the Mac, over the cable:**

```sh
xcrun devicectl device copy from --device "<iPhone identifier>" \
  --domain-type appDataContainer --domain-identifier "<app identifier>" \
  --source Documents/log.txt --destination ./log.txt
```

**From the Mac, over Wi-Fi** (with the variables described in [Installation](installation.md#7-if-you-prefer-the-command-line)):

```sh
"$PHOTORESTORE_COPY" --copy from --source Documents/log.txt --destination ./log.txt
```

What it contains (the log is always in French, whatever the language of the app):

| Line | Meaning |
|---|---|
| `Photothèque analysée : N éléments en S s` | Analysis done before a batch. |
| `Lot … : N éléments, M fichiers ignorés, détection des doublons active` (or `inactive`) | Start of a batch. |
| `Doublon sauté : …` | File already present, not imported. |
| `… : même nom qu'un élément de la photothèque, mais date, dimensions ou durée différentes. Importé.` | Same name, but not the same item: imported. |
| `ÉCHEC … : …` | File rejected by iOS, with the reason. |
| `Paire Live Photo refusée pour … : …` | The pair was imported as two separate items. |
| `Album créé : …`, `Album « … » : N éléments ajoutés` | Albums being restored; for an album inside a folder, the name is preceded by its folders, separated by " / ". |
| `Dossier d'albums créé : …` | An album folder missing on the iPhone was created again. |
| `Arrière-plan : …` | What iOS decided about continuing the export off screen (task accepted, refused, stopped or finished). |
| `Favoris non remis : …`, `Album « … » non complété : …` | iOS refused a change; the reason follows. |
| `Lot … terminé : …` | Batch summary. |
| `Export demandé : …`, `Export, lot … : …`, `ÉCHEC export … : …`, `Export terminé : …` | Progress of an export. |
| `Export refusé : accès complet aux photos non accordé` | See above. |
| `Demande d'export illisible, ignorée` | The Mac's request arrived damaged. Run the export again. |

## If none of this matches

See [Getting help](help.md): how to ask your question, and what to put in it.
