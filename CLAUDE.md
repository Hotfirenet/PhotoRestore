# PhotoRestore

Outil pour remettre des photos sauvegardées dans la photothèque d'un iPhone par câble, sans iCloud. Voir `README.md` pour l'usage.

## Structure

- `PhotoRestore/` : app iOS en SwiftUI.
  - `PhotoRestoreApp.swift` : point d'entrée et écran unique.
  - `Importer.swift` : `Importer` (état affiché, sur le MainActor) et `Worker` (actor qui traite les lots et écrit dans la photothèque via PhotoKit).
- `PhotoRestore.xcodeproj/` : projet écrit à la main, avec un groupe synchronisé sur le dossier `PhotoRestore/`. Un nouveau fichier Swift déposé dans ce dossier est compilé sans toucher au `.pbxproj`.
- `restore.sh` : script zsh côté Mac, qui envoie les lots avec `xcrun devicectl` et attend le résultat.
- `assets/` : logo, bannière et image d'aperçu. Les SVG sont la source ; `social-preview.png` en est un rendu.

## Protocole entre le script et l'app

Tout passe par le dossier `Documents/` de l'app :

1. Le script copie un dossier dans `inbox/<lot>/`.
2. Il copie ensuite `inbox/<lot>.ready`, un manifeste `nom<TAB>epoch` par ligne. Ce fichier part en dernier : c'est le signal que le lot est complet.
3. L'app importe le lot, puis écrit `done/<lot>.json` (un `BatchResult`) et supprime le lot et son manifeste.
4. Le script attend l'apparition de `done/<lot>.json` et le range dans `state/`.

Les fichiers refusés par iOS vont dans `failed/<lot>/`, le journal dans `log.txt`. Si ce protocole change, modifier l'app et le script ensemble.

## Compiler

Vérifier que le code compile, sans signature ni appareil :

```sh
xcodebuild -project PhotoRestore.xcodeproj -scheme PhotoRestore -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
```

Pour compiler signé et installer sur un iPhone, suivre le README : l'équipe de signature et l'identifiant de l'app se passent en ligne de commande (`DEVELOPMENT_TEAM`, `PRODUCT_BUNDLE_IDENTIFIER`), ils ne sont pas écrits dans le projet.

Il n'y a pas de tests automatisés. Un changement dans l'import se valide sur un vrai iPhone avec un petit lot de quelques fichiers de chaque type, en contrôlant dans Photos les dates et les Live Photos.

## Règles

- **Le dépôt est public.** Ne jamais y mettre d'identifiant d'appareil, d'identifiant d'équipe Apple, d'adresse e-mail ni de chemin personnel. Ces valeurs vivent dans `config.local`, ignoré par git, comme `state/`.
- L'identifiant d'app du projet reste l'exemple `com.example.PhotoRestore`.
- Réinstaller l'app pendant un import l'interrompt. Ne pas le faire tant que `restore.sh` tourne.
- `restore.sh` ne doit jamais modifier ni supprimer quoi que ce soit dans le dossier source.
- Ne pas réécrire `restore.sh` en place pendant qu'il tourne : écrire à côté puis remplacer avec `mv`.
- L'interface de l'app, les commentaires et les messages de commit sont en français.
- `README.md` (français) et `README.en.md` (anglais) doivent rester synchronisés : toute modification de l'un se reporte dans l'autre.
- Swift reste en mode langage 5 (`SWIFT_VERSION = 5.0`), cible iOS 17.
