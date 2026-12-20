# Référence technique

[English](../en/reference.md) · [Sommaire](README.md)

Cette page décrit le fonctionnement interne, pour qui veut comprendre, vérifier ou contribuer. Le fichier `CLAUDE.md` à la racine du dépôt contient les règles de développement.

## Les morceaux

| Chemin | Rôle |
|---|---|
| `PhotoRestore/PhotoRestoreApp.swift` | App iPhone : point d'entrée et écran unique. |
| `PhotoRestore/Importer.swift` | `Importer` (état affiché) et `Worker` (traite les lots, indexe la photothèque, y écrit avec PhotoKit). |
| `PhotoRestore/Export.swift` | Export vers le Mac (extension de `Worker`) et format `LotMetadata`. |
| `PhotoRestore/NetServer.swift` | App iPhone : serveur de fichiers du transfert par Wi-Fi. |
| `Shared/NetTransport.swift` | Commun aux deux apps : clé, paramètres de connexion, format des messages du Wi-Fi. |
| `PhotoRestoreMac/` | App Mac : détection de l'iPhone, lancement des scripts, lecture de leur sortie. |
| `PhotoRestoreMac/NetClient.swift` | App Mac : client du Wi-Fi, et mode `--copy` qui sert d'outil de copie aux scripts. |
| `Config/` | Compléments d'Info.plist des deux apps (service Bonjour). |
| `restore.sh`, `export.sh` | Scripts zsh : ce sont eux qui portent le protocole côté Mac. |

L'app Mac **ne réimplémente pas le protocole**. À la compilation, elle copie `restore.sh` et `export.sh` dans son bundle, puis les exécute et lit ce qu'ils affichent. Changer le texte d'une ligne affichée par un script oblige donc à adapter `PhotoRestoreMac/Transfer.swift`.

## Le transport

Le transport ne fait qu'une chose : copier des fichiers vers et depuis le dossier `Documents/` de l'app iPhone. Il en existe deux, interchangeables ; le protocole décrit plus bas est le même dans les deux cas.

### Par le câble

C'est le mode par défaut des scripts :

```sh
xcrun devicectl device copy to|from --device "$DEVICE" \
  --domain-type appDataContainer --domain-identifier "$BUNDLE_ID" \
  --source … --destination …
```

### Par le Wi-Fi

Avec `PHOTORESTORE_TRANSPORT=network`, les scripts appellent à la place le binaire de l'app Mac, avec les mêmes arguments :

```sh
"$PHOTORESTORE_COPY" --copy to|from --source … --destination …
"$PHOTORESTORE_COPY" --copy check     # vérifie l'iPhone et le code
"$PHOTORESTORE_COPY" --copy list      # affiche les iPhone trouvés sur le réseau
```

L'iPhone et le code lui sont passés par l'environnement (`PHOTORESTORE_PEER`, `PHOTORESTORE_CODE`), pour ne pas apparaître dans la liste des processus. Codes de sortie : 0 réussi, 1 échec, 2 mauvais arguments, 3 code refusé, 4 iPhone introuvable.

Côté iPhone, `NetServer` écoute avec Network.framework et s'annonce en Bonjour sous le type `_photorestore._tcp`. Sur une connexion, les messages se suivent : un en-tête (4 octets de longueur, gros-boutiste, puis du JSON), suivi du contenu quand l'opération en porte.

| Opération | Effet |
|---|---|
| `stat` | Dit si un chemin existe, et si c'est un dossier. |
| `list` | Liste les fichiers d'un dossier, avec leur taille. |
| `get` | Envoie un fichier. |
| `put` | Reçoit un fichier, écrit sous un nom temporaire puis renommé une fois complet. Refusé s'il ne resterait pas 200 Mo de libres sur l'iPhone. |
| `mkdir` | Crée un dossier. |

Règles du serveur :

- **Confinement.** Un chemin doit commencer par `Documents` ; les composants vides, `.` et `..` sont refusés, ainsi que tout chemin qui sortirait du dossier une fois les liens résolus.
- **Pas de suppression.** Aucune opération ne supprime de fichier ; un `put` peut seulement remplacer celui qu'il écrit.
- **Au fil de l'eau.** Lecture et écriture par morceaux de 1 Mo : rien de plus gros n'est gardé en mémoire.

Appairage et chiffrement :

- L'app iPhone tire à son premier lancement un code, qu'elle garde ensuite jusqu'à ce qu'on touche « Nouveau code » : un code de 12 caractères affiché « XXXX-XXXX-XXXX » (alphabet de 32 signes, sans `I`, `O`, `0` ni `1`), soit 60 bits.
- Le code est gardé dans le trousseau de l'iPhone (accessible appareil déverrouillé, sans sauvegarde ni synchronisation), plus dans les réglages de l'app. « Nouveau code » en tire un autre et relance le service : tout Mac qui utilisait l'ancien est refusé. C'est ce qui permet à un script de retrouver l'iPhone après une relance de l'app ; en contrepartie, un code qui dure laisse plus de temps à qui voudrait le chercher.
- La clé est dérivée du code par PBKDF2-HMAC-SHA256, 200 000 itérations.
- La connexion est en TLS 1.2 à clé prépartagée avec échange de clés éphémères (`TLS_ECDHE_PSK_WITH_CHACHA20_POLY1305_SHA256`). Chaque côté refuse une connexion qui aurait négocié une autre suite : une connexion enregistrée ne peut donc pas être déchiffrée plus tard, même si le code finit par être connu. Les deux apps doivent être à la même version (0.8.0 ici) : une ancienne et une nouvelle ne se parlent pas, et le Mac affiche que le code est refusé. Avec un mauvais code, la poignée de main n'aboutit pas : le client conclut « code refusé » quand son délai de 10 s expire alors que l'iPhone est visible en Bonjour.
- **Limite.** Ce n'est toujours pas un échange de type PAKE : quelqu'un qui se fait passer pour l'iPhone sur le réseau obtient de quoi essayer des codes hors ligne. À 60 bits et 200 000 itérations PBKDF2 par essai, c'est hors de portée en pratique.
- **Accord sur l'iPhone.** Quand un Mac demande un export, l'iPhone affiche l'alerte « Autoriser l'export ? » (boutons « Autoriser » et « Refuser ») ; l'accord vaut pour un lancement de l'app, et un refus dure jusqu'à ce qu'on ferme et rouvre l'app. La restauration ne demande pas cet accord.
- **Bornes.** Le serveur de l'iPhone refuse d'écrire sur un dossier, borne les tailles annoncées et limite le nombre de connexions simultanées ; le Mac refuse un fichier dont la taille annoncée ne tient pas sur son disque.

### Ce qui ne dépend pas du transport

Tout le protocole repose sur des fichiers déposés dans ce dossier. Dans chaque sens, **un fichier signal part en dernier** pour dire que le reste est complet, et **un identifiant d'envoi** (un UUID tiré par le script) permet de ne pas confondre une réponse avec celle d'une exécution précédente.

Arborescence de `Documents/` sur l'iPhone :

```
Documents/
├── inbox/            lots à importer, déposés par le Mac
├── done/             résultats des imports (un JSON par lot)
├── failed/           fichiers refusés par iOS, par lot
├── export/
│   ├── request       demande d'export, déposée par le Mac
│   ├── status        identifiant de l'export en cours, ou « idle »
│   └── out/          lot d'export en attente, et ses fichiers .ready / .ack
└── log.txt           journal
```

## Protocole de restauration

1. Le script copie le dossier du lot dans `inbox/<lot>/`.
2. Il copie ensuite le manifeste `inbox/<lot>.ready`. C'est le signal : le lot est complet.
3. L'app relit la photothèque (si elle a l'accès complet), importe le lot en sautant ce qui est déjà présent, écrit `done/<lot>.json`, puis supprime le lot et son manifeste.
4. Le script interroge `done/<lot>.json` toutes les 10 secondes, jusqu'à y trouver son identifiant d'envoi, puis le range dans son dossier d'état.

### Le manifeste `<lot>.ready`

Texte, champs séparés par des tabulations :

```
#id	<identifiant de l'envoi>
IMG_0001.HEIC	1700000000
IMG_0001.MOV	1700000000
…
```

Une ligne par fichier placé directement dans le dossier du lot : son nom et sa date de modification, en secondes depuis 1970. L'app s'en sert comme date pour les fichiers qui n'en portent pas.

### Le résultat `done/<lot>.json`

```json
{
  "batch": "100APPLE",
  "runId": "<identifiant de l'envoi>",
  "total": 505,
  "photos": 120,
  "livePhotos": 300,
  "videos": 40,
  "duplicates": 45,
  "skipped": 12,
  "failed": [],
  "brokenLivePairs": [],
  "metadata": "appliquées",
  "favorites": 8,
  "albumEntries": 60,
  "albumsCreated": ["Vacances"]
}
```

Les nombres sont un exemple. `metadata` vaut « appliquées », « ignorées » (pas d'accès complet), ou est absent quand le lot n'a pas de `photorestore.json`. L'ordre des champs n'est pas garanti.

Les fichiers de `done/` restent sur l'iPhone : c'est pour cela que le script vérifie `runId`.

### Choix de la date à l'import

Dans l'ordre :

1. la date de `photorestore.json`, si le lot en a un : elle est imposée ;
2. sinon la date interne du fichier (EXIF `DateTimeOriginal`, `DateTimeDigitized` ou date TIFF pour une image ; date de création pour une vidéo) : Photos la lit seul ;
3. sinon la date du manifeste : elle est imposée.

## Protocole d'export

1. Le script copie `export/request`.
2. L'app lit la demande, compte ce qu'il y a à envoyer, puis écrit les originaux du premier lot dans `export/out/<lot>/`, avec un `photorestore.json`.
3. Elle écrit en dernier `export/out/<lot>.ready`.
4. Le script copie le lot dans `<destination>/<lot>.partial`, vérifie le nombre de fichiers et la taille de chacun, renomme le dossier en `<lot>`, ajoute les identifiants reçus à `done.txt`, puis envoie `export/out/<lot>.ack`.
5. L'app supprime le lot et prépare le suivant. Un seul lot existe à la fois sur l'iPhone.

L'app parcourt la photothèque par date de prise de vue croissante. Elle n'écrit pas dans la photothèque.

### La demande `export/request`

```
#id	<identifiant de l'envoi>
#prefix	export-20260115
#first	1
#limit	0
#max	1073741824
#count	500
#since	1704063600
done	<identifiant d'un élément déjà reçu>
done	…
```

| Ligne | Sens |
|---|---|
| `#prefix` | Préfixe du nom des lots. |
| `#first` | Numéro du premier lot à produire. |
| `#limit` | Nombre maximal d'éléments à envoyer, 0 pour tout. |
| `#max` | Taille maximale d'un lot, en octets. |
| `#count` | Nombre maximal d'éléments par lot. |
| `#since` | Facultatif : ne prendre que les éléments à partir de cet instant (secondes depuis 1970). |
| `done` | Un élément que le Mac a déjà reçu et vérifié : l'app le saute. |

Une nouvelle demande remplace l'export en cours : ce qui attendait dans `out/` est jeté et sera exporté à nouveau.

### Le fichier `<lot>.ready` d'un export

```
#id	<identifiant de l'envoi>
#end	0
#library	13600
#before	0
file	IMG_0001.HEIC	2345678	1700000000
file	IMG_0001.MOV	3456789	1700000000
asset	<identifiant de l'élément>
failed	<identifiant>	IMG_0002.JPG	<raison>
file	photorestore.json	1234	1768000000
```

| Ligne | Sens |
|---|---|
| `#end` | 1 pour le dernier lot. |
| `#library` | Nombre de photos et vidéos concernées (toute la photothèque, ou depuis `#since`). |
| `#before` | Parmi elles, celles que le Mac avait déjà. |
| `#error` | Facultatif : l'app arrête l'export, avec la raison. |
| `file` | Un fichier du lot : nom, taille en octets, date de prise de vue. |
| `asset` | Un élément exporté. Le script le note dans `done.txt` une fois le lot vérifié. |
| `failed` | Un élément que l'app n'a pas pu lire : identifiant, nom, raison. |

### L'accusé `<lot>.ack` et le fichier `status`

`<lot>.ack` contient l'identifiant de l'envoi.

`status` contient l'identifiant de l'export en cours, ou `idle`. Quand l'app est relancée, elle oublie l'export et écrit `idle`. Le script relit ce fichier toutes les 30 secondes environ pendant qu'il attend un lot ; s'il n'y trouve plus son identifiant, il renvoie sa demande. Si l'iPhone ne répond pas, il retente toutes les 5 ou 10 secondes sans limite : seuls les échecs de copie ou de vérification d'un lot comptent dans les cinq essais.

Quand l'app attend un accusé de réception, elle abandonne le lot prêt si le Mac ne donne aucun signe (accusé ou échange Wi-Fi) pendant 15 minutes : elle supprime `export/out/`, oublie l'export et écrit `idle`. Le script renvoie sa demande à son retour.

### Règles de construction d'un lot

- Un lot se ferme quand il atteint `#count` éléments ou `#max` octets. La taille est vérifiée avant chaque élément : un élément plus gros que le plafond passe quand même.
- Deux éléments de même radical (nom sans extension, sans tenir compte des majuscules) ne partagent jamais un lot : le second passe en tête du lot suivant. Cela évite d'écraser un fichier, et d'apparier par erreur une photo et une vidéo sans rapport.
- La vidéo d'une Live Photo est écrite sous le radical de son image, pour que la paire soit reconstituée à l'import.
- Avant chaque élément, l'app vérifie qu'il reste 500 Mo de libres. Sinon elle ferme le lot ; si le lot est vide, elle arrête l'export avec `#error`.
- Les ressources sont écrites par morceaux, sans jamais être chargées en entier. Si aucune donnée n'arrive pendant 120 secondes, l'élément est abandonné et noté `failed`.
- Seule la ressource d'origine est écrite, pas la version retouchée.

## Le fichier `photorestore.json`

Un par lot exporté. Il décrit les éléments du lot.

```json
{
  "items" : [
    {
      "albums" : [ "Vacances" ],
      "albumPaths" : [ [ "Voyages", "Vacances" ] ],
      "date" : 1700000000.5,
      "edited" : false,
      "favorite" : true,
      "files" : [ "IMG_0001.HEIC", "IMG_0001.MOV" ],
      "hidden" : false,
      "id" : "<identifiant de l'élément dans la photothèque d'origine>",
      "type" : "live"
    }
  ],
  "version" : 1
}
```

| Champ | Sens |
|---|---|
| `version` | Version du format : 1. |
| `id` | Identifiant de l'élément dans la photothèque d'origine. Sert à la reprise d'un export. |
| `type` | `photo`, `live` ou `video`. |
| `files` | Fichiers de l'élément dans le dossier du lot : l'image puis la vidéo pour une Live Photo. |
| `date` | Date de prise de vue, en secondes depuis 1970. Peut manquer. |
| `favorite`, `hidden` | État de l'élément. |
| `edited` | Vrai si l'élément a été retouché sur l'iPhone. Seul l'original est exporté. |
| `albums` | Noms des albums créés par l'utilisateur qui contiennent l'élément. |
| `albumPaths` | Les mêmes albums avec leurs dossiers : pour chacun, les dossiers du plus haut au plus profond, puis le nom de l'album. Absent avant la version 0.8 ; la restauration se rabat alors sur `albums`. |

À la lecture, tous les champs sont facultatifs : un champ absent prend sa valeur par défaut. En principe, on peut donc écrire ce fichier à la main pour un dossier quelconque ; cela n'a été essayé que sur un petit lot de test. L'app retrouve un fichier par son nom dans `files`, sans tenir compte des majuscules.

## Côté Mac : configuration et fichiers d'état

### Variables

Lues dans l'environnement, ou dans un fichier `config.local` placé à côté des scripts (ignoré par git). Lancés par l'app Mac, les scripts ne chargent pas `config.local`. Ils valident aussi ce qu'ils reçoivent de l'iPhone (tailles, dates, totaux numériques, noms de fichiers sans chemin) et le préfixe des lots.

| Variable | Script | Sens |
|---|---|---|
| `DEVICE` | les deux | Identifiant de l'iPhone (`xcrun devicectl list devices`). Câble seulement. |
| `BUNDLE_ID` | les deux | Identifiant de l'app PhotoRestore installée. Câble seulement. |
| `PHOTORESTORE_TRANSPORT` | les deux | `network` pour passer par le Wi-Fi. Absent ou autre valeur : le câble. |
| `PHOTORESTORE_COPY` | les deux | Wi-Fi : chemin du binaire de l'app Mac (`…/PhotoRestoreMac.app/Contents/MacOS/PhotoRestoreMac`). |
| `PHOTORESTORE_CODE` | les deux | Wi-Fi : code affiché par PhotoRestore sur l'iPhone. |
| `PHOTORESTORE_PEER` | les deux | Wi-Fi : nom de l'iPhone sur le réseau. Facultatif s'il n'y en a qu'un. |
| `SOURCE` | `restore.sh` | Dossier utilisé quand aucun argument n'est donné. |
| `PHOTORESTORE_STATE` | `restore.sh` | Dossier où noter les lots terminés. Par défaut : `state/` à côté du script. |
| `PHOTORESTORE_LANG` | les deux | Langue des messages : `fr` ou `en`. Par défaut celle du terminal (`LC_ALL`, `LC_MESSAGES`, `LANG`), sinon celle du Mac ; tout ce qui n'est pas du français donne l'anglais. |
| `PHOTORESTORE_MACHINE` | les deux | Non vide : le script émet en plus des lignes `@pr` (voir plus bas). Posée par l'app Mac. |

### Fichiers d'état d'une restauration

| Fichier | Sens |
|---|---|
| `state/<lot>.json` | Bilan d'un lot terminé. Sa présence fait sauter le lot. |
| `state/<lot>.ready` | Manifeste en cours d'envoi, supprimé à la fin du lot. |

L'app Mac passe son propre `PHOTORESTORE_STATE` : un dossier de `~/Library/Application Support/PhotoRestore/state/`, propre au couple iPhone + dossier source. Quand la case « Reprendre une restauration interrompue » est décochée, elle utilise un dossier neuf.

### Fichiers d'état d'un export

Dans `<destination>/.photorestore/` :

| Fichier | Sens |
|---|---|
| `done.txt` | Un identifiant par ligne : les éléments reçus et vérifiés. |
| `failed.txt` | Échecs du dernier export : identifiant, nom, raison. Vidé à chaque lancement. |
| `prefix` | Préfixe des lots, fixé au premier export vers ce dossier (`export-AAAAMMJJ`). |
| `request`, `<lot>.ready`, `ack`, `status` | Fichiers de travail, supprimés au fur et à mesure. |

Un dossier `<lot>.partial` est un lot en cours de copie, pas encore vérifié. Le script jette ceux qui traînent au démarrage.

### Lignes machine `@pr`

Avec `PHOTORESTORE_MACHINE` non vide, les scripts écrivent, en plus de leurs messages, des lignes qui commencent par `@pr`, suivies d'un événement et de ses champs, séparés par des tabulations. Elles ne dépendent pas de la langue : l'app Mac ne lit qu'elles pour suivre l'avancement, et recopie les messages traduits tels quels dans son journal.

| Script | Événement et champs | Sens |
|---|---|---|
| les deux | `link-error` code | Liaison Wi-Fi refusée avant de commencer ; le champ est le code de sortie de l'outil de copie (3 : code refusé, 4 : iPhone introuvable). |
| `export.sh` | `retry-in` secondes | Émis avant chaque attente : alimente « Prochaine tentative de connexion dans x s ». |
| `export.sh` | `unreachable` [lot] | iPhone injoignable, le script réessaie. |
| `export.sh` | `app-restarted` lot | L'app iPhone a été relancée, la demande est renvoyée. |
| `export.sh` | `total` photothèque déjà-reçus | Nombre d'éléments à exporter, et nombre déjà reçus. |
| `export.sh` | `copy-retry` lot | Copie d'un lot échouée ou incomplète, nouvel essai. |
| `export.sh` | `lot-lost` lot | Lot abandonné après cinq essais. |
| `export.sh` | `lot-received` lot éléments fichiers échecs | Lot reçu et vérifié. |
| `export.sh` | `stopped-by-app` raison | L'app iPhone a arrêté l'export. |
| `export.sh` | `failures` nombre | Total des échecs, en fin d'export. |
| `restore.sh` | `lot-skipped` lot | Lot déjà fait, sauté. |
| `restore.sh` | `lot-start` lot fichiers taille | Envoi d'un lot. |
| `restore.sh` | `lot-copied` lot | Copie terminée, import en cours sur l'iPhone. |
| `restore.sh` | `lot-done` lot JSON | Lot terminé ; le dernier champ est le bilan, sur une ligne. |
| `restore.sh` | `lot-error` lot `missing-folder` ou `copy-failed` | Dossier introuvable, ou copie échouée. |

Si ces lignes changent, `PhotoRestoreMac/Transfer.swift` doit changer avec.

### Arguments de l'app Mac pour les essais

Ces arguments (`-PRAuto…`, `-PRReplay`, `-PRFixedCode`, `-PRAbandonSeconds`, et `-PRAutoAllowExport 1` côté iPhone, qui accepte l'alerte d'export) n'existent que dans les versions de développement (configuration Debug).

Pour vérifier l'app sans cliquer :

```sh
open PhotoRestoreMac.app --args -PRAutoExport <dossier> -PRAutoLimit 5
open PhotoRestoreMac.app --args -PRAutoRestore <dossier>
```

L'action démarre dès que l'iPhone et l'app sont détectés. Sans `-PRAutoLimit`, l'export est complet.

Pour le Wi-Fi, ajoute `-PRAutoLink wifi -PRAutoCode <code>` (`-PRAutoLink cable` pour le câble ; la liaison choisie est mémorisée comme liaison par défaut). Côté iPhone, lancer l'app avec `-PRFixedCode <code>` (au format `XXXX-XXXX-XXXX`) impose le code pour ce lancement, sans toucher au code enregistré.

Pour vérifier l'affichage sans iPhone, `-PRReplay <fichier>` (avec `-PRReplayKind export` ou `restore`) rejoue dans la fenêtre la sortie d'un script enregistrée dans un fichier avec `PHOTORESTORE_MACHINE=1`. Ajoute `-AppleLanguages "(en)"` ou `"(fr)"` pour choisir la langue de l'app.

## Compiler et vérifier

Sans signature ni appareil, pour vérifier que le code compile :

```sh
xcodebuild -project PhotoRestore.xcodeproj -scheme PhotoRestore -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build

xcodebuild -project PhotoRestoreMac.xcodeproj -scheme PhotoRestoreMac -configuration Debug \
  -derivedDataPath build build
```

Chaque push sur le dépôt lance ces compilations automatiquement (GitHub Actions).

Il n'y a pas de tests automatisés. Un changement se valide sur un vrai iPhone, avec de petits lots :

- **Restauration** : quelques fichiers de chaque type ; contrôler dans Photos les dates et les Live Photos ; renvoyer le même lot, tout doit être sauté comme doublon.
- **Export** : `./export.sh --limit 20 <dossier temporaire>` ; relancer pour vérifier la reprise ; restaurer ce dossier, tout doit être sauté comme doublon.

## Règles à respecter pour contribuer

- **Le dépôt est public** : jamais d'identifiant d'appareil, d'identifiant d'équipe Apple, d'adresse e-mail ni de chemin personnel dans les fichiers suivis.
- Le protocole est partagé : toute évolution touche l'app iPhone et les scripts ensemble. Le transport Wi-Fi (`Shared/NetTransport.swift`) est commun aux deux apps.
- La détection des doublons doit rester stricte : dans le doute, importer.
- `restore.sh` ne modifie jamais le dossier source ; l'export ne modifie jamais la photothèque.
- Pas d'API privée.
- Swift en mode langage 5 ; cibles iOS 17 et macOS 14.
- `README.md` et `README.en.md` restent synchronisés, comme `docs/fr` et `docs/en`.
- Les commentaires du code et les messages de commit sont en français. Les textes d'interface sont écrits en anglais dans le code et traduits en français dans les catalogues (`Localizable.xcstrings`, `InfoPlist.xcstrings`) ; les messages des scripts sont dans deux tableaux, français et anglais, en tête de chaque script. Tout nouveau texte doit exister dans les deux langues.
