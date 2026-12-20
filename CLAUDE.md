# PhotoRestore

Outil pour remettre des photos sauvegardées dans la photothèque d'un iPhone par câble, sans iCloud. Voir `README.md` pour l'usage.

## Structure

- `PhotoRestore/` : app iOS en SwiftUI.
  - `PhotoRestoreApp.swift` : point d'entrée et écran unique.
  - `Importer.swift` : `Importer` (état affiché, sur le MainActor) et `Worker` (actor qui traite les lots, indexe la photothèque pour repérer les doublons et y écrit via PhotoKit).
  - `Export.swift` : extension de `Worker` pour l'export vers le Mac, et format des métadonnées d'un lot (`LotMetadata`, fichier `photorestore.json`).
  - `NetServer.swift` : serveur de fichiers pour le transfert par Wi-Fi (`NetServer`, `NetFiles`).
- `Shared/NetTransport.swift` : transport réseau commun aux deux apps (clé, paramètres TLS, format des messages). Le dossier `Shared/` est un second groupe synchronisé des deux projets.
- `Config/` : `Info.plist` partiels des deux apps (`NSBonjourServices`, que les réglages `INFOPLIST_KEY_*` ne savent pas exprimer), fusionnés avec l'Info.plist généré.
- `PhotoRestore.xcodeproj/` : projet écrit à la main, avec un groupe synchronisé sur le dossier `PhotoRestore/`. Un nouveau fichier Swift déposé dans ce dossier est compilé sans toucher au `.pbxproj`.
- `restore.sh` : script zsh côté Mac, qui envoie les lots (par `xcrun devicectl`, ou par le Wi-Fi) et attend le résultat.
- `export.sh` : script zsh côté Mac, qui demande un export à l'app, récupère les lots, les vérifie et en accuse réception.
- `PhotoRestoreMac/` et `PhotoRestoreMac.xcodeproj/` : app macOS en SwiftUI (macOS 14), sans sandbox, qui exécute `restore.sh` et `export.sh` pour l'utilisateur. Projet séparé de celui de l'app iOS, écrit à la main lui aussi.
  - `PhotoRestoreMacApp.swift` : fenêtre unique.
  - `Transfer.swift` : détection de l'iPhone et de l'app installée (`devicectl list devices`, `device info apps`, `device info lockState`), lancement du script, lecture de sa sortie.
- `assets/` : logo, bannière et image d'aperçu. Les SVG sont la source ; `social-preview.png` en est un rendu.

## Protocole entre le script et l'app

Tout passe par le dossier `Documents/` de l'app :

1. Le script copie un dossier dans `inbox/<lot>/`.
2. Il copie ensuite `inbox/<lot>.ready`, un manifeste : une première ligne `#id<TAB>identifiant de l'envoi`, puis `nom<TAB>epoch` par fichier. Ce fichier part en dernier : c'est le signal que le lot est complet.
3. L'app relit la photothèque (si elle a l'accès complet), importe le lot en sautant les fichiers déjà présents, puis écrit `done/<lot>.json` (un `BatchResult`, dont `duplicates` compte les doublons sautés) et supprime le lot et son manifeste.
4. Le script attend un `done/<lot>.json` dont le champ `runId` est l'identifiant qu'il a envoyé, et le range dans `state/`. Les fichiers de `done/` restent sur l'iPhone : sans cet identifiant, un lot renvoyé sous le même nom lirait l'ancien résultat.

Les fichiers refusés par iOS vont dans `failed/<lot>/`, le journal dans `log.txt`. Si ce protocole change, modifier l'app et le script ensemble.

## Export (iPhone vers Mac)

Tout passe par `Documents/export/` de l'app :

1. `export.sh` envoie `export/request` : `#id` (identifiant de l'envoi), `#prefix`, `#first` (numéro du premier lot), `#limit`, `#max` (octets par lot), `#count` (éléments par lot), `#since` (epoch, facultatif), puis une ligne `done<TAB>identifiant` par élément déjà reçu.
2. L'app parcourt la photothèque par date croissante et écrit dans `export/out/<lot>/` les ressources d'origine (photo, vidéo appariée, vidéo) et un `photorestore.json`. Deux éléments de même radical ne partagent jamais un lot : le second est reporté au lot suivant.
3. Elle écrit en dernier `export/out/<lot>.ready` : `#id`, `#end` (1 pour le dernier lot), `#library`, `#before`, éventuellement `#error`, puis `file<TAB>nom<TAB>taille<TAB>epoch`, `asset<TAB>identifiant` et `failed<TAB>identifiant<TAB>nom<TAB>raison`.
4. Le script copie le lot, vérifie nombre et tailles, note les identifiants dans `<destination>/.photorestore/done.txt`, puis envoie `export/out/<lot>.ack` (l'identifiant de l'envoi). L'app supprime alors le lot et prépare le suivant : un seul lot à la fois sur l'iPhone.
5. `export/status` contient l'identifiant de l'export en cours, ou `idle`. L'app oublie l'export quand elle est relancée ; le script le voit à ce fichier et renvoie sa demande.

Pendant la copie d'un lot, un iPhone injoignable n'est pas un échec : le script attend son retour, et si l'app a été relancée (son `status` ne porte plus l'identifiant) il renvoie la demande et attend de nouveau le même lot. Seuls les vrais échecs de copie ou de vérification comptent dans les cinq essais.

Compteurs : l'écran de l'iPhone compte comme le Mac, exports précédents compris (`ExportJob.received`, `shownDone`, `shownTotal`). Lot abandonné : si le Mac ne donne aucun signe (accusé de réception ou échange Wi-Fi, `MacPresence`) pendant 15 minutes, l'app supprime le lot prêt, oublie l'export et remet `status` à `idle` ; le script renvoie sa demande à son retour. `-PRAbandonSeconds N` raccourcit ce délai pour les essais.

Photos masquées : tant que l'album « Masquées » est verrouillé (Face ID, réglage de Photos), iOS ne les donne pas du tout à l'app, `includeHiddenAssets` ou non, et rien ne permet de le détecter ; l'alerte d'accord et la documentation préviennent l'utilisateur. Constaté sur un iPhone réel le 20/12/2026.

Arrière-plan (iOS 26, `BackgroundExport.swift`) : l'accord d'export (« Autoriser ») lance une `BGContinuedProcessingTask` (identifiant `<bundle>.export.<UUID>`, déclaré avec `.export.*` dans `Config/PhotoRestore-Info.plist`), qui laisse l'export et le serveur Wi-Fi tourner écran verrouillé. iOS arrête une tâche dont la progression ne bouge plus : elle doit avancer aussi pendant la préparation d'un lot et pendant sa copie par le Mac (`MacPresence.served`), ne pas revenir au seul nombre d'éléments reçus. Tâche arrêtée : l'export se met en pause avec l'app et la tâche est redemandée à son retour à l'écran. La restauration n'en bénéficie pas.

À respecter : rien de proportionnel au contenu de la photothèque en mémoire (les ressources s'écrivent par morceaux, seuls des identifiants sont gardés), un élément en échec ne doit jamais arrêter l'export, et le script ne confirme un lot qu'après l'avoir vérifié.

## Albums et favoris à l'import

Si le lot contient un `photorestore.json` et que l'app a l'accès complet : la date des métadonnées est imposée, les éléments créés reprennent favori et masqué, et en fin de lot (`Worker.applyMetadata`) les éléments, créés ou déjà présents, sont rangés dans leurs albums (album de même nom réutilisé, sinon créé). Les dossiers d'albums suivent (`albumPaths` dans les métadonnées, `Worker.folder(at:)`) : la suite de dossiers est retrouvée ou recréée et l'album cherché dans le dernier ; sans dossier, un album de ce nom est réutilisé où qu'il soit. Les doublons sont marqués favoris s'ils l'étaient dans l'export. On ne retire jamais rien : ni favori, ni album, et on ne touche pas à l'état masqué d'un élément existant. Sans accès complet, seule la date est utilisée.

## App Mac

L'app Mac ne réimplémente pas le protocole : une phase de script du projet copie `restore.sh` et `export.sh` de la racine du dépôt dans son bundle, et elle les lance avec `DEVICE` et `BUNDLE_ID` (câble) ou `PHOTORESTORE_TRANSPORT=network` et ses variables (Wi-Fi) en variables d'environnement. Conséquences :

- L'app ne lit pas les messages des scripts, qui dépendent de la langue : elle pose `PHOTORESTORE_MACHINE=1`, et les scripts émettent alors des lignes `@pr<TAB>événement<TAB>champs…` (fonction `machine`), que `Transfer.handle(line:)` interprète pour l'état, les compteurs et la progression. Les autres lignes vont telles quelles dans le journal. Événements : `lot-start`, `lot-copied`, `lot-skipped`, `lot-done` (suivi du JSON du bilan), `lot-error` pour la restauration ; `total`, `lot-received`, `app-restarted`, `unreachable`, `copy-retry`, `lot-lost`, `stopped-by-app`, `failures` pour l'export ; `link-error <code de sortie de l'outil de copie>` pour le Wi-Fi. `retry-in <secondes>`, émis avant chaque attente, alimente le décompte « Prochaine tentative de connexion dans x s ». Toute modification de ces lignes se fait dans les scripts et dans `Transfer.swift` ensemble.
- Le bundle est en lecture seule : pour une restauration, l'app passe `PHOTORESTORE_STATE`, un dossier de `~/Library/Application Support/PhotoRestore/state/` propre au couple appareil + dossier source.
- Compiler : `xcodebuild -project PhotoRestoreMac.xcodeproj -scheme PhotoRestoreMac -configuration Debug -derivedDataPath build build`.
- Vérifier sans cliquer : lancer l'app avec `-PRAutoExport <dossier> -PRAutoLimit 5`, ou `-PRAutoRestore <dossier>` ; l'action démarre dès que l'iPhone et l'app sont détectés. Sans `-PRAutoLimit`, l'export est complet : toujours le préciser pour un test.
- Vérifier l'affichage sans iPhone : `-PRReplay <fichier> [-PRReplayKind export|restore]` rejoue dans la fenêtre la sortie d'un script enregistrée avec `PHOTORESTORE_MACHINE=1`. Ajouter `-AppleLanguages "(en)"` ou `"(fr)"` pour choisir la langue.

## Transfert par Wi-Fi

Le réseau n'est qu'un transport : il remplace `devicectl device copy to/from` sur le dossier `Documents` de l'app iPhone, et le protocole par fichiers ci-dessus ne change pas.

- L'app iPhone (`NetServer`) écoute avec Network.framework et s'annonce en Bonjour (`_photorestore._tcp`). Opérations : `stat`, `list`, `get`, `put`, `mkdir`, toutes confinées à `Documents` (`NetFiles.resolve` refuse `..` et les liens). Pas de suppression. Contenus lus et écrits par morceaux de 1 Mo ; un `put` s'écrit dans un fichier temporaire renommé une fois complet.
- Sécurité : code de 12 caractères (60 bits) tiré au premier lancement de l'app iPhone et conservé ensuite dans le trousseau (`CodeStore` ; `NetServer.renewCode` en tire un autre), clé = PBKDF2-HMAC-SHA256 du code (200 000 itérations), connexion TLS 1.2 à clé prépartagée avec clés éphémères (`TLS_ECDHE_PSK_WITH_CHACHA20_POLY1305_SHA256`, `NetTransport.suite`). La pile réseau propose d'elle-même d'autres suites à clé prépartagée : `NetChannel.start` refuse toute connexion qui n'a pas négocié cette suite, ne pas retirer ce contrôle. Ne jamais exposer une opération sans cette connexion. Avec un mauvais code la poignée de main ne se termine pas : le client conclut « code refusé » quand le délai expire alors que l'iPhone est visible en Bonjour. Ce n'est pas un PAKE : un faux iPhone obtient de quoi essayer des codes hors ligne, d'où la longueur du code.
- Le pair authentifié n'est pas de confiance pour autant. Côté iPhone : `put` refusé sur un dossier, tailles bornées, huit connexions à la fois (`ConnectionSlots`), noms de lots contrôlés (`Worker.nextReadyBatch`), `photorestore.json` borné. Côté Mac : taille d'un `get` bornée par la place libre, et les scripts n'utilisent dans un calcul ou un chemin aucune valeur reçue sans l'avoir validée (zsh exécute une commande glissée dans une expression arithmétique). Les champs des lignes `@pr` sont nettoyés de leurs retours à la ligne et tabulations.
- Un export demande l'accord de l'utilisateur sur l'iPhone, une fois par lancement de l'app (`Importer.exportRequestPending`) : connaître le code ne suffit pas à emporter la photothèque.
- Côté Mac, le binaire de l'app a un mode `--copy to|from|check|list` (`CopyTool`, dans `NetClient.swift`) ; les scripts l'appellent à la place de devicectl quand `PHOTORESTORE_TRANSPORT=network` (`PHOTORESTORE_COPY`, `PHOTORESTORE_CODE`, `PHOTORESTORE_PEER`). Le code passe par l'environnement, pas par les arguments.
- Essais sans regarder l'iPhone : lancer l'app iPhone avec `-PRFixedCode ABCD-2345-EFGH -PRAutoAllowExport 1` (`xcrun devicectl device process launch … -- <identifiant> -PRFixedCode …` : le `--` évite que devicectl prenne ces arguments pour les siens), et l'app Mac avec `-PRAutoLink wifi -PRAutoCode ABCD-2345-EFGH` en plus de `-PRAutoExport`/`-PRAutoRestore`. `-PRAutoLink` est mémorisé comme liaison par défaut : le remettre ensuite.
- Tous les arguments `-PR…` des deux apps n'existent que dans les configurations Debug (`#if DEBUG`) : les essais se font avec des builds Debug, l'app installée est en Release.
- Un changement du format des messages touche les deux apps : les recompiler et les réinstaller ensemble.

## Langues

Les deux apps et les scripts s'affichent en français si le système est en français, en anglais sinon.

- **Apps** : l'anglais est la langue de développement (`developmentRegion = en`). Les textes du code sont écrits en anglais (`Text("…")`, `String(localized: "…")`) et servent de clés ; le français est dans `PhotoRestore/Localizable.xcstrings` et `PhotoRestoreMac/Localizable.xcstrings`. Les textes des demandes d'autorisation sont dans les `InfoPlist.xcstrings` (l'anglais est aussi dans les `INFOPLIST_KEY_*` des projets). Les textes de `Shared/` doivent figurer dans les deux catalogues.
- `xcodebuild` ne met pas les catalogues à jour : toute chaîne ajoutée ou modifiée dans le code doit l'être à la main dans le catalogue, avec la même clé (`%@` pour une chaîne interpolée, `%lld` pour un entier), sinon elle reste en anglais en français. Pour contrôler : les fichiers `*.stringsdata` produits par la compilation listent les clés du code.
- Le nom « PhotoRestore », « iPhone » et « Wi-Fi » ne se traduisent pas (`Text(verbatim:)`).
- **Scripts** : messages dans les deux tableaux `M` en tête de chaque script, affichés par `say <clé>`. Langue : `PHOTORESTORE_LANG` (fr ou en), sinon celle du terminal (`LC_ALL`, `LC_MESSAGES`, `LANG`), sinon celle du Mac. L'app Mac passe sa propre langue, et l'outil de copie `--copy` suit `PHOTORESTORE_LANG` aussi.
- Restent en français, comme fichiers techniques : `log.txt` sur l'iPhone, la raison des échecs dans `failed.txt`, et le détail des erreurs de protocole réseau.
- L'adresse du site de l'auteur (lien « par Johan Vivien ») est la constante `authorSite`, une par app, dans `PhotoRestoreApp.swift` et `PhotoRestoreMacApp.swift`.

## Détection des doublons

L'app demande `.readWrite` ; sans accès complet elle se rabat sur `.addOnly` et importe tout sans comparer. La règle de correspondance est dans `Worker.isDuplicate` et `Worker.sameDate` : nom d'origine, date, puis dimensions (image) ou durée (vidéo). Repli dans `Worker.isRenamedDuplicate` pour les images que Photos enregistre sous un identifiant technique au lieu du nom du fichier : date exacte et dimensions, parmi ces seuls éléments. Elle doit rester stricte : un faux doublon fait qu'une photo n'est pas restaurée, sans aucun message d'erreur. Dans le doute, importer. Pas d'API privée ni de KVC sur des clés non documentées.

## Compiler

Vérifier que le code compile, sans signature ni appareil :

```sh
xcodebuild -project PhotoRestore.xcodeproj -scheme PhotoRestore -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
```

Pour compiler signé et installer sur un iPhone, suivre le README : l'équipe de signature et l'identifiant de l'app se passent en ligne de commande (`DEVELOPMENT_TEAM`, `PRODUCT_BUNDLE_IDENTIFIER`), ils ne sont pas écrits dans le projet.

Il n'y a pas de tests automatisés. Un changement dans l'import se valide sur un vrai iPhone avec un petit lot de quelques fichiers de chaque type, en contrôlant dans Photos les dates et les Live Photos, puis en renvoyant le même lot pour vérifier que tout est sauté comme doublon. Pour l'export : `./export.sh --limit 20 <dossier temporaire>`, relancer la commande pour vérifier la reprise, puis restaurer ce dossier avec `restore.sh` (tout doit être sauté comme doublon). Ne pas lancer d'export complet pour un test.

## Règles

- **Le dépôt est public.** Ne jamais y mettre d'identifiant d'appareil, d'identifiant d'équipe Apple, d'adresse e-mail ni de chemin personnel. Ces valeurs vivent dans `config.local`, ignoré par git, comme `state/`.
- L'identifiant d'app du projet reste l'exemple `com.example.PhotoRestore` (`com.example.PhotoRestoreMac` pour l'app Mac).
- Réinstaller l'app pendant un import ou un export l'interrompt. Ne pas le faire tant que `restore.sh` ou `export.sh` tourne.
- `restore.sh` ne doit jamais modifier ni supprimer quoi que ce soit dans le dossier source.
- Ne pas réécrire `restore.sh` ou `export.sh` en place pendant qu'il tourne : écrire à côté puis remplacer avec `mv`.
- L'export ne modifie jamais la photothèque.
- Les commentaires du code et les messages de commit sont en français. L'interface est traduite : voir « Langues ».
- `README.md` (français) et `README.en.md` (anglais) doivent rester synchronisés : toute modification de l'un se reporte dans l'autre.
- Version : `MARKETING_VERSION` (et `CURRENT_PROJECT_VERSION`) identiques dans les deux `project.pbxproj`, affichées en bas des deux apps par `Shared/AppVersion.swift` ; la CI vérifie qu'elles concordent. À chaque changement poussé qui touche une app ou un script, augmenter la version (0.x.y tant que rien n'est publié sur un store) et poser l'étiquette git `vX.Y.Z` correspondante.
- Swift reste en mode langage 5 (`SWIFT_VERSION = 5.0`), cible iOS 17.
