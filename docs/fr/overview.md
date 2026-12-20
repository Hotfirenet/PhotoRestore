# Vue d'ensemble

[English](../en/overview.md) · [Sommaire](README.md)

## À quoi sert PhotoRestore

PhotoRestore fait deux choses, par le Wi-Fi ou le câble, et sans iCloud :

- **Exporter** : copier les photos et vidéos d'un iPhone dans un dossier du Mac (ou d'un disque externe), avec leurs albums et leurs favoris.
- **Restaurer** : remettre un dossier de photos dans la photothèque d'un iPhone, à leur date d'origine.

C'est un outil de transfert. Ce n'est pas un remplaçant de l'app Photos : il ne classe rien, n'affiche rien, ne synchronise rien en continu.

Cas typiques :

- changer d'iPhone quand le forfait iCloud est trop petit pour la photothèque ;
- garder une copie de ses photos sur un disque, puis les remettre plus tard ;
- remettre sur un iPhone un dossier de photos venu d'ailleurs (un autre téléphone, une vieille sauvegarde).

## Comment ça marche

iOS ne laisse pas un ordinateur écrire dans la photothèque. PhotoRestore passe donc par une petite app installée sur l'iPhone :

1. Le Mac dépose des fichiers dans le dossier de cette app, ou vient les y chercher.
2. L'app, elle, a le droit de lire et d'écrire dans la photothèque. Elle fait le lien.

Tout se fait par lots, un seul à la fois, pour ne pas remplir l'iPhone.

Pendant un transfert, garde PhotoRestore ouverte au premier plan sur l'iPhone, déverrouillé. Pour un export, sur iOS 26 et suivants, l'export peut continuer en arrière-plan si iOS l'accepte : voir [Exporter](export.md#utiliser-liphone-pendant-lexport).

Le projet contient trois morceaux :

| Morceau | Rôle |
|---|---|
| L'app iPhone `PhotoRestore` | Lit et écrit dans la photothèque. |
| L'app Mac `PhotoRestoreMac` | Deux boutons : exporter, restaurer. Elle lance les scripts à ta place. |
| Les scripts `export.sh` et `restore.sh` | La même chose en ligne de commande. |

Le Mac et l'iPhone se parlent de deux façons, au choix :

- **Wi-Fi** : les deux apps échangent directement sur ton réseau local, une fois saisi sur le Mac le code affiché par l'iPhone. Xcode n'intervient pas dans le transfert.
- **Câble** : par `devicectl`, un outil fourni avec Xcode. C'est environ deux fois plus rapide sur la seule installation mesurée.

Le détail est dans [Choisir la liaison](installation.md#6-choisir-la-liaison-wi-fi-ou-câble).

## Deux façons d'obtenir les apps

**1. Les apps officielles.** C'est la voie simple : l'app iPhone par l'App Store ou TestFlight, l'app Mac en téléchargement signé. **Elles ne sont pas encore publiées : c'est à venir.**

**2. Compiler toi-même.** Le code est ouvert, sous licence MIT. PhotoRestore demande l'accès à toutes tes photos : si tu n'as pas envie de faire confiance à une app compilée par quelqu'un d'autre pour ça, la méfiance est légitime. Tu peux lire le code, forker le dépôt et faire le build toi-même. C'est la seule voie disponible aujourd'hui, et c'est celle que décrit la page [Installation](installation.md).

Dans les deux cas, rien ne quitte l'iPhone et le Mac : les fichiers passent de l'un à l'autre, par le câble ou par ton réseau local, et nulle part ailleurs. Tu n'as pas à nous croire sur parole, c'est vérifiable dans le code.

## Ce qu'il te faut

Pour compiler toi-même, la seule voie pour l'instant :

- Un **Mac** avec **Xcode** installé (gratuit, sur l'App Store). Xcode sert à installer l'app sur l'iPhone. Pour le transfert lui-même, il n'est nécessaire qu'en liaison « Câble » : c'est lui qui fournit l'outil `devicectl`. L'app Mac demande macOS 14 ou plus récent.
- Un **iPhone sous iOS 17 ou plus récent**, relié au Mac par son **câble** pour l'installation de l'app. Pour le transfert : le câble, ou le **même réseau Wi-Fi** que le Mac.
- Un **identifiant Apple** ajouté dans Xcode. Un compte gratuit suffit.
- Le **mode développeur** activé sur l'iPhone.
- De la **place libre** : sur l'iPhone pour une restauration (la taille des photos à remettre), sur le Mac ou le disque pour un export.

L'[installation](installation.md) détaille chaque point.

## Ce qui est conservé

| | Export | Restauration |
|---|---|---|
| Fichiers d'origine (HEIC, JPG, MOV…) | Oui, tels quels | Oui |
| Date de prise de vue | Oui | Oui |
| Live Photos | Oui : l'image et sa vidéo, côte à côte | Oui : la paire redevient une Live Photo |
| Favoris | Oui | Oui, si le dossier vient d'un export PhotoRestore |
| Albums créés par toi | Oui (le nom de l'album, avec ses dossiers) | Oui, si le dossier vient d'un export PhotoRestore |
| État « masqué » | Oui | Oui pour un élément nouvellement importé |

## Ce qui n'est pas conservé

- **Les retouches faites sur l'iPhone.** C'est l'original qui est exporté ; l'élément est seulement signalé comme retouché.
- **Les albums partagés, les albums vides et les dossiers d'albums vides.**
- **Les éléments de « Supprimés récemment ».**
- **Les albums et les favoris d'une sauvegarde faite autrement** (sauvegarde Finder, copie manuelle) : un simple dossier de photos ne contient pas cette information.

Les règles précises sont dans [Albums, favoris et doublons](albums-favorites-duplicates.md).

## Ce qui a été vérifié, et ce qui ne l'a pas été

À titre d'exemple, une restauration réelle de 17 751 fichiers (66 Go) par câble sur un iPhone 14 a pris 57 minutes.

Les points suivants sont écrits dans le code mais **n'ont pas été testés en conditions réelles** :

- la remise des favoris à la restauration ;
- l'export d'originaux restés dans iCloud (« Optimiser le stockage de l'iPhone ») ;
- le comportement quand l'iPhone est presque plein ;
- un export complet d'une très grosse photothèque : les essais ont porté sur des échantillons de quelques dizaines à 120 éléments ;
- en Wi-Fi : une coupure du Wi-Fi en plein transfert, et plusieurs iPhone sur le même réseau. Le transfert avec un iPhone complètement débranché a été essayé (quelques lots d'environ 1 Go, puis de petits lots), pas un export complet.

Commence donc toujours par un petit essai, comme l'expliquent les pages [Exporter](export.md) et [Restaurer](restore.md).
