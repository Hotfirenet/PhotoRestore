[English](../en/installation.md) · [Sommaire](README.md)

# Installation

## Avant de commencer : deux façons d'obtenir les apps

**1. Les apps officielles.** La voie simple : l'app iPhone par l'App Store ou TestFlight, l'app Mac en téléchargement signé. **Elles ne sont pas encore publiées : c'est à venir.**

**2. Compiler toi-même.** C'est la seule voie disponible aujourd'hui, et c'est ce que décrit cette page. C'est aussi la voie à garder si tu es méfiant : PhotoRestore lit toute ta photothèque, et ne pas vouloir confier ça à une app compilée par quelqu'un d'autre est une position tout à fait raisonnable. Le code est ouvert (licence MIT) : tu peux le lire, forker le dépôt, et installer exactement ce que tu as lu.

Rien ne quitte l'iPhone et le Mac, et tu peux le vérifier dans le code : l'app iPhone ne contacte aucun serveur, et les scripts ne font que copier des fichiers entre le Mac et l'iPhone. Seule exception, qui ne sort rien de chez toi : pendant un export, iOS peut télécharger depuis ton iCloud un original qui n'est plus stocké sur l'iPhone.

Il y a deux apps à compiler : celle de l'iPhone (obligatoire) et celle du Mac (facultative, elle évite la ligne de commande).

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

L'app est signée localement, pour ton Mac seulement. Elle ne dispense pas de Xcode : c'est lui qui fournit `devicectl`, l'outil qui parle à l'iPhone.

À l'ouverture, elle liste les iPhone connectés et retrouve seule l'identifiant de l'app PhotoRestore installée dessus. Tu n'as rien à configurer. Quand elle affiche « Prêt. Garde l'iPhone déverrouillé, avec PhotoRestore ouverte au premier plan. », tu peux passer à l'[export](export.md) ou à la [restauration](restore.md).

## 6. Si tu préfères la ligne de commande

Les scripts ont besoin de connaître ton iPhone et ton app. Crée un fichier `config.local` à côté d'eux (git l'ignore) :

```sh
DEVICE="<identifiant de l'iPhone>"
BUNDLE_ID="<identifiant d'app unique>"
```

Tu peux aussi passer ces deux valeurs en variables d'environnement.

## En cas de souci

Voir [Dépannage](troubleshooting.md).
