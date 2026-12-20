# Restaurer vers l'iPhone

[English](../en/restore.md) · [Sommaire](README.md)

La restauration remet un dossier de photos et de vidéos dans la photothèque de l'iPhone, à leur date d'origine. **Rien n'est modifié ni supprimé dans le dossier source.**

La restauration passe par le Wi-Fi ou par le câble, au choix : voir [Choisir la liaison](installation.md#6-choisir-la-liaison-wi-fi-ou-câble).

## Quel dossier peut-on restaurer ?

- **Un dossier produit par l'[export](export.md)** de PhotoRestore. Les albums (avec leurs dossiers) et les favoris reviennent aussi.
- **N'importe quel dossier de photos** : une sauvegarde extraite d'un iPhone (`100APPLE`, `101APPLE`…), les photos d'un autre téléphone, un dossier rangé à la main. Les photos reviennent à leur date, sans albums ni favoris.

Le dossier est découpé en **lots** :

- s'il contient des sous-dossiers, **chaque sous-dossier est un lot** ;
- sinon, le dossier lui-même est un seul lot.

Mets les fichiers directement dans le dossier du lot, pas dans des sous-dossiers plus profonds.

## Ce que devient chaque fichier

| Fichiers | Résultat |
|---|---|
| Une image et un `.mov` du même nom dans le même dossier (`IMG_1234.HEIC` + `IMG_1234.MOV`) | Une Live Photo. Si iOS refuse la paire, les deux fichiers sont importés séparément. |
| Une image seule (HEIC, HEIF, JPG, JPEG, PNG, WEBP, GIF, AVIF, TIF, TIFF, DNG) | Une photo |
| Une vidéo seule (MOV, MP4, M4V) | Une vidéo |
| Tout autre fichier (`.AAE`, etc.) | Ignoré |

**La date** est celle enregistrée dans le fichier (EXIF pour une image, métadonnées pour une vidéo). Si le fichier n'en a pas, comme une capture d'écran, l'app utilise la date de modification du fichier sur le Mac. Pour un dossier issu d'un export PhotoRestore, c'est la date exacte notée à l'export qui est remise.

**Ce qui est déjà sur l'iPhone n'est pas importé une seconde fois**, à condition d'avoir donné l'accès complet aux photos. Voir [Albums, favoris et doublons](albums-favorites-duplicates.md).

## Avant de lancer

- L'app PhotoRestore est [installée](installation.md) sur l'iPhone.
- L'iPhone est **déverrouillé**, avec PhotoRestore **ouverte au premier plan**, branché au Mac ou sur le même Wi-Fi que lui. Si l'app passe en arrière-plan ou si l'iPhone se verrouille, l'import se met en pause. Cela vaut pour tous les iPhone : la restauration ne se poursuit pas en arrière-plan.
- L'iPhone a assez de **place libre** pour les photos à remettre.

## Conseil : commence petit

Fais d'abord un essai avec un dossier de quelques fichiers, de chaque type si possible (photo, Live Photo, vidéo, capture d'écran). Vérifie dans Photos que les dates et les Live Photos sont correctes. Puis envoie le reste.

## Avec l'app Mac

1. Ouvre **PhotoRestoreMac** et choisis la liaison. En Wi-Fi, saisis le code affiché sur l'iPhone et clique sur « Vérifier ». Attends un message qui commence par « Prêt. »
2. Clique sur **« Restaurer vers l'iPhone… »**.
3. Choisis le dossier, puis **« Restaurer ce dossier »**.

La fenêtre affiche le lot en cours, une barre de progression et ces compteurs :

| Compteur | Sens |
|---|---|
| Lots traités / Lots à traiter | Avancement. |
| Lots déjà faits, sautés | Lots terminés lors d'une restauration précédente (reprise). |
| Photos, Live Photos, Vidéos | Ce qui a été ajouté à la photothèque. |
| Doublons sautés | Ce qui était déjà sur l'iPhone. |
| Échecs | Fichiers qu'iOS a refusés. |
| Fichiers ignorés | Fichiers qui ne sont ni des images ni des vidéos. |

**« Arrêter »** interrompt la restauration ; relancer la même action sur le même dossier la reprend.

### La case « Reprendre une restauration interrompue »

Elle est cochée par défaut. L'app Mac retient, pour chaque iPhone et chaque dossier, les lots déjà terminés, et ne les renvoie pas.

**Décoche-la pour tout renvoyer**, par exemple si l'iPhone a été effacé depuis, ou si tu veux rejouer un export pour remettre les albums. Ce qui est déjà sur l'iPhone reste sauté comme doublon.

Cette mémoire est rangée dans `~/Library/Application Support/PhotoRestore/`.

## Avec le script

```sh
# Un dossier complet : un lot par sous-dossier
./restore.sh ~/Photos-iPhone

# Seulement certains dossiers, chacun étant un lot
./restore.sh ~/Photos-iPhone/100APPLE ~/Photos-iPhone/101APPLE
```

Par le câble, le script a besoin de `DEVICE` et `BUNDLE_ID` ; par le Wi-Fi, de trois variables d'environnement. Voir [Installation](installation.md#7-si-tu-préfères-la-ligne-de-commande). Tu peux aussi mettre `SOURCE="<dossier>"` dans `config.local` : le script l'utilise quand tu ne donnes aucun argument.

Pour chaque lot, il affiche des lignes de cette forme (les nombres sont un exemple) :

```
[100APPLE] envoi de 830 fichiers (3,1G)… 15:41:50
[100APPLE] copie terminée, import en cours sur l'iPhone… 15:43:02
[100APPLE] terminé 15:45:10 : {"batch":"100APPLE","total":505,"photos":120,…}
```

La dernière ligne est le bilan du lot :

| Champ | Sens |
|---|---|
| `total` | Éléments trouvés dans le lot (une Live Photo compte pour un). |
| `photos`, `livePhotos`, `videos` | Éléments ajoutés à la photothèque. |
| `duplicates` | Éléments déjà présents, sautés. |
| `skipped` | Fichiers ignorés (ni image ni vidéo). |
| `failed` | Noms des fichiers qu'iOS a refusés. |
| `brokenLivePairs` | Paires image + vidéo qu'iOS n'a pas acceptées comme Live Photo ; les deux fichiers ont été importés séparément. |
| `metadata` | « appliquées » ou « ignorées » pour un lot issu d'un export ; absent sinon. |
| `favorites`, `albumEntries`, `albumsCreated` | Favoris marqués, ajouts à des albums, albums créés. |

### Reprise avec le script

Le bilan de chaque lot terminé est gardé dans `state/<lot>.json`, à côté du script. Relancé, le script saute ces lots (« déjà fait, sauté ») et reprend au premier lot non terminé.

Pour renvoyer un lot, supprime son fichier dans `state/`.

Attention : le lot est reconnu par le **nom de son dossier**. Deux dossiers différents portant le même nom sont pris pour le même lot. Renomme l'un des deux, ou supprime le fichier correspondant dans `state/`.

## Les fichiers refusés par iOS

Un fichier qu'iOS refuse d'importer n'arrête pas la restauration. Il est compté dans les échecs, noté dans le journal de l'app, et déplacé dans le dossier `failed/<lot>/` de l'app sur l'iPhone. L'original reste intact sur le Mac.

Voir [Dépannage](troubleshooting.md#un-fichier-est-en-échec) pour le retrouver et le renvoyer.

## Combien de temps ?

À titre d'exemple, une restauration de 17 751 fichiers (66 Go) en 16 lots, par câble, sur un iPhone 14, a pris 57 minutes. Avant chaque lot, l'app relit la photothèque pour repérer les doublons : 24 secondes pour 13 600 éléments sur ce même iPhone.

## En cas de souci

Voir [Dépannage](troubleshooting.md#pendant-une-restauration).
