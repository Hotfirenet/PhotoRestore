# Exporter depuis l'iPhone

[English](../en/export.md) · [Sommaire](README.md)

L'export copie sur le Mac les **fichiers d'origine** de la photothèque, avec leurs albums et leurs favoris. Il ne modifie jamais la photothèque de l'iPhone.

L'export passe par le Wi-Fi ou par le câble, au choix : voir [Choisir la liaison](installation.md#6-choisir-la-liaison-wi-fi-ou-câble).

## Avant de lancer

- L'app PhotoRestore est [installée](installation.md) sur l'iPhone, avec l'**accès complet** aux photos. Sans lui, l'export est impossible.
- L'iPhone est **déverrouillé**, avec PhotoRestore **ouverte au premier plan**, branché au Mac ou sur le même Wi-Fi que lui. L'app empêche l'iPhone de se mettre en veille tant qu'elle est à l'écran. C'est la valeur sûre ; sur iOS 26 et suivants, l'export peut aussi continuer en arrière-plan (voir [Utiliser l'iPhone pendant l'export](#utiliser-liphone-pendant-lexport)).
- La destination a assez de place pour toute la photothèque.
- Il reste au moins **500 Mo de libres sur l'iPhone** : l'app y prépare chaque lot avant que le Mac ne vienne le chercher.

## Avec l'app Mac

1. Ouvre **PhotoRestoreMac** et choisis la liaison. En Wi-Fi, saisis le code affiché sur l'iPhone et clique sur « Vérifier ». Attends un message qui commence par « Prêt. »
2. Clique sur **« Exporter depuis l'iPhone… »**. En Wi-Fi comme par le câble, l'iPhone affiche alors l'alerte « Autoriser l'export ? » : touche **« Autoriser »**. Il suffit de le faire une fois par lancement de l'app iPhone. Si tu touches « Refuser », l'export reste refusé jusqu'à ce que tu fermes puis rouvres l'app iPhone.
3. Choisis le dossier de destination (tu peux en créer un), puis **« Exporter ici »**.

Pendant l'export, la fenêtre affiche l'état en cours, une barre de progression et ces compteurs :

| Compteur | Sens |
|---|---|
| Éléments reçus | Photos et vidéos arrivées et vérifiées, exports précédents compris. C'est le nombre que l'iPhone affiche sous « Reçus par le Mac ». |
| Dont pendant cet export | La part reçue depuis le dernier lancement (affiché lors d'une reprise). |
| Éléments à exporter au total | Taille de la photothèque. |
| Échecs | Éléments que l'iPhone n'a pas pu lire. |

Si l'iPhone ne répond plus, la fenêtre affiche « Prochaine tentative de connexion dans x s ». Sur l'iPhone, sous la barre, « Préparés sur l'iPhone : x / y » a toujours un lot d'avance sur « Reçus par le Mac ». Après une relance de l'app iPhone, ses compteurs repartent de zéro quelques secondes, jusqu'à ce que le Mac renvoie sa demande.

« Journal détaillé » montre ce qu'affiche le script. **« Arrêter »** arrête l'export proprement ; relancer la même action sur le même dossier le reprend. Le Mac ne se met pas en veille pendant un transfert.

L'app Mac exporte toute la photothèque avec les réglages par défaut. Pour un essai sur quelques éléments, une date de départ ou une autre taille de lot, passe par le script.

## Avec le script

```sh
# Toute la photothèque
./export.sh ~/Photos-iPhone

# Un essai sur 50 éléments
./export.sh --limit 50 ~/Photos-iPhone

# Seulement ce qui a été pris à partir d'une date
./export.sh --since 2024-01-01 ~/Photos-iPhone
```

Par le câble, le script a besoin de `DEVICE` et `BUNDLE_ID` ; par le Wi-Fi, de trois variables d'environnement. Voir [Installation](installation.md#7-si-tu-préfères-la-ligne-de-commande).

### Options

| Option | Effet | Par défaut |
|---|---|---|
| `--limit N` | N'exporte que les N éléments suivants. Relancé, le script prend les N d'après. | Tout |
| `--since AAAA-MM-JJ` | Seulement les éléments pris à partir de cette date. | Tout |
| `--lot-size Mo` | Taille maximale d'un lot, en Mo. | 1024 |
| `--lot-count N` | Nombre maximal d'éléments par lot. | 500 |
| `-h`, `--help` | Affiche l'aide. | |

Un lot se termine dès que l'une des deux limites est atteinte. La taille est vérifiée avant chaque élément : une vidéo plus grosse que la limite passe quand même, seule ou en fin de lot.

### Conseil : commence petit

Lance d'abord `--limit 50` vers un dossier d'essai et regarde le résultat dans le Finder. Puis lance l'export complet.

## Comment se déroule un export

1. Le Mac envoie sa demande à l'app.
2. L'app parcourt la photothèque **de l'élément le plus ancien au plus récent** et prépare un lot dans son dossier.
3. Le Mac copie le lot, vérifie le **nombre de fichiers** et la **taille de chacun**, puis accuse réception.
4. L'app supprime le lot de l'iPhone et prépare le suivant.

Il n'y a jamais qu'un lot en transit sur l'iPhone.

Sont exportés : les photos, les vidéos, les Live Photos, les rafales, et les éléments masqués si l'album « Masquées » n'est pas verrouillé (voir ci-dessous). Ne le sont pas : les éléments de « Supprimés récemment » et le contenu des albums partagés.

**Photos masquées : un réglage à vérifier avant d'exporter.** Tant que l'album « Masquées » est verrouillé par Face ID, Touch ID ou le code, iOS cache entièrement ces photos aux autres apps : l'export ne les contient pas, sans aucun message d'erreur, et PhotoRestore ne peut pas le détecter. Pour les exporter, désactive « Utiliser Face ID » dans Réglages > Apps > Photos (sous « Albums » sur les versions récentes d'iOS ; Réglages > Photos sur les plus anciennes), relance l'app et l'export, puis réactive le réglage. Un export déjà fait se complète en le relançant vers le même dossier : seules les photos manquantes sont copiées, notées comme masquées.

## Ce que contient le dossier obtenu

```
Photos-iPhone/
├── export-20260115-0001/
│   ├── IMG_0001.HEIC
│   ├── IMG_0001.MOV          ← la vidéo de la Live Photo IMG_0001
│   ├── IMG_0002.JPG
│   ├── IMG_0003.MP4
│   └── photorestore.json     ← dates, favoris, albums de ce lot
├── export-20260115-0002/
│   └── …
└── .photorestore/            ← suivi de l'export (dossier caché)
```

- Un sous-dossier par lot. La date dans le nom est celle du premier export vers ce dossier.
- Les fichiers portent leur **nom d'origine** et, comme date de modification, leur **date de prise de vue**.
- Deux éléments qui portent le même nom ne sont jamais mis dans le même lot : le second part dans le lot suivant. Rien n'est renommé ni écrasé.
- `photorestore.json` décrit chaque élément du lot. Il sert à la restauration ; voir la [référence](reference.md#le-fichier-photorestorejson).

Ce dossier **se restaure tel quel** : voir [Restaurer](restore.md).

## Utiliser l'iPhone pendant l'export

Quand tu touches « Autoriser » dans l'alerte « Autoriser l'export ? », l'app demande à iOS de poursuivre l'export hors de l'écran. Cela ne vaut que pour l'export, et seulement sur iOS 26 et suivants.

- Si iOS accepte, l'export peut continuer quand tu changes d'app ou que tu verrouilles l'écran. iOS affiche alors sa progression : « Export vers le Mac », puis « x / y reçus par le Mac ».
- iOS peut refuser la tâche, ou l'interrompre à tout moment. L'export se met alors en pause avec l'app, et reprend quand tu la rouvres à l'écran : l'app redemande la tâche à ce moment-là.
- Avant iOS 26, rien ne change : PhotoRestore doit rester au premier plan.

En cas de doute, garde PhotoRestore au premier plan, iPhone déverrouillé. La restauration, elle, demande toujours l'app au premier plan.

Cette fonction a été vérifiée sur un iPhone en Wi-Fi, écran verrouillé, sur la fin d'un export de 13 000 éléments ; elle ne l'a pas été sur tous les modèles ni par câble. L'app note dans `log.txt` ce que décide iOS, sur des lignes qui commencent par « Arrière-plan : » (voir [le journal](troubleshooting.md#lire-le-journal-de-lapp-iphone)).

## Reprise après une interruption

Câble débranché, app fermée, Mac éteint, « Arrêter » : rien n'est perdu. La reprise est la même en Wi-Fi, mais une coupure du Wi-Fi en plein transfert n'a pas été essayée.

**Relance la même commande, ou la même action, vers le même dossier.** L'export reprend au premier lot non confirmé, sans redemander ce qui est déjà reçu et vérifié. La liste de ce qui est reçu est tenue dans `.photorestore/done.txt`.

Si l'app iPhone est relancée pendant que le Mac attend, le script s'en aperçoit (en 30 secondes environ) et renvoie sa demande. En Wi-Fi, cela marche parce que l'iPhone garde son code d'un lancement à l'autre. **L'export ne reprend toutefois qu'une fois l'alerte « Autoriser l'export ? » acceptée sur l'iPhone** : l'accord ne vaut que pour un lancement de l'app. Mesuré une fois : app relancée en plein export de 60 éléments, reprise automatique environ 30 secondes plus tard, 60 éléments reçus, aucun en double. Si tu as touché « Nouveau code » entre-temps, il faut saisir le nouveau code et relancer l'export.

Si l'iPhone disparaît (app fermée, Wi-Fi coupé, câble débranché), le Mac l'attend **sans limite de temps**, y compris si l'app iPhone est fermée pendant la copie d'un lot. Il retente toutes les 10 secondes (5 secondes quand il attend un lot) et affiche « Prochaine tentative de connexion dans x s ». Au retour de l'iPhone, l'export reprend seul et le lot en cours est redemandé. Seuls les vrais échecs de copie ou de vérification (iPhone joignable, lot incomplet) sont limités à cinq essais : l'export s'arrête alors, sans rien perdre. Pour tout cela, l'app Mac (ou le script) doit rester ouverte.

Côté iPhone, si le Mac ne donne aucun signe pendant 15 minutes, l'app supprime le lot qu'elle gardait prêt pour libérer la place, et affiche que l'export est en pause. Quand le Mac revient, il redemande le lot.

En Wi-Fi, si l'iPhone disparaît puis revient, l'app Mac revérifie seule le code déjà accepté et repasse à « Prêt » : pas besoin de le saisir de nouveau ni de cliquer sur « Vérifier ».

Ne supprime pas le dossier `.photorestore` et ne renomme pas les lots tant que l'export n'est pas terminé.

## Le bilan

À la fin, le script affiche un bilan de cette forme (les nombres sont un exemple) :

```
Export terminé.
  Photothèque de l'iPhone   : 13600 éléments
  Reçus pendant cet export  : 13600
  Déjà reçus auparavant     : 0
  Échecs                    : 0
  Compte bon : 13600 + 0 + 0 = 13600.
```

- **« Compte bon »** : reçus + déjà reçus + échecs égale la taille de la photothèque. Cette ligne n'apparaît que pour un export sans `--limit`.
- **« ATTENTION : … ne fait pas … »** : le compte n'y est pas. Relance le script pour compléter.
- **Échecs** : le détail (identifiant, nom, raison) est dans `.photorestore/failed.txt`. Les éléments en échec sont retentés au lancement suivant.

Un élément illisible n'arrête jamais l'export : il est noté, et l'export continue.

## Originaux restés dans iCloud

Si « Optimiser le stockage de l'iPhone » est activé, certains originaux ne sont plus sur l'iPhone. L'app demande alors à iOS de les télécharger depuis ton iCloud. Si plus aucune donnée n'arrive pendant 2 minutes, l'élément est noté en échec et l'export continue.

Ce cas n'a pas été testé en conditions réelles. Si tu es concerné, garde l'iPhone connecté à Internet pendant l'export, et vérifie les échecs à la fin.

## Ce qui n'est pas exporté

- Les **retouches** faites sur l'iPhone. C'est l'original qui part ; `photorestore.json` signale l'élément comme retouché.
- Les **albums partagés**, les **albums vides** et les **dossiers d'albums vides**.

## En cas de souci

Voir [Dépannage](troubleshooting.md#pendant-un-export).
