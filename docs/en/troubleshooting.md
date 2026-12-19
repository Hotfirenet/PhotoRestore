[Français](../fr/troubleshooting.md) · [Contents](README.md)

# Troubleshooting

The apps and scripts print their messages in French. They are quoted here as they appear, with their meaning.

First, check the three conditions that solve most blockages:

1. the iPhone is **connected** with its cable;
2. it is **unlocked**;
3. the **PhotoRestore app is open in the foreground** on the iPhone.

Nothing is lost when a transfer stops: running the same action again on the same folder resumes it.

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
| "Accès aux photos refusé. Dans Réglages > PhotoRestore > Photos, choisis « Accès complet » (ou « Ajouter des photos seulement », sans détection des doublons), puis relance l'app." | Photo access was denied. The app cannot do anything. | In Settings > PhotoRestore > Photos, choose Full Access (or Add Photos Only, without duplicate detection), then close and reopen the app. |
| "Accès complet aux photos non accordé : tout est importé, même ce qui est déjà présent, sans albums ni favoris, et l'export est impossible." | The app only has the right to add, or access limited to a selection. | If you want duplicates, albums, favorites or export: Settings > PhotoRestore > Photos > Full Access, then relaunch the app. |
| "En attente du Mac (import ou export)…" | All is well: the app is waiting. | Start the export or restore from the Mac. |
| "Export : lot … prêt, en attente du Mac…" that no longer moves | The Mac is not fetching the batch: script stopped, cable unplugged. | Run the export again on the Mac. |

## Messages from the Mac app

| Message | Cause | What to do |
|---|---|---|
| "Xcode est introuvable : l'outil devicectl, fourni avec Xcode, sert à parler à l'iPhone. …" | Xcode is not installed, or was never opened. | Install Xcode, open it once, then click "Actualiser" (refresh). |
| "Aucun iPhone détecté. Branche-le avec son câble, déverrouille-le et accepte « Faire confiance à cet ordinateur », puis actualise." | No paired iPhone can be reached. | Connect it with its cable, unlock it, accept "Trust This Computer", then refresh. |
| "Plusieurs appareils sont connectés : choisis celui à utiliser." | Several iPhones or iPads are visible. | Pick the right one in the "Appareil" (device) list. |
| "L'iPhone ne répond pas. Vérifie qu'il est branché et déverrouillé, puis actualise." | The iPhone is visible but does not answer the Mac. | Unlock it, replug the cable if needed, then refresh. |
| "L'app PhotoRestore n'a pas été trouvée sur cet iPhone. …" | The app is not installed, or you renamed it. | Install it ([Installation](installation.md)), or type its identifier in the "App sur l'iPhone" field and press Return. |
| "L'iPhone est verrouillé : déverrouille-le et ouvre PhotoRestore avant de lancer un transfert." | The iPhone is locked. | Unlock it, open PhotoRestore, then refresh. |
| "iPhone injoignable : …" during a transfer | The Mac can no longer reach the iPhone. | Check the cable, the lock and that the app is in the foreground. The transfer resumes by itself. |
| "L'app a été relancée sur l'iPhone : la demande est renvoyée." | PhotoRestore was closed and reopened during an export. | Nothing: the export restarts from the first unconfirmed batch. |
| "Lot … : la copie a échoué, nouvel essai…" | A copy from the iPhone failed. | Nothing: the script retries. Check the cable if it keeps happening. |
| "Lot … : impossible de le récupérer. Rien n'est perdu, relance l'export pour reprendre." | Five copy attempts failed for this batch. | Check the cable and the space on the drive, then run the export again. |
| "Export arrêté par l'app : …" | The iPhone app refused to go on (see below). | Read the reason that follows. |
| "Le transfert s'est arrêté sur une erreur (voir le journal). Relance la même action pour reprendre." | The script stopped. | Open "Journal détaillé" (detailed log): the last lines give the reason. |
| "Arrêté. Relance la même action sur le même dossier pour reprendre." | You clicked "Arrêter" (stop). | Run it again whenever you like. |
| "Le script … est absent de l'app : recompile-la depuis le dépôt complet." | The Mac app was built without the repository's scripts. | Build it again from the full project folder. |
| "Impossible de créer le dossier d'état de l'app." | The app could not write to `~/Library/Application Support/PhotoRestore/`. | Check permissions and free space on the Mac's disk. |

## During a restore

| What you see | Cause | What to do |
|---|---|---|
| `DEVICE manquant : …` or `BUNDLE_ID manquant : …` | The script does not know which iPhone or which app to target. | Create `config.local` ([Installation](installation.md#6-if-you-prefer-the-command-line)). |
| `Indique un dossier en argument ou définis SOURCE` | No folder given. | Give the folder as an argument. |
| `[batch] dossier introuvable : …` | The path does not exist (drive not mounted?). | Check the path. |
| `[batch] échec de la copie vers l'iPhone` | The copy failed: iPhone locked or unplugged, app not installed, wrong identifier, iPhone full. | Fix the cause, then run again: the script resumes at this batch. |
| `[batch] échec de l'envoi du manifeste` | Same, right after the files were copied. | Run again. |
| The script stays on `copie terminée, import en cours sur l'iPhone…` | The app is not in the foreground, or the iPhone locked: the import is paused. | Unlock the iPhone and reopen PhotoRestore. The script waits with no time limit. |
| `[batch] déjà fait, sauté` when you want to send it again | The script kept this batch's summary. | Delete `state/<batch>.json`. In the Mac app, uncheck "Reprendre une restauration interrompue". |
| A batch is skipped although it was never sent | Another folder with the same name was restored before. | Rename the folder, or delete `state/<batch>.json`. |
| Everything is imported twice | The app does not have full access: no duplicate detection. | Grant full access, then merge in the "Duplicates" album in Photos. |
| Some photos are duplicated despite full access | They were renamed, redated or converted since. | See [the duplicate rule](albums-favorites-duplicates.md#when-in-doubt-the-app-imports). |
| Albums and favorites do not come back | The folder does not come from a PhotoRestore export, or the app lacks full access. | See [Albums and favorites](albums-favorites-duplicates.md#albums-and-favorites). |
| A Live Photo comes back as two items | iOS rejected the pair (`brokenLivePairs` in the summary). | Nothing to do: the photo and the video are both there, separately. |

### A file failed

The batch summary gives its name under `failed`, and the app's log has a line "ÉCHEC <name> : <reason given by iOS>".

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
| `Option inconnue : …`, `Valeur numérique attendue : …`, `Date illisible : … (attendu AAAA-MM-JJ)`, `--lot-size et --lot-count doivent être supérieurs à 0`, `Indique le dossier de destination` | The command is malformed (unknown option, number expected, unreadable date, sizes must be above 0, destination missing). | See the [options](export.md#options), or `./export.sh --help`. |
| `iPhone injoignable (verrouillé, débranché, ou app non installée ?). Nouvel essai dans 10 s…` | The script cannot deliver its request. | Check the cable, the lock, that the app is installed, and the identifiers. The script retries by itself. |
| `[batch] iPhone injoignable, en attente…` | The link dropped during the export. | Same. The script resumes by itself. |
| `[batch] l'app a été relancée, demande renvoyée…` | PhotoRestore was closed and reopened. | Nothing. |
| `[batch] N fichiers reçus au lieu de M` or `fichier manquant ou de mauvaise taille : …` | A batch was copied incompletely. | Nothing: the script copies the batch again, up to five attempts. |
| `[batch] impossible de récupérer ce lot. Rien n'est perdu : relance le script pour reprendre.` | Five attempts failed. | Check the cable and the space at the destination, then run again. |
| `[batch] accusé de réception non envoyé, nouvel essai dans 10 s…` | The batch was received, but the Mac cannot tell the iPhone. | Check the link. The script retries. |
| `Export arrêté par l'app : L'app n'a pas l'accès complet aux photos (Réglages > PhotoRestore > Photos).` | Without full access, the app cannot read the library. | Grant full access, relaunch the app, then the export. |
| `Export arrêté par l'app : Plus assez de place libre sur l'iPhone pour préparer un lot (il faut au moins 500 Mo).` | The iPhone is too full to prepare a batch (at least 500 MB needed). | Free up space on the iPhone, then run again. This case has not been tested in real conditions. |
| `ATTENTION : … ne fait pas …. Relance le script pour compléter.` | The final count does not add up. | Run the script again to the same folder. |
| The script stops moving, with no message | The app is not in the foreground, or the iPhone locked. | Unlock the iPhone and reopen PhotoRestore. |

### Some items failed

The details are in `.photorestore/failed.txt`, in the destination folder: identifier, name, reason. Possible reasons:

| Reason | Meaning |
|---|---|
| `pas de fichier d'origine` | The item has no readable original file in the library. |
| `aucune donnée reçue pendant 120 s (original dans iCloud et réseau absent ?)` | The original is in iCloud and could not be downloaded. Connect the iPhone to the Internet and run again. |
| `impossible de créer le fichier` | The app could not write to its folder (iPhone full?). |
| Any other text | The error iOS returned for that item. |

Failed items are **retried on every new run** of the export to the same folder.

## Reading the iPhone app's log

The app keeps a log, `log.txt`, in its folder. Each line starts with the date and time (in UTC).

**On the iPhone:** Files app > On My iPhone > PhotoRestore. You will see `log.txt` and the `failed` folder there.

**From the Mac:**

```sh
xcrun devicectl device copy from --device "<iPhone identifier>" \
  --domain-type appDataContainer --domain-identifier "<app identifier>" \
  --source Documents/log.txt --destination ./log.txt
```

What it contains:

| Line | Meaning |
|---|---|
| `Photothèque analysée : N éléments en S s` | Analysis done before a batch. |
| `Lot … : N éléments, M fichiers ignorés, détection des doublons active` (or `inactive`) | Start of a batch. |
| `Doublon sauté : …` | File already present, not imported. |
| `… : même nom qu'un élément de la photothèque, mais date, dimensions ou durée différentes. Importé.` | Same name, but not the same item: imported. |
| `ÉCHEC … : …` | File rejected by iOS, with the reason. |
| `Paire Live Photo refusée pour … : …` | The pair was imported as two separate items. |
| `Album créé : …`, `Album « … » : N éléments ajoutés` | Albums being restored. |
| `Favoris non remis : …`, `Album « … » non complété : …` | iOS refused a change; the reason follows. |
| `Lot … terminé : …` | Batch summary. |
| `Export demandé : …`, `Export, lot … : …`, `ÉCHEC export … : …`, `Export terminé : …` | Progress of an export. |
| `Export refusé : accès complet aux photos non accordé` | See above. |
| `Demande d'export illisible, ignorée` | The Mac's request arrived damaged. Run the export again. |

## If none of this matches

See [Getting help](help.md): how to ask your question, and what to put in it.
