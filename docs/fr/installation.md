# Installation

[English](../en/installation.md) · [Sommaire](README.md)

## Avant de commencer : deux façons d'obtenir les apps

**1. Les apps officielles.** La voie simple : l'app iPhone par l'App Store ou TestFlight, l'app Mac en téléchargement signé. **Elles ne sont pas encore publiées : c'est à venir.**

**2. Compiler toi-même.** C'est la seule voie disponible aujourd'hui, et c'est ce que décrit cette page. C'est aussi la voie à garder si tu es méfiant : PhotoRestore lit toute ta photothèque, et ne pas vouloir confier ça à une app compilée par quelqu'un d'autre est une position tout à fait raisonnable. Le code est ouvert (licence MIT) : tu peux le lire, forker le dépôt, et installer exactement ce que tu as lu.

Rien ne quitte l'iPhone et le Mac, et tu peux le vérifier dans le code : l'app iPhone ne contacte aucun serveur sur Internet, et les scripts ne font que copier des fichiers entre le Mac et l'iPhone, par le câble ou par ton réseau local (connexion chiffrée, ouverte par un code affiché sur l'iPhone). Seule exception, qui ne sort rien de chez toi : pendant un export, iOS peut télécharger depuis ton iCloud un original qui n'est plus stocké sur l'iPhone.

Il y a deux apps à compiler : celle de l'iPhone (obligatoire) et celle du Mac (facultative, elle évite la ligne de commande).

Les deux apps et les scripts s'affichent en **français ou en anglais**, selon la langue du système : français si l'appareil est réglé en français, anglais dans tous les autres cas. Cette page cite les textes en français.

## 1. Préparer le Mac

1. Installe **Xcode** depuis l'App Store, puis ouvre-le une fois pour qu'il termine son installation.
2. Dans Xcode, va dans **Settings > Apple Accounts** et ajoute ton identifiant Apple. Un compte gratuit suffit.
3. Récupère le projet :

   ```sh
   git clone https://github.com/Hotfirenet/PhotoRestore.git
   cd PhotoRestore
   ```

   Si tu préfères compiler ta propre copie, forke d'abord le dépôt sur GitHub et clone ton fork.

## 2. Préparer l'iPhone

1. Branche l'iPhone au Mac avec son câble, déverrouille-le et accepte « Faire confiance à cet ordinateur ».
2. Active le **mode développeur** : Réglages > Confidentialité et sécurité > Mode développeur. L'iPhone redémarre.

   Si la ligne « Mode développeur » n'apparaît pas, ouvre Xcode avec l'iPhone branché, puis regarde à nouveau.

## 3. Installer l'app sur l'iPhone

Toutes les commandes se lancent dans le Terminal, depuis le dossier du projet.

1. Note l'**identifiant de ton iPhone** :

   ```sh
   xcrun devicectl list devices
   ```

2. Ouvre une fois `PhotoRestore.xcodeproj` dans Xcode, puis note l'**identifiant de ton équipe de signature** (`teamID`) :

   ```sh
   defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier
   ```

3. Choisis un **identifiant d'app unique**, à toi, par exemple `fr.monnom.photorestore`. Celui du projet, `com.example.PhotoRestore`, n'est qu'un exemple.

4. Compile et installe, **iPhone déverrouillé** :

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

5. Sur l'iPhone, fais **confiance à ton certificat** : Réglages > Général > VPN et gestion de l'appareil > ton identifiant Apple > Faire confiance. Sans cette étape, l'app refuse de s'ouvrir.

### L'app expire au bout de 7 jours

Avec un compte Apple gratuit, une app installée de cette façon cesse de s'ouvrir au bout de 7 jours. Tes photos ne sont pas touchées. Il suffit de refaire l'étape 4 pour la réinstaller.

## 4. Premier lancement et accès aux photos

Ouvre **PhotoRestore** sur l'iPhone. iOS demande l'accès aux photos. Choisis l'**accès complet**.

Ce que change ce choix :

| Ton choix | Restauration | Doublons, albums, favoris | Export |
|---|---|---|---|
| **Accès complet** | Oui | Oui | Oui |
| Accès limité, ou « Ajouter des photos seulement » | Oui | Non : tout est importé, même ce qui est déjà là | Non |
| Refus | Non | Non | Non |

Avec l'accès complet, l'app lit les noms, les dates, les dimensions, les albums et les favoris de ta photothèque, et les fichiers eux-mêmes pendant un export. Elle ne les envoie nulle part ailleurs que dans son propre dossier, où le Mac vient les chercher.

L'écran indique lequel des deux modes est actif :

- « Accès complet aux photos : doublons détectés, albums et favoris remis, export possible. »
- « Accès complet aux photos non accordé : tout est importé, même ce qui est déjà présent, sans albums ni favoris, et l'export est impossible. »

Tu peux changer d'avis plus tard dans Réglages > PhotoRestore > Photos, puis relancer l'app.

Quand tout est prêt, l'app affiche « En attente du Mac (import ou export)… ».

## 5. Installer l'app Mac (facultatif)

L'app Mac lance les scripts à ta place. Elle demande macOS 14 ou plus récent.

```sh
xcodebuild -project PhotoRestoreMac.xcodeproj -scheme PhotoRestoreMac -configuration Release \
  -derivedDataPath build build
open build/Build/Products/Release/PhotoRestoreMac.app
```

Ou ouvre `PhotoRestoreMac.xcodeproj` dans Xcode et clique sur ▶.

L'app est signée localement, pour ton Mac seulement. Une fois compilée, elle transfère en Wi-Fi sans Xcode. En liaison « Câble », elle a besoin de Xcode : c'est lui qui fournit `devicectl`, l'outil qui parle à l'iPhone.

Il reste à choisir comment le Mac et l'iPhone se parlent : c'est la section suivante.

## 6. Choisir la liaison, Wi-Fi ou câble

Les fichiers passent entre le Mac et l'iPhone de deux façons. Dans l'app Mac, c'est le réglage « Liaison », en haut de la fenêtre.

| | Wi-Fi | Câble |
|---|---|---|
| Xcode pour transférer | Non | Oui (outil `devicectl`) |
| Ce qu'il faut | Mac et iPhone sur le même réseau, et le code affiché par l'iPhone | iPhone branché ; l'app Mac retrouve seule l'iPhone et l'app |
| Débit mesuré (un fichier de 300 Mo) | environ 17 s, soit près de 17 Mo/s | environ 8 s, soit près de 37 Mo/s |

Ces débits viennent d'une seule installation (un iPhone 14 et un MacBook Pro sur le même réseau) : le Wi-Fi dépend beaucoup du réseau. Pour une grosse photothèque, le câble reste le plus sûr.

### En Wi-Fi

1. Mets le Mac et l'iPhone sur le **même réseau Wi-Fi**, et ouvre PhotoRestore sur l'iPhone. Au premier lancement, iOS demande l'accès au **réseau local** : accepte. macOS peut le demander aussi pour l'app Mac.
2. L'iPhone affiche « Code pour le Mac (Wi-Fi) » suivi d'un **code de 12 caractères** en trois groupes, du type `ABCD-2345-EFGH`. L'iPhone garde ce code d'un lancement à l'autre (dans son trousseau, hors des sauvegardes) : tu ne le saisis qu'une fois, et un transfert interrompu peut reprendre seul. Après la mise à jour vers la version 0.7.0, l'iPhone tire un nouveau code : saisis-le une fois sur le Mac. Le bouton « Nouveau code », juste dessous, en tire un autre après confirmation ; le Mac est alors refusé tant que tu n'as pas saisi le nouveau.
3. Dans l'app Mac, choisis **« Wi-Fi »** (c'est le choix par défaut). S'il y a plusieurs iPhone, choisis le tien dans « Appareil ». Saisis le code dans « Code affiché sur l'iPhone » : le champ le met en forme pendant la frappe (majuscules, tiret posé tout seul après chaque groupe de 4 caractères, 12 caractères au plus), avec ou sans tiret. Puis clique sur **« Vérifier »**.
4. Quand l'app Mac affiche « Prêt. Garde PhotoRestore ouverte au premier plan sur l'iPhone, écran allumé. », tu peux passer à l'[export](export.md) ou à la [restauration](restore.md). Sur l'iPhone, « En attente du Mac sur le Wi-Fi » devient « Mac connecté par le Wi-Fi » pendant les échanges.

L'iPhone doit rester déverrouillé, PhotoRestore au premier plan : iOS coupe le réseau d'une app qui passe à l'arrière-plan. C'est la règle pour une restauration et pour les iPhone d'avant iOS 26. Pour un export, sur iOS 26 et suivants, l'app peut demander à iOS de poursuivre hors de l'écran ; iOS peut refuser ou interrompre, et en cas de doute le premier plan reste la valeur sûre (voir [Exporter](export.md#utiliser-liphone-pendant-lexport)).

### Par le câble

1. Branche l'iPhone et déverrouille-le.
2. Dans l'app Mac, choisis **« Câble (avec Xcode) »**. Elle liste les iPhone connectés et retrouve seule l'identifiant de l'app PhotoRestore installée dessus (le champ « App sur l'iPhone » reste modifiable). Tu n'as rien à configurer.
3. Quand elle affiche « Prêt. Garde l'iPhone déverrouillé, avec PhotoRestore ouverte au premier plan. », tu peux passer à l'[export](export.md) ou à la [restauration](restore.md).

### Ce que vaut la protection du Wi-Fi

- L'app iPhone n'ouvre son service qu'à qui connaît le code (12 caractères, soit 60 bits). La connexion est **chiffrée**, avec une clé dérivée de ce code ; sans le bon code, aucune opération n'est possible.
- Une connexion enregistrée **ne peut pas être déchiffrée plus tard**, même si le code finit par être connu : chaque connexion utilise des clés éphémères.
- Quand un Mac demande un export, l'iPhone affiche l'alerte « Autoriser l'export ? » : il faut toucher « Autoriser », une fois par lancement de l'app iPhone. Connaître le code ne suffit donc pas à emporter ta photothèque. La restauration, elle, ne demande pas cet accord.
- Le service ne donne accès qu'au **dossier de travail de l'app** (les lots en transit), jamais directement à la photothèque. Il ne sait pas supprimer de fichier.
- Tout reste sur ton **réseau local** : aucun serveur extérieur n'intervient.
- **Limite à connaître.** Ce n'est pas un appairage aussi robuste que celui d'AirDrop. Quelqu'un qui se ferait passer pour ton iPhone sur le réseau pourrait obtenir de quoi essayer des codes hors ligne. Avec 60 bits et un calcul de clé volontairement lent (200 000 itérations par essai), c'est hors de portée en pratique. Utilise tout de même le Wi-Fi sur un réseau de confiance (chez toi), pas sur un Wi-Fi public.
- Les deux apps doivent être à la même version (0.8.0 ici) : une ancienne et une nouvelle ne se parlent pas, et le Mac affiche que le code est refusé.
- **Un code qui dure protège un peu moins qu'un code jetable** : plus il sert longtemps, plus quelqu'un a de temps pour le chercher. C'est le prix de la reprise automatique. Si tu as utilisé PhotoRestore sur un réseau que tu ne maîtrises pas, ou si quelqu'un a vu ton code, touche « Nouveau code ».

Ce qui n'a pas été essayé en Wi-Fi : une coupure du Wi-Fi en plein transfert, plusieurs iPhone sur le même réseau, un export complet. Le transfert avec un iPhone complètement débranché a été essayé sur quelques lots.

## 7. Si tu préfères la ligne de commande

**Par le câble** (le mode par défaut des scripts), ils ont besoin de connaître ton iPhone et ton app. Crée un fichier `config.local` à côté d'eux (git l'ignore) :

```sh
DEVICE="<identifiant de l'iPhone>"
BUNDLE_ID="<identifiant d'app unique>"
```

Tu peux aussi passer ces deux valeurs en variables d'environnement.

**Par le Wi-Fi**, les scripts se servent de l'app Mac compilée comme outil de copie. `DEVICE` et `BUNDLE_ID` ne servent alors pas ; il faut trois variables d'environnement :

```sh
export PHOTORESTORE_TRANSPORT=network
export PHOTORESTORE_COPY=build/Build/Products/Release/PhotoRestoreMac.app/Contents/MacOS/PhotoRestoreMac
export PHOTORESTORE_CODE=ABCD-2345-EFGH        # le code affiché sur l'iPhone
```

Les scripts écrivent leurs messages dans la langue du terminal, à défaut dans celle du Mac : français, ou anglais dans tous les autres cas. Pour forcer une langue, ajoute `PHOTORESTORE_LANG=fr` ou `PHOTORESTORE_LANG=en`.

S'il y a plusieurs iPhone sur le réseau, ajoute `PHOTORESTORE_PEER` avec le nom de celui à utiliser ; cette commande affiche les noms trouvés :

```sh
"$PHOTORESTORE_COPY" --copy list
```

Avant de commencer, les scripts vérifient l'iPhone et le code. Un code faux est signalé au bout d'une dizaine de secondes.

## En cas de souci

Voir [Dépannage](troubleshooting.md).
