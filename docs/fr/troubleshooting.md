[English](../en/troubleshooting.md) · [Sommaire](README.md)

# Dépannage

Avant tout, vérifie les trois conditions qui règlent la plupart des blocages :

1. l'iPhone est **branché** avec son câble ;
2. il est **déverrouillé** ;
3. l'app **PhotoRestore est ouverte au premier plan** sur l'iPhone.

Rien n'est perdu quand un transfert s'arrête : relancer la même action sur le même dossier le reprend.

## À l'installation

| Ce que tu vois | Cause | Quoi faire |
|---|---|---|
| La compilation échoue en demandant de déverrouiller l'iPhone | L'iPhone est verrouillé. | Déverrouille-le et relance la commande. |
| La compilation échoue en réclamant une équipe de développement | `DEVELOPMENT_TEAM` est vide ou faux, ou aucun identifiant Apple n'est ajouté dans Xcode. | Ajoute ton identifiant dans Xcode (Settings > Apple Accounts), ouvre le projet une fois, puis relis le `teamID`. |
| La compilation échoue à la signature en citant l'identifiant de l'app | L'identifiant choisi est probablement déjà pris par quelqu'un d'autre (c'est le cas de l'exemple `com.example.PhotoRestore`). | Choisis-en un autre, bien à toi. |
| L'app s'installe mais refuse de s'ouvrir | Ton certificat de développeur n'est pas approuvé sur l'iPhone. | Réglages > Général > VPN et gestion de l'appareil > Faire confiance. |
| L'app ne s'ouvre plus, quelques jours après | Avec un compte gratuit, elle expire au bout de 7 jours. | Recompile et réinstalle-la. Tes photos ne sont pas touchées. |
| « Mode développeur » n'apparaît pas dans Réglages | L'iPhone n'a pas encore été vu par Xcode. | Ouvre Xcode avec l'iPhone branché, puis regarde à nouveau. |

## Messages de l'app iPhone

| Message | Cause | Quoi faire |
|---|---|---|
| « Accès aux photos refusé. Dans Réglages > PhotoRestore > Photos, choisis « Accès complet » (ou « Ajouter des photos seulement », sans détection des doublons), puis relance l'app. » | L'accès aux photos a été refusé. L'app ne peut rien faire. | Change le réglage comme indiqué, puis ferme et rouvre l'app. |
| « Accès complet aux photos non accordé : tout est importé, même ce qui est déjà présent, sans albums ni favoris, et l'export est impossible. » | L'app n'a que le droit d'ajouter, ou un accès limité à une sélection. | Si tu veux les doublons, les albums, les favoris ou l'export : Réglages > PhotoRestore > Photos > Accès complet, puis relance l'app. |
| « En attente du Mac (import ou export)… » | Tout va bien : l'app attend. | Lance l'export ou la restauration depuis le Mac. |
| « Export : lot … prêt, en attente du Mac… » qui ne bouge plus | Le Mac ne vient pas chercher le lot : script arrêté, câble débranché. | Relance l'export sur le Mac. |

## Messages de l'app Mac

| Message | Cause | Quoi faire |
|---|---|---|
| « Xcode est introuvable : l'outil devicectl, fourni avec Xcode, sert à parler à l'iPhone. … » | Xcode n'est pas installé, ou n'a jamais été ouvert. | Installe Xcode, ouvre-le une fois, puis clique sur « Actualiser ». |
| « Aucun iPhone détecté. Branche-le avec son câble, déverrouille-le et accepte « Faire confiance à cet ordinateur », puis actualise. » | Aucun iPhone appairé n'est joignable. | Fais ce qu'indique le message. |
| « Plusieurs appareils sont connectés : choisis celui à utiliser. » | Plusieurs iPhone ou iPad sont visibles. | Choisis le bon dans la liste « Appareil ». |
| « L'iPhone ne répond pas. Vérifie qu'il est branché et déverrouillé, puis actualise. » | L'iPhone est visible mais ne répond pas aux questions du Mac. | Déverrouille-le, rebranche le câble si besoin, puis « Actualiser ». |
| « L'app PhotoRestore n'a pas été trouvée sur cet iPhone. … » | L'app n'est pas installée, ou tu l'as renommée. | Installe-la ([Installation](installation.md)), ou saisis son identifiant dans le champ « App sur l'iPhone » et valide avec Entrée. |
| « L'iPhone est verrouillé : déverrouille-le et ouvre PhotoRestore avant de lancer un transfert. » | L'iPhone est verrouillé. | Déverrouille-le, ouvre PhotoRestore, puis « Actualiser ». |
| « iPhone injoignable : … » pendant un transfert | Le Mac n'arrive plus à joindre l'iPhone. | Vérifie câble, verrouillage et app au premier plan. Le transfert reprend seul. |
| « L'app a été relancée sur l'iPhone : la demande est renvoyée. » | PhotoRestore a été fermée puis rouverte pendant un export. | Rien : l'export repart du premier lot non confirmé. |
| « Lot … : la copie a échoué, nouvel essai… » | Une copie depuis l'iPhone a échoué. | Rien : le script réessaie. Vérifie le câble si ça se répète. |
| « Lot … : impossible de le récupérer. Rien n'est perdu, relance l'export pour reprendre. » | Cinq essais de copie ont échoué pour ce lot. | Vérifie le câble et la place sur le disque, puis relance l'export. |
| « Export arrêté par l'app : … » | L'app iPhone a refusé de continuer (voir plus bas). | Lis la raison qui suit. |
| « Le transfert s'est arrêté sur une erreur (voir le journal). Relance la même action pour reprendre. » | Le script s'est arrêté. | Ouvre « Journal détaillé » : les dernières lignes donnent la raison. |
| « Arrêté. Relance la même action sur le même dossier pour reprendre. » | Tu as cliqué sur « Arrêter ». | Relance quand tu veux. |
| « Le script … est absent de l'app : recompile-la depuis le dépôt complet. » | L'app Mac a été compilée sans les scripts du dépôt. | Recompile-la depuis le dossier complet du projet. |
| « Impossible de créer le dossier d'état de l'app. » | L'app n'a pas pu écrire dans `~/Library/Application Support/PhotoRestore/`. | Vérifie les droits et la place sur le disque du Mac. |

## Pendant une restauration

| Ce que tu vois | Cause | Quoi faire |
|---|---|---|
| `DEVICE manquant : …` ou `BUNDLE_ID manquant : …` | Le script ne sait pas quel iPhone ni quelle app viser. | Crée `config.local` ([Installation](installation.md#6-si-tu-préfères-la-ligne-de-commande)). |
| `Indique un dossier en argument ou définis SOURCE` | Aucun dossier donné. | Donne le dossier en argument. |
| `[lot] dossier introuvable : …` | Le chemin n'existe pas (disque non monté ?). | Vérifie le chemin. |
| `[lot] échec de la copie vers l'iPhone` | La copie a échoué : iPhone verrouillé ou débranché, app non installée, identifiant faux, iPhone plein. | Corrige la cause, puis relance : le script reprend à ce lot. |
| `[lot] échec de l'envoi du manifeste` | Même chose, juste après la copie des fichiers. | Relance. |
| Le script reste sur `copie terminée, import en cours sur l'iPhone…` | L'app n'est pas au premier plan, ou l'iPhone s'est verrouillé : l'import est en pause. | Déverrouille l'iPhone et rouvre PhotoRestore. Le script attend sans limite de temps. |
| `[lot] déjà fait, sauté` alors que tu veux le renvoyer | Le script a gardé le bilan de ce lot. | Supprime `state/<lot>.json`. Dans l'app Mac, décoche « Reprendre une restauration interrompue ». |
| Un lot est sauté alors qu'il n'a jamais été envoyé | Un autre dossier du même nom a déjà été restauré. | Renomme le dossier, ou supprime `state/<lot>.json`. |
| Tout est importé en double | L'app n'a pas l'accès complet : pas de détection des doublons. | Donne l'accès complet, puis fusionne dans l'album « Doublons » de Photos. |
| Certaines photos sont en double malgré l'accès complet | Elles ont été renommées, redatées ou converties depuis. | Voir [la règle des doublons](albums-favorites-duplicates.md#dans-le-doute-lapp-importe). |
| Les albums et favoris ne reviennent pas | Le dossier ne vient pas d'un export PhotoRestore, ou l'app n'a pas l'accès complet. | Voir [Albums et favoris](albums-favorites-duplicates.md#albums-et-favoris). |
| Une Live Photo revient en deux éléments | iOS a refusé la paire (`brokenLivePairs` dans le bilan). | Rien à faire : la photo et la vidéo sont là, séparément. |

### Un fichier est en échec

Le bilan du lot donne son nom dans `failed`, et le journal de l'app contient une ligne « ÉCHEC <nom> : <raison donnée par iOS> ».

Le fichier refusé a été déplacé dans `failed/<lot>/`, dans le dossier de l'app sur l'iPhone. L'original est toujours sur le Mac.

Ce qui marche souvent : **renvoyer le fichier seul**. Copie-le dans un nouveau dossier, puis restaure ce dossier.

```sh
mkdir ~/essai-photo
cp ~/Photos-iPhone/113APPLE/IMG_3001.PNG ~/essai-photo/
./restore.sh ~/essai-photo
```

## Pendant un export

| Ce que tu vois | Cause | Quoi faire |
|---|---|---|
| `Option inconnue : …`, `Valeur numérique attendue : …`, `Date illisible : … (attendu AAAA-MM-JJ)`, `--lot-size et --lot-count doivent être supérieurs à 0`, `Indique le dossier de destination` | La commande est mal écrite. | Voir les [options](export.md#options), ou `./export.sh --help`. |
| `iPhone injoignable (verrouillé, débranché, ou app non installée ?). Nouvel essai dans 10 s…` | Le script n'arrive pas à déposer sa demande. | Vérifie câble, verrouillage, app installée et identifiants. Le script réessaie tout seul. |
| `[lot] iPhone injoignable, en attente…` | La liaison est coupée en cours d'export. | Même chose. Le script reprend seul. |
| `[lot] l'app a été relancée, demande renvoyée…` | PhotoRestore a été fermée puis rouverte. | Rien. |
| `[lot] N fichiers reçus au lieu de M` ou `fichier manquant ou de mauvaise taille : …` | La copie d'un lot est incomplète. | Rien : le script recopie le lot, jusqu'à cinq essais. |
| `[lot] impossible de récupérer ce lot. Rien n'est perdu : relance le script pour reprendre.` | Cinq essais ont échoué. | Vérifie le câble et la place sur la destination, puis relance. |
| `[lot] accusé de réception non envoyé, nouvel essai dans 10 s…` | Le lot est bien reçu, mais le Mac n'arrive pas à le dire à l'iPhone. | Vérifie la liaison. Le script réessaie. |
| `Export arrêté par l'app : L'app n'a pas l'accès complet aux photos (Réglages > PhotoRestore > Photos).` | Sans accès complet, l'app ne peut pas lire la photothèque. | Donne l'accès complet, relance l'app, puis l'export. |
| `Export arrêté par l'app : Plus assez de place libre sur l'iPhone pour préparer un lot (il faut au moins 500 Mo).` | L'iPhone est trop plein pour préparer un lot. | Libère de la place sur l'iPhone, puis relance. Ce cas n'a pas été testé en conditions réelles. |
| `ATTENTION : … ne fait pas …. Relance le script pour compléter.` | Le compte final n'y est pas. | Relance le script vers le même dossier. |
| Le script n'avance plus, sans message | L'app n'est pas au premier plan, ou l'iPhone s'est verrouillé. | Déverrouille l'iPhone et rouvre PhotoRestore. |

### Des éléments sont en échec

Le détail est dans `.photorestore/failed.txt`, dans le dossier de destination : identifiant, nom, raison. Les raisons possibles :

| Raison | Sens |
|---|---|
| `pas de fichier d'origine` | L'élément n'a pas de fichier d'origine lisible dans la photothèque. |
| `aucune donnée reçue pendant 120 s (original dans iCloud et réseau absent ?)` | L'original est dans iCloud et n'a pas pu être téléchargé. Connecte l'iPhone à Internet et relance. |
| `impossible de créer le fichier` | L'app n'a pas pu écrire dans son dossier (iPhone plein ?). |
| Un autre texte | L'erreur renvoyée par iOS pour cet élément. |

Les éléments en échec sont **retentés à chaque nouveau lancement** de l'export vers le même dossier.

## Lire le journal de l'app iPhone

L'app tient un journal, `log.txt`, dans son dossier. Chaque ligne commence par la date et l'heure (en temps universel).

**Sur l'iPhone :** app Fichiers > Sur mon iPhone > PhotoRestore. Tu y vois `log.txt` et le dossier `failed`.

**Depuis le Mac :**

```sh
xcrun devicectl device copy from --device "<identifiant de l'iPhone>" \
  --domain-type appDataContainer --domain-identifier "<identifiant de l'app>" \
  --source Documents/log.txt --destination ./log.txt
```

Ce qu'on y trouve :

| Ligne | Sens |
|---|---|
| `Photothèque analysée : N éléments en S s` | Analyse faite avant un lot. |
| `Lot … : N éléments, M fichiers ignorés, détection des doublons active` (ou `inactive`) | Début d'un lot. |
| `Doublon sauté : …` | Fichier déjà présent, non importé. |
| `… : même nom qu'un élément de la photothèque, mais date, dimensions ou durée différentes. Importé.` | Faux ami : même nom, mais pas le même élément. |
| `ÉCHEC … : …` | Fichier refusé par iOS, avec la raison. |
| `Paire Live Photo refusée pour … : …` | La paire a été importée en deux éléments séparés. |
| `Album créé : …`, `Album « … » : N éléments ajoutés` | Remise des albums. |
| `Favoris non remis : …`, `Album « … » non complété : …` | iOS a refusé une modification ; la raison suit. |
| `Lot … terminé : …` | Bilan du lot. |
| `Export demandé : …`, `Export, lot … : …`, `ÉCHEC export … : …`, `Export terminé : …` | Déroulement d'un export. |
| `Export refusé : accès complet aux photos non accordé` | Voir plus haut. |
| `Demande d'export illisible, ignorée` | La demande du Mac est arrivée abîmée. Relance l'export. |

## Si rien de tout cela ne correspond

Voir [Obtenir de l'aide](help.md) : comment poser ta question, et quoi y mettre.
