# Questions fréquentes

[English](../en/faq.md) · [Sommaire](README.md)

## Confiance et vie privée

### Puis-je faire confiance à l'app ?

C'est une bonne question à se poser : PhotoRestore demande l'accès à toute ta photothèque.

Tu as deux façons d'obtenir les apps :

- **Les apps officielles** (App Store ou TestFlight pour l'iPhone, téléchargement signé pour le Mac). C'est la voie simple. **Elles ne sont pas encore publiées : c'est à venir.**
- **Compiler toi-même.** Le code est ouvert, sous licence MIT. Si tu ne veux pas confier tes photos à une app compilée par quelqu'un d'autre, tu peux lire le code, forker le dépôt et faire le build toi-même : tu installes alors exactement ce que tu as lu. C'est la seule voie disponible aujourd'hui, décrite dans [Installation](installation.md).

Dans les deux cas, ne nous crois pas sur parole : tout ce qui suit se vérifie dans le code.

### Mes photos partent-elles quelque part ?

Non. Les fichiers vont de l'iPhone au Mac, ou du Mac à l'iPhone, et nulle part ailleurs : par le câble, ou par ton réseau local en Wi-Fi. Dans ce second cas la connexion est chiffrée, et ne s'ouvre qu'avec le code affiché sur l'iPhone ; un export demande en plus ton accord sur l'iPhone. L'app ne contacte aucun serveur sur Internet, il n'y a ni compte à créer, ni statistiques, ni publicité.

Une seule chose passe par Internet, et elle ne sort rien de chez toi : pendant un export, si un original n'est plus stocké sur l'iPhone, iOS le télécharge depuis ton propre iCloud.

### Le transfert par Wi-Fi est-il sûr ?

Oui, sur un réseau de confiance. Ce qui protège :

- **Le code.** L'iPhone n'accepte que qui connaît son code de 12 caractères, rangé dans son trousseau (hors des sauvegardes).
- **Le chiffrement.** Toute la connexion est chiffrée, avec des clés éphémères : une connexion enregistrée ne peut pas être déchiffrée plus tard, même si le code finit par être connu.
- **L'accord sur l'iPhone.** Pour un export, l'iPhone affiche « Autoriser l'export ? » : il faut toucher « Autoriser », une fois par lancement de l'app iPhone.
- **Le confinement.** Le service ne donne accès qu'au dossier de travail de l'app, jamais directement à la photothèque, et ne supprime rien.

La limite : quelqu'un qui se fait passer pour ton iPhone sur le réseau peut obtenir de quoi essayer des codes hors ligne. Avec 60 bits et un calcul volontairement lent à chaque essai, c'est hors de portée en pratique, mais sur un réseau partagé, préfère le câble ou un réseau de confiance. En cas de doute, touche « Nouveau code » sur l'iPhone. Voir [ce que vaut la protection du Wi-Fi](installation.md#ce-que-vaut-la-protection-du-wi-fi).

### Que lit l'app, exactement ?

Avec l'accès complet :

- pour repérer les doublons : le nom, la date, les dimensions ou la durée de chaque élément ;
- pour un export : les fichiers d'origine, les albums et les favoris.

Le journal de l'app (`log.txt`) contient des noms de fichiers, de lots et d'albums. Il reste sur l'iPhone, sauf si tu le copies toi-même.

### L'app peut-elle supprimer mes photos ?

Non. L'export ne modifie jamais la photothèque. La restauration ne fait qu'ajouter : elle ne supprime rien, ne retire rien d'un album, ne retire aucun favori. Et rien n'est modifié dans le dossier source sur le Mac.

## Matériel et installation

### Pourquoi faut-il Xcode ?

Tant que les apps officielles ne sont pas publiées, c'est Xcode qui compile les deux apps et installe celle de l'iPhone. Pour le transfert lui-même, Xcode n'est nécessaire qu'en liaison « Câble » : c'est lui qui fournit `devicectl`, l'outil qui transporte les fichiers par le câble. En Wi-Fi, les deux apps se parlent directement.

Xcode est gratuit. Tu n'as pas à savoir programmer : il suffit de copier quelques commandes.

### Faut-il un compte développeur payant ?

Non, un identifiant Apple gratuit suffit. La seule contrainte : l'app expire au bout de 7 jours et il faut alors la réinstaller. C'est largement assez pour un transfert.

### Wi-Fi ou câble, que choisir ?

Les deux fonctionnent, pour l'export comme pour la restauration.

- **Wi-Fi** : pas de câble ni de Xcode pendant le transfert. Il suffit que le Mac et l'iPhone soient sur le même réseau, et de saisir sur le Mac le code affiché par l'iPhone.
- **Câble** : plus rapide. Sur la seule installation mesurée, un fichier de 300 Mo passe en 8 secondes environ par le câble (près de 37 Mo/s), contre 17 secondes environ par le Wi-Fi (près de 17 Mo/s). Le Wi-Fi dépend beaucoup du réseau.

Pour une grosse photothèque, préfère le câble. Et réserve le Wi-Fi à un réseau de confiance : voir [ce que vaut sa protection](installation.md#ce-que-vaut-la-protection-du-wi-fi).

### Puis-je utiliser l'iPhone pendant le transfert ?

Non, pas pour une restauration (pour un export, voir la question suivante). PhotoRestore doit rester ouverte au premier plan, iPhone déverrouillé. Si tu changes d'app ou si l'iPhone se verrouille, le transfert se met en pause ; il reprend quand tu reviens dans l'app. L'app empêche la mise en veille tant qu'elle est à l'écran.

### Puis-je utiliser mon iPhone pendant un export ?

Oui, sur iOS 26 et suivants, si iOS l'accepte. Quand tu touches « Autoriser » dans l'alerte d'export, l'app demande à iOS de poursuivre l'export hors de l'écran. Si iOS accepte, l'export peut continuer quand tu changes d'app ou que tu verrouilles l'écran, et iOS affiche sa progression. iOS peut l'interrompre à tout moment : l'export se met alors en pause, et reprend quand tu rouvres l'app. Avant iOS 26, l'app doit rester au premier plan. Cette fonction est encore en cours d'essai : en cas de doute, garde PhotoRestore au premier plan. Voir [Exporter](export.md#utiliser-liphone-pendant-lexport).

### Combien de temps le Mac attend-il l'iPhone pendant un export ?

Sans limite de temps, tant que l'app Mac reste ouverte. Il retente toutes les 10 secondes (5 secondes en attente d'un lot), même si l'app iPhone est fermée pendant la copie d'un lot, et l'export reprend seul au retour de l'iPhone (si l'app iPhone a été relancée, une fois l'alerte « Autoriser l'export ? » acceptée). Seuls les vrais échecs de copie ou de vérification s'arrêtent après cinq essais, sans rien perdre. Si le Mac ne donne aucun signe pendant 15 minutes, l'iPhone libère la place du lot qu'il gardait prêt ; le Mac le redemande à son retour. Voir [Reprise après une interruption](export.md#reprise-après-une-interruption).

### Comment connaître la version des apps ?

Elle est affichée en bas de l'écran des deux apps (« v0.8.0 (1) » par exemple). Les deux doivent afficher la même ; donne-la quand tu demandes de l'aide.

## Photothèques et fichiers

### Ça tient sur une grosse photothèque ?

C'est fait pour :

- tout passe par **lots**, un seul à la fois, donc l'iPhone ne se remplit pas ;
- les fichiers sont écrits **au fil de l'eau**, jamais chargés en entier en mémoire ;
- un fichier illisible **n'arrête rien** : il est noté et le transfert continue ;
- après une coupure, on **reprend** au premier lot non terminé.

Ce qui a été mesuré : une restauration de 17 751 fichiers (66 Go) en 57 minutes, par câble, sur un iPhone 14. L'export, lui, n'a été essayé que sur des échantillons d'au plus 120 éléments : un export complet d'une grosse photothèque reste à valider. Commence par un essai, et regarde le bilan à la fin.

### Combien de place faut-il ?

- **Restauration** : sur l'iPhone, la taille des photos à remettre. Chaque fichier est déplacé dans la photothèque puis disparaît du dossier de l'app : il ne faut pas le double.
- **Export** : sur le Mac ou le disque, la taille de la photothèque. Sur l'iPhone, de quoi préparer un lot (1 Go par défaut) en gardant 500 Mo de libres.

### Et si mes originaux sont dans iCloud ?

Avec « Optimiser le stockage de l'iPhone », l'iPhone ne garde que des versions allégées. Pendant un export, l'app demande à iOS de télécharger les originaux. Si plus rien n'arrive pendant 2 minutes pour un élément, il est noté en échec et l'export continue ; il sera retenté au lancement suivant.

Ce cas n'a pas été testé en conditions réelles. Garde l'iPhone connecté à Internet, et vérifie les échecs à la fin.

### Les Live Photos sont-elles conservées ?

Oui. À l'export, une Live Photo donne deux fichiers du même nom : l'image et sa vidéo (`IMG_1234.HEIC` et `IMG_1234.MOV`). À la restauration, une image et un `.mov` du même nom dans le même dossier redeviennent une Live Photo.

Si iOS refuse la paire, les deux fichiers sont importés séparément : rien n'est perdu.

### Quels formats sont acceptés à la restauration ?

- Images : HEIC, HEIF, JPG, JPEG, PNG, WEBP, GIF, AVIF, TIF, TIFF, DNG.
- Vidéos : MOV, MP4, M4V.

Les autres fichiers sont ignorés. Un fichier d'un format accepté peut quand même être refusé par iOS ; il est alors noté en échec, voir le [dépannage](troubleshooting.md#un-fichier-est-en-échec).

### Mes retouches sont-elles conservées ?

Non. C'est l'original qui est exporté et restauré. L'export signale seulement les éléments retouchés.

### Les dates sont-elles conservées ?

Oui. La date vient du fichier lui-même ; s'il n'en a pas, de sa date de modification sur le Mac ; et pour un dossier issu d'un export PhotoRestore, de la date exacte notée à l'export. Voir [Restaurer](restore.md#ce-que-devient-chaque-fichier).

### Mes photos masquées sont-elles exportées ?

Seulement si l'album « Masquées » n'est pas verrouillé. Par défaut iOS le verrouille par Face ID, et cache alors ces photos à toutes les autres apps : l'export se termine sans erreur, mais sans elles. Désactive « Utiliser Face ID » dans Réglages > Apps > Photos le temps de l'export : voir [Exporter](export.md).

### Vais-je avoir des doublons ?

Pas si l'app a l'accès complet : ce qui est déjà sur l'iPhone est sauté. La règle est stricte, pour ne jamais écarter une photo à tort ; une photo renommée ou convertie entre-temps peut donc revenir en double. Voir [Doublons](albums-favorites-duplicates.md#doublons).

## Autres usages

### Je viens d'Android, ou j'ai juste un dossier de photos. Ça marche ?

Oui pour remettre des photos sur un iPhone : la restauration accepte n'importe quel dossier d'images et de vidéos dans les formats ci-dessus. Copie d'abord les photos sur le Mac, puis [restaure](restore.md) le dossier.

Les photos reviennent à leur date. Il n'y aura ni albums ni favoris, puisque le dossier ne contient pas cette information.

### Puis-je exporter pour aller vers Android ?

Le dossier exporté contient les fichiers d'origine, que tu peux copier où tu veux. Mais rien n'est prévu pour l'instant pour un autre téléphone : les albums et les favoris sont notés dans des fichiers `photorestore.json` que seul PhotoRestore sait lire, et une Live Photo y est une image accompagnée d'une vidéo séparée.

### Puis-je passer d'un iPhone à un autre ?

Oui, c'est le cas d'usage principal : [exporte](export.md) depuis l'ancien iPhone, puis [restaure](restore.md) le dossier sur le nouveau. L'app doit être installée sur les deux.

### Est-ce une sauvegarde complète de l'iPhone ?

Non. PhotoRestore ne s'occupe que des photos et des vidéos de la photothèque.

## Une autre question ?

Voir [Obtenir de l'aide](help.md).
