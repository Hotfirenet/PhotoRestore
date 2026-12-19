<p align="center">
  <img src="assets/banner.svg" alt="PhotoRestore" width="100%">
</p>

<p align="center">
  <a href="https://github.com/Hotfirenet/PhotoRestore/actions/workflows/build.yml"><img src="https://github.com/Hotfirenet/PhotoRestore/actions/workflows/build.yml/badge.svg" alt="Compilation"></a>
  <img src="https://img.shields.io/badge/iOS-17%2B-009EE0" alt="iOS 17+">
  <img src="https://img.shields.io/badge/Swift-5-007AAD" alt="Swift 5">
  <img src="https://img.shields.io/badge/macOS-Xcode-1D4D60" alt="macOS, Xcode">
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-MIT-2EA44F" alt="Licence MIT"></a>
</p>

<p align="center"><b>Français</b> · <a href="README.en.md">English</a></p>

# PhotoRestore

Remettre dans la photothèque d'un iPhone des photos et vidéos sauvegardées sur un Mac ou un disque externe, **par le câble, sans iCloud et sans logiciel payant**.

Contrairement à la synchronisation du Finder, les photos reviennent dans la vraie pellicule :

- à leur date d'origine ;
- avec les **Live Photos reconstituées** (`IMG_1234.HEIC` + `IMG_1234.MOV` redeviennent une seule Live Photo) ;
- supprimables et modifiables normalement depuis l'iPhone ;
- **sans doublon** : ce qui est déjà dans la photothèque est sauté.

Et dans l'autre sens, il sait aussi **sortir les photos de l'iPhone** vers le Mac, avec leurs **albums** et leurs **favoris** : voir [Export depuis l'iPhone](#export-depuis-liphone).

## Comment ça marche

iOS ne laisse pas écrire dans la photothèque depuis un ordinateur. Le projet contourne ça en deux morceaux :

1. **Une mini-app iOS** (`PhotoRestore/`) qui surveille son dossier `Documents/inbox` et enregistre ce qu'elle y trouve dans la photothèque avec l'API officielle PhotoKit. Elle demande l'accès complet aux photos pour repérer celles qui sont déjà là ; le droit d'*ajouter* des photos lui suffit pour importer, sans détection des doublons.
2. **Un script côté Mac** (`restore.sh`) qui envoie les fichiers dans le dossier de l'app avec `xcrun devicectl`, un dossier à la fois, et attend que l'app ait fini avant d'envoyer le suivant.

L'envoi par lots évite d'avoir besoin du double de la place sur l'iPhone : chaque fichier est déplacé dans la photothèque puis disparaît du dossier de l'app.

## Prérequis

- Un Mac avec **Xcode** (testé avec Xcode 27.3).
- Un **identifiant Apple** ajouté dans Xcode (Settings > Apple Accounts). Un compte gratuit suffit ; l'app expire alors au bout de 7 jours, ce qui laisse largement le temps.
- Un iPhone relié par câble, avec le **mode développeur** activé (Réglages > Confidentialité et sécurité > Mode développeur). Testé sur un iPhone 14 sous iOS 27.2.
- Assez d'espace libre sur l'iPhone pour les photos à restaurer.

## Installation de l'app

1. Récupérer l'identifiant de l'iPhone :

   ```sh
   xcrun devicectl list devices
   ```

2. Ouvrir une fois `PhotoRestore.xcodeproj` dans Xcode, puis récupérer l'identifiant de son équipe de signature (`teamID`) :

   ```sh
   defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier
   ```

3. Choisir un identifiant d'app **unique** (par exemple `fr.monnom.photorestore`), puis compiler et installer, iPhone déverrouillé :

   ```sh
   DEVICE="<identifiant de l'iPhone>"
   TEAM="<teamID>"
   BUNDLE_ID="<identifiant d'app unique>"

   xcodebuild -project PhotoRestore.xcodeproj -scheme PhotoRestore -configuration Debug \
     -destination "id=$DEVICE" -derivedDataPath build -allowProvisioningUpdates \
     DEVELOPMENT_TEAM="$TEAM" PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" build

   xcrun devicectl device install app --device "$DEVICE" \
     build/Build/Products/Debug-iphoneos/PhotoRestore.app
   ```

4. Sur l'iPhone : Réglages > Général > **VPN et gestion de l'appareil** > faire confiance à son certificat de développeur.
5. Ouvrir **PhotoRestore** et autoriser l'**accès complet** aux photos (voir [Détection des doublons](#détection-des-doublons)). L'app affiche « En attente d'un lot envoyé depuis le Mac… ».

## App Mac (sans ligne de commande)

Le dépôt contient aussi une petite app macOS, `PhotoRestoreMac`, qui lance les deux scripts à ta place : un bouton « Exporter depuis l'iPhone… », un bouton « Restaurer vers l'iPhone… », le choix du dossier, la progression et le bilan. Elle ne fait rien de plus que les scripts, qu'elle embarque et exécute tels quels.

Elle ne dispense pas du reste : **Xcode reste nécessaire** (c'est lui qui fournit `devicectl`, l'outil qui parle à l'iPhone), et l'app iPhone s'installe toujours comme décrit ci-dessus.

Pour la compiler (macOS 14 ou plus récent) :

```sh
xcodebuild -project PhotoRestoreMac.xcodeproj -scheme PhotoRestoreMac -configuration Release \
  -derivedDataPath build build
open build/Build/Products/Release/PhotoRestoreMac.app
```

Ou ouvrir `PhotoRestoreMac.xcodeproj` dans Xcode et cliquer sur ▶. L'app est signée localement, pour ton Mac seulement.

À l'ouverture, elle liste les iPhone connectés et retrouve seule l'identifiant de l'app PhotoRestore installée dessus (le champ reste modifiable). Il n'y a pas besoin de `config.local`. Pendant un transfert, le Mac ne se met pas en veille ; « Arrêter » interrompt le transfert, et relancer la même action sur le même dossier le reprend.

Pour une restauration, l'app retient les lots terminés par iPhone et par dossier, dans `~/Library/Application Support/PhotoRestore/`. Décoche « Reprendre une restauration interrompue » pour tout renvoyer : ce qui est déjà sur l'iPhone reste sauté comme doublon.

## Restauration

Créer un fichier `config.local` à côté du script (il est ignoré par git) :

```sh
DEVICE="<identifiant de l'iPhone>"
BUNDLE_ID="<identifiant d'app unique>"
```

Puis lancer, en gardant l'app **ouverte au premier plan** et l'iPhone déverrouillé :

```sh
# Une sauvegarde complète : un lot par sous-dossier (100APPLE, 101APPLE…)
./restore.sh "/Volumes/MonDisque/Photos iPhone"

# Ou seulement certains dossiers
./restore.sh /chemin/vers/100APPLE /chemin/vers/101APPLE
```

Conseil : commencer par un petit dossier de quelques photos, et vérifier dans Photos que les dates et les Live Photos sont correctes avant d'envoyer le reste.

Le script affiche le bilan de chaque lot (photos, Live Photos, vidéos, doublons sautés, échecs) et le garde dans `state/<lot>.json`. Il peut être relancé après une interruption : les lots déjà terminés sont sautés. **Rien n'est modifié ni supprimé dans le dossier source.**

## Export depuis l'iPhone

Le chemin inverse existe aussi : `export.sh` récupère sur le Mac les originaux de la photothèque, sans sauvegarde Finder ni iCloud. C'est la même app qui s'en charge, et elle a besoin de l'**accès complet** aux photos.

```sh
./export.sh /Volumes/MonDisque/ExportiPhone

# Pour essayer sur quelques éléments d'abord
./export.sh --limit 50 /Volumes/MonDisque/ExportiPhone

# Seulement ce qui a été pris à partir d'une date
./export.sh --since 2024-01-01 /Volumes/MonDisque/ExportiPhone
```

L'app parcourt la photothèque de l'élément le plus ancien au plus récent et dépose les fichiers d'origine par lots dans son dossier ; le script copie chaque lot, vérifie le nombre de fichiers et la taille de chacun, puis accuse réception : l'app supprime alors le lot de l'iPhone et prépare le suivant. Il n'y a jamais qu'un lot en transit, de 1 Go ou 500 éléments au plus par défaut (`--lot-size` en Mo, `--lot-count`), et l'app garde 500 Mo de libres sur l'iPhone.

Le dossier obtenu contient un sous-dossier par lot (`export-AAAAMMJJ-0001`, `-0002`…), et **se restaure tel quel avec `restore.sh`**. Chaque lot porte un fichier `photorestore.json` qui décrit ses éléments : fichiers, date de prise de vue, **favori**, masqué, et **albums** de l'utilisateur. À la restauration, l'app s'en sert pour remettre la date exacte, les favoris, l'état masqué et les albums (un album du même nom est réutilisé, sinon il est créé). Un élément déjà présent n'est pas réimporté, mais il est quand même rangé dans ses albums et marqué favori : on peut donc rejouer un export sur un iPhone déjà restauré pour récupérer les albums. Rien n'est jamais retiré d'un album ni des favoris.

Ce qui est prévu pour les grosses photothèques :

- **Rien n'est chargé en mémoire.** Les fichiers sont écrits au fil de l'eau, et l'app ne garde que des identifiants.
- **Reprise.** La liste de ce qui est reçu et vérifié est tenue dans `<destination>/.photorestore/done.txt`. Après une coupure (câble, app fermée, Mac en veille), relancer la même commande reprend au premier lot non confirmé. Si l'app est relancée pendant que le script attend, il s'en aperçoit et renvoie sa demande.
- **Un élément illisible n'arrête rien.** Il est noté dans `<destination>/.photorestore/failed.txt` et dans le journal de l'app, et sera retenté au lancement suivant.
- **Originaux restés dans iCloud** (« Optimiser le stockage de l'iPhone ») : l'app les télécharge. Si plus rien n'arrive pendant 2 minutes, l'élément est noté en échec et l'export continue.
- **Bilan.** À la fin, le script affiche le nombre d'éléments de la photothèque, reçus, déjà reçus et en échec, et dit si le compte est bon.

Ce qui n'est pas exporté : les retouches faites sur l'iPhone (c'est l'original qui part, et le fichier `photorestore.json` signale les éléments retouchés), les albums partagés, les dossiers d'albums (seul le nom de l'album est gardé) et les albums vides.

## Ce que fait l'app avec chaque fichier

| Fichiers | Résultat |
|---|---|
| Image + `.mov` du même nom dans le même dossier | Une Live Photo. Si iOS refuse la paire, les deux fichiers sont importés séparément. |
| Image seule (HEIC, JPG, PNG, WEBP, GIF, AVIF, TIFF, DNG) | Une photo |
| Vidéo seule (MOV, MP4, M4V) | Une vidéo |
| Autres fichiers (`.AAE`, etc.) | Ignorés |

La date est celle enregistrée dans le fichier (EXIF ou métadonnées vidéo). Pour les fichiers qui n'en ont pas, comme les captures d'écran, l'app utilise la date de modification du fichier d'origine, transmise par le script.

Les fichiers qu'iOS refuse d'importer sont déplacés dans `Documents/failed/` de l'app, et un journal est tenu dans `Documents/log.txt`. Les deux sont visibles dans l'app Fichiers de l'iPhone (Sur mon iPhone > PhotoRestore).

## Détection des doublons

Avant chaque lot, l'app relit la liste des éléments de la photothèque (« Analyse de la photothèque… », 24 secondes pour 13 600 éléments sur un iPhone 14). Un fichier déjà présent n'est pas importé : il est retiré du dossier de l'app, noté dans `log.txt` (« Doublon sauté ») et compté dans le champ `duplicates` du bilan. On peut donc relancer un lot interrompu, ou restaurer sur un iPhone qui a déjà une partie des photos.

Un fichier est considéré comme déjà présent seulement si **tout** concorde avec un élément de la photothèque :

- le nom d'origine, extension comprise (pour une Live Photo, celui de l'image et celui de la vidéo) ;
- la date de prise de vue, à la seconde près. L'EXIF des photos ne dit pas toujours dans quel fuseau l'heure est exprimée : l'app accepte donc un écart qui soit un décalage horaire possible (multiple exact de 15 minutes, 14 h au plus), et rien d'autre ;
- les dimensions en pixels pour une image, la durée pour une vidéo, sauf si l'élément a été retouché sur l'iPhone.

Une exception : pour certaines images, reçues par messagerie par exemple, Photos n'enregistre pas le nom du fichier mais un identifiant technique (`34869bea-….jpg`). L'app les reconnaît alors par leur date exacte et leurs dimensions, uniquement parmi les éléments ainsi nommés.

Le nom seul ne suffit pas, car les compteurs `IMG_1234` des iPhone repartent de zéro et se recoupent d'un appareil à l'autre. Dans le doute, l'app importe : mieux vaut un doublon qu'une photo manquante.

Cette détection oblige l'app à *lire* la photothèque, d'où la demande d'**accès complet** au premier lancement. L'app ne lit que les noms, dates et dimensions ; rien ne quitte l'iPhone. Si l'accès complet est refusé ou limité à une sélection, il faut au moins « Ajouter des photos seulement » (Réglages > PhotoRestore > Photos) : l'app importe alors tout sans rien comparer, sans remettre albums ni favoris, et l'indique à l'écran.

## Limites

- La détection des doublons est volontairement stricte : une photo déjà présente mais renommée, redatée ou réenregistrée dans un autre format ou une autre taille est ajoutée une seconde fois. L'album « Doublons » de Photos permet de fusionner ensuite. Les éléments de « Supprimés récemment » ne comptent pas comme présents.
- Les retouches faites sur l'iPhone d'origine (fichiers `.AAE`) ne sont pas réappliquées ; c'est la version présente dans la sauvegarde qui est importée.
- Les albums et les favoris ne sont remis que si le dossier vient de `export.sh` (fichiers `photorestore.json`) et si l'app a l'accès complet aux photos. Une sauvegarde faite autrement ne les contient pas.
- L'import se met en pause si l'app passe en arrière-plan ou si l'iPhone se verrouille. L'app empêche la mise en veille tant qu'elle est au premier plan.
- Les sous-dossiers d'un lot ne sont pas parcourus par le script : un lot est un dossier contenant directement les fichiers.

## Licence

MIT, voir [LICENSE](LICENSE).
