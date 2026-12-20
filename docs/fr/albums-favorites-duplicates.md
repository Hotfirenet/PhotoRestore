# Albums, favoris et doublons

[English](../en/albums-favorites-duplicates.md) · [Sommaire](README.md)

Ces trois fonctions demandent que l'app ait l'**accès complet** aux photos. Sans lui, la restauration importe tout, sans rien comparer et sans remettre ni albums ni favoris.

## Doublons

### Le principe

Avant chaque lot, l'app relit la liste de ce qui est dans la photothèque (« Analyse de la photothèque… »). Un fichier déjà présent n'est pas importé une seconde fois : il est compté dans « Doublons sautés » et noté dans le journal (« Doublon sauté »).

Tu peux donc sans risque :

- relancer une restauration interrompue ;
- restaurer sur un iPhone qui a déjà une partie des photos ;
- renvoyer deux fois le même dossier.

L'analyse ne lit que des noms, des dates et des dimensions, jamais les images. À titre d'exemple : 24 secondes pour 13 600 éléments sur un iPhone 14.

### La règle

Un fichier est considéré comme déjà présent seulement si **tout** concorde avec un élément de la photothèque :

1. **Le type** : image avec image, vidéo avec vidéo.
2. **Le nom d'origine**, extension comprise, sans tenir compte des majuscules. Pour une Live Photo, le nom de l'image et celui de sa vidéo.
3. **La date de prise de vue**, à la seconde près.
4. **Les dimensions** en pixels pour une image, ou **la durée** à une demi-seconde près pour une vidéo.

Deux précisions :

- **Fuseaux horaires.** L'heure écrite dans une photo ne dit pas toujours dans quel fuseau elle est exprimée. Pour une image, l'app accepte donc un écart de date qui soit un décalage horaire possible : un multiple exact de 15 minutes, de 14 heures au plus. Rien d'autre.
- **Éléments retouchés.** Si l'élément déjà présent a été retouché sur l'iPhone, ses dimensions et sa durée sont celles de la version retouchée. L'app ne les compare pas : le nom et la date suffisent.

### Une exception : les images sans nom

Pour certaines images, par exemple celles reçues par messagerie, Photos n'enregistre pas le nom du fichier mais un identifiant technique (du genre `34869bea-….jpg`). La comparaison par nom ne peut pas les retrouver.

L'app les reconnaît alors par leur **date exacte** (à la seconde près, sans tolérance de fuseau) et leurs **dimensions**, uniquement parmi les éléments qui portent un tel identifiant, et uniquement pour des images dont la date est connue exactement (fichier sans date interne, ou dossier issu d'un export PhotoRestore).

### Dans le doute, l'app importe

Le nom seul ne suffit pas : les compteurs `IMG_1234` des iPhone repartent de zéro et se recoupent d'un appareil à l'autre. Et un faux « doublon » serait grave : une photo ne serait pas restaurée, sans aucun message.

La règle est donc volontairement stricte. **Mieux vaut un doublon qu'une photo manquante.**

Conséquence : une photo déjà présente mais **renommée**, **redatée**, ou **réenregistrée dans un autre format ou une autre taille** est ajoutée une seconde fois. L'album « Doublons » de l'app Photos permet de fusionner ces cas ensuite.

Quand un fichier porte le même nom qu'un élément existant mais ne concorde pas, le journal le dit : « … : même nom qu'un élément de la photothèque, mais date, dimensions ou durée différentes. Importé. »

Les éléments de « Supprimés récemment » ne comptent pas comme présents.

## Albums et favoris

### D'où vient l'information

D'un seul endroit : le fichier `photorestore.json` que l'[export](export.md) écrit dans chaque lot. Pour chaque élément, il note sa date, s'il est favori, s'il est masqué, s'il a été retouché, et les albums qui le contiennent, avec leurs dossiers.

Un dossier de photos obtenu autrement (sauvegarde Finder, copie manuelle, autre téléphone) n'a pas ce fichier : les photos reviennent, sans albums ni favoris.

### À l'export

- Seuls les **albums que tu as créés** sont notés, par leur nom, avec les **dossiers d'albums** qui les contiennent.
- Ne sont pas notés : les **albums partagés**, les **albums vides** et les **dossiers vides** (un album n'existe dans l'export que par les éléments qu'il contient).
- Les albums automatiques de Photos (Favoris, Vidéos, Selfies…) ne sont pas des albums à toi : ils se reforment tout seuls.

### À la restauration

Pour un **élément nouvellement importé** :

- il retrouve sa date exacte ;
- il redevient favori s'il l'était ;
- il redevient masqué s'il l'était ;
- il est rangé dans ses albums.

Pour un **élément déjà présent** (un doublon, donc non réimporté) :

- il est quand même rangé dans ses albums ;
- il est marqué favori s'il l'était dans l'export ;
- son état « masqué » n'est pas touché.

Pour les albums : si un album du **même nom** existe déjà, il est réutilisé ; sinon il est créé. Un album rangé dans un dossier retrouve son dossier : les dossiers du même nom sont réutilisés, les autres recréés, et l'album est cherché dans ce dossier. Un export fait avant la version 0.8 ne contient pas les dossiers : ses albums reviennent au niveau principal. Un élément déjà dans l'album n'y est pas ajouté une seconde fois.

Cela permet de **rejouer un export sur un iPhone déjà restauré** pour y remettre les albums : tout est sauté comme doublon, mais les albums et les favoris sont complétés.

### Ce qui n'est jamais retiré

La restauration ne fait qu'ajouter :

- elle ne retire jamais un élément d'un album ;
- elle ne retire jamais un favori ;
- elle ne supprime jamais un album ;
- elle ne supprime jamais rien de la photothèque.

### Sans accès complet

L'app utilise seulement la date du fichier `photorestore.json`. Albums et favoris sont ignorés ; le bilan du lot l'indique par `"metadata":"ignorées"`.

## Limites à connaître

- **Retouches.** Les retouches faites sur l'iPhone ne sont ni exportées ni réappliquées. C'est l'original qui voyage. Dans une sauvegarde extraite d'un iPhone, les fichiers `.AAE` (qui décrivent les retouches) sont ignorés.
- **Deux albums du même nom.** Les albums sont reconnus par leur nom, dans leur dossier : deux albums homonymes rangés dans le même dossier (ou au niveau principal) sur l'iPhone d'origine se retrouvent fusionnés en un seul.
- **Favoris non testés.** La remise des favoris est écrite dans le code, mais n'a pas été vérifiée sur un vrai iPhone. La remise des albums, elle, l'a été sur un petit échantillon.
