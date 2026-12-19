<p align="center">
  <img src="assets/banner.svg" alt="PhotoRestore" width="100%">
</p>

<p align="center">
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

Cette détection oblige l'app à *lire* la photothèque, d'où la demande d'**accès complet** au premier lancement. L'app ne lit que les noms, dates et dimensions ; rien ne quitte l'iPhone. Si l'accès complet est refusé ou limité à une sélection, il faut au moins « Ajouter des photos seulement » (Réglages > PhotoRestore > Photos) : l'app importe alors tout sans rien comparer, et l'indique à l'écran (« Détection des doublons : inactive »).

## Limites

- La détection des doublons est volontairement stricte : une photo déjà présente mais renommée, redatée ou réenregistrée dans un autre format ou une autre taille est ajoutée une seconde fois. L'album « Doublons » de Photos permet de fusionner ensuite. Les éléments de « Supprimés récemment » ne comptent pas comme présents.
- Les retouches faites sur l'iPhone d'origine (fichiers `.AAE`) ne sont pas réappliquées ; c'est la version présente dans la sauvegarde qui est importée.
- Les albums ne sont pas recréés.
- L'import se met en pause si l'app passe en arrière-plan ou si l'iPhone se verrouille. L'app empêche la mise en veille tant qu'elle est au premier plan.
- Les sous-dossiers d'un lot ne sont pas parcourus par le script : un lot est un dossier contenant directement les fichiers.

## Licence

MIT, voir [LICENSE](LICENSE).
