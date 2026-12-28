<p align="center">
  <img src="docs/banniere.png" alt="Fast Track Ultra : le pilote qui la fait revivre sur les Mac actuels. La carte son vue de trois quarts, une guitare branchée sur l'entrée 1.">
</p>

<p align="center">
  <a href="#installer"><b>Installer</b></a>
  &nbsp;·&nbsp; <a href="#jouer-de-la-guitare-dans-ableton-live"><b>Premier son</b></a>
  &nbsp;·&nbsp; <a href="docs/Notice-Fast-Track-Ultra.pdf"><b>Notice PDF</b></a>
  &nbsp;·&nbsp; <a href="#ce-qui-est-vérifié">Ce qui est vérifié</a>
  &nbsp;·&nbsp; <a href="#dépannage">Dépannage</a>
  &nbsp;·&nbsp; <a href="#fonctionnement">Fonctionnement</a>
</p>

<p align="center">
  <a href="https://github.com/sebus066/fast-track-ultra/actions/workflows/compiler.yml"><img src="https://github.com/sebus066/fast-track-ultra/actions/workflows/compiler.yml/badge.svg" alt="État de la compilation"></a>
</p>

# Fast Track Ultra pour macOS

Un pilote audio libre pour la carte son **M-Audio Fast Track Ultra** (USB `0763:2080`), Apple Silicon compris.
L'ancien pilote du constructeur est une extension noyau Intel, qui ne se charge plus. Celui-ci tourne en dehors du
noyau, et la carte apparaît dans macOS et dans les logiciels de musique comme n'importe quelle autre.

*Unofficial user-space Core Audio driver for the M-Audio Fast Track Ultra on modern macOS.*

> [!IMPORTANT]
> **Version 0.2.1, en développement.** L'enregistrement et l'écoute directe au casque fonctionnent. Le son du Mac
> par les sorties de la carte n'a pas encore été confirmé à l'oreille : baissez ses volumes avant le premier essai.

## Installer

Il faut macOS 13 ou plus récent, sur Mac à puce Apple ou Intel.

> [!NOTE]
> L'image disque n'est pas encore jointe à la 0.2.1 : elle attend sa certification par Apple, sans laquelle macOS la
> bloquerait. D'ici là, dépliez « Compiler soi-même » plus bas.

1. Téléchargez l'image disque **Fast-Track-Ultra-….dmg** dans les
   [versions publiées](https://github.com/sebus066/fast-track-ultra/releases) et ouvrez-la.
2. Quittez vos logiciels de musique et baissez les volumes de la carte.
3. Double-cliquez sur **Fast Track Ultra**, puis sur **Installer**. macOS demande votre mot de passe et le son se coupe
   une seconde.

L'app installe le pilote, se range dans Applications et s'ouvre. Pour mettre à jour, recommencez avec la nouvelle image.
Pour retirer le pilote : menu **Fast Track Ultra > Retirer le pilote…**, puis mettez l'app à la corbeille.

<details><summary>Compiler soi-même</summary>

Il faut les outils de développement d'Apple (`xcode-select --install`).

```sh
git clone https://github.com/sebus066/fast-track-ultra.git
cd fast-track-ultra
make IDENTITE=-      # compile et signe pour ce Mac
make installer       # demande le mot de passe, coupe le son une seconde
make ouvrir IDENTITE=-      # compile et ouvre l'app de réglage
```

Sans `IDENTITE=-`, la signature utilise votre certificat « Developer ID Application ».
`make installeur` fabrique l'image disque. `make desinstaller` retire le pilote.

</details>

Le pilote n'installe ni extension noyau ni programme de fond, ne demande pas d'affaiblir la sécurité du Mac et ne
touche jamais au micrologiciel de la carte.

**Branchez aussi le bloc secteur 5 V.** D'après le manuel, sur la seule alimentation USB, la carte n'active que les
entrées et sorties analogiques 1 et 2, plus le S/PDIF. Les autres voies restent muettes.

## Jouer de la guitare dans Ableton Live

1. Branchez la guitare sur l'entrée **1**, en façade, et mettez le bouton blanc voisin sur **Front**.
2. Lancez `make niveau` et montez **Ch1** : en jouant fort, visez environ −8 dB.
3. Dans les réglages audio de Live, choisissez **Fast Track Ultra** en entrée et le Mac en sortie.
4. Sur une piste audio, choisissez **Ext. In**, l'entrée **1**, puis mettez **Monitor** sur **In**.

La même recette vaut pour les autres logiciels : la carte en entrée, le Mac en sortie, l'écoute de la piste activée.

## L'app de réglage

<img src="docs/app.png" alt="La console : une tranche par entrée et par paire de voies du Mac, avec curseur, panoramique et niveau.">

Elle se trouve dans Applications après l'installation.

- **Mixage** séparé pour chaque casque et chaque sortie : niveau, panoramique, coupure, solo, annulation.
- **Niveaux** des 8 entrées et du son du Mac, avec plus haut niveau atteint et témoin de saturation.
- **Effets** : réverbération et écho, au choix dans les casques, sur le Mac ou les deux.
- **Scènes** : garder un mixage et le rappeler d'un clic.
- **Aussi sur le Mac** : le son sort en même temps au casque de la carte et sur les haut-parleurs du Mac ou un écran.
  L'app doit rester ouverte, et macOS demande l'accès au micro la première fois.
- **Fréquence**, choix de la carte comme sortie ou entrée du Mac, pertes et reprises.
- **Installation, mise à jour et retrait du pilote** depuis l'app.

<img src="docs/app-prises.png" alt="La page Prises : l'arrière de la carte avec un voyant par prise, et la grille qui relie les sources aux sorties.">

La page **Prises** montre l'arrière de la carte : voyant de signal sur chaque prise, grille de liaison entre sources
et sorties, son d'essai par sortie, messages MIDI reçus, note d'essai et relais d'un clavier USB vers MIDI Out.

<img src="docs/app-effets.png" alt="La page Effets : six réverbérations, deux échos, trois réglages, un curseur par source et un par sortie, et le choix entre casque, Mac ou les deux.">

La page **Effets** règle une réverbération ou un écho, et l'endroit où on l'entend :

- **Casque :** la carte le calcule, sans retard et sans logiciel ouvert. D'après le constructeur, on ne l'entend que sur
  les sorties 1 à 4 et leurs casques.
- **Mac :** l'app le calcule pour les entrées de la carte, quand « Aussi sur le Mac » est allumé. Le son est proche de
  celui de la carte, pas identique.
- **Les deux.** Dans aucun cas l'effet n'est enregistré par les logiciels de musique.

**Ce que l'app ne peut pas régler :** les gains, les boutons Front/Rear, le 48 V et les volumes des casques sont des
boutons de la carte. Elle n'indique pas au Mac s'ils sont actifs, ni si le bloc secteur 5 V est branché.
La synchronisation sur un appareil externe, dont l'entrée S/PDIF a besoin, n'est pas encore gérée.

**Vérifié sur une vraie carte :** l'affichage, les niveaux et le passage du son vers le Mac, sans trou et sans rien émettre.
**Vérifié à l'oreille :** l'effet calculé par le Mac.
**Pas encore :** les effets de la carte, dont les commandes viennent du pilote Linux et n'ont été essayées ici que sur une
carte simulée, l'écoute double à l'oreille, le son d'essai et les prises MIDI rondes avec un appareil branché.

## S'entendre sans logiciel

Casque branché sur la prise **1** de la carte, boutons de volume au minimum :

```sh
make ecoute          # entrées 1 à 4 dans les deux écouteurs, sans retard
make ecoute-non      # coupe cette écoute, pour ne s'entendre qu'à travers un logiciel
```

Le réglage est gardé et rétabli à chaque branchement. Le son est celui de l'instrument, sans simulation d'ampli.

## Notices

| Document | Contenu |
|---|---|
| **[Notice de la carte et du pilote](docs/Notice-Fast-Track-Ultra.pdf)** (PDF, français, 10 pages) | façade et arrière, branchements, installation, réglages, dépannage, caractéristiques |
| [Guide d'origine de M-Audio](https://c3.zzounds.com/media/071206_FTUltra_UG_EN01-a4d756ff6b3b638a95d99cecca31fa70.pdf) (PDF, anglais, 2007) | document du constructeur, hébergé par un revendeur |

Le guide d'origine est protégé par le droit d'auteur : il n'est donc pas recopié ici. Son panneau de réglage et ses
instructions pour Windows et les anciens Mac concernent l'ancien pilote.

## Ce qui est vérifié

| | État |
|---|---|
| Entrée 1 dans Ableton Live 12 | ✅ à l'écoute, à 44,1 kHz avec un tampon de 128, 11 minutes sans paquet perdu |
| 44,1 / 48 / 88,2 / 96 kHz | ✅ dans les deux sens, sur des essais de quelques secondes |
| Tampons de 64 trames | ✅ par simulation de l'hôte, à 44,1, 48 et 96 kHz |
| Son du Mac par les sorties et casques de la carte | ⏳ données envoyées sans erreur, pas encore entendu |
| Reprise après une panne USB | ⏳ réussie face à une carte simulée, pas encore vue sur la vraie |
| MIDI | ⏳ port reconnu par macOS sans pilote, pas encore essayé avec des notes |
| Entrées 3 à 6 | ⏳ pas encore essayées, bloc secteur nécessaire |
| Débranchement et rebranchement | ✅ la carte réapparaît, essayé deux fois sans musique en cours |
| Débranchement en pleine lecture, longues sessions | ⏳ pas encore essayés |
| Latence mesurée par câble | ⏳ à faire |
| Écoute directe (`make ecoute`) | ✅ guitare entendue des deux côtés, dans le casque de la carte |
| App de réglage et table de mixage | ⏳ réussies face à une carte simulée, pas encore essayées sur la vraie |
| Fast Track Ultra 8R | ❌ non prise en charge |

Essais faits sur un Mac Apple Silicon, sous macOS 26.1. Le pilote est aussi compilé pour les Mac Intel, sans y avoir été essayé.

## Outils

| Commande | Effet |
|---|---|
| `make niveau` | affiche le niveau de chaque entrée pendant 20 s |
| `make etat` | affiche les compteurs du pilote et la sortie choisie dans macOS |
| `make bip` | joue des bips doux sur les sorties 1 et 2 de la carte |
| `make endurance` | démarre et arrête la carte 60 fois de suite, en silence, sans autre logiciel qui l'utilise |
| `make simulation` | essaie le moteur contre une carte simulée et ses pannes, sans matériel ni son |
| `make midi` | liste les ports MIDI et compte les notes reçues |

## Dépannage

**Aucun son, alors que la carte apparaît.** Quand elle est choisie comme sortie, le son ne sort que de ses propres
prises, jamais des haut-parleurs du Mac. Branchez un casque sur la prise 1 ou des enceintes sur les sorties 1 et 2.

**Live n'a plus de son après une installation du pilote.** Il peut perdre sa sortie audio : choisissez-la de nouveau
dans ses réglages.

**La carte reste muette d'un coup.** Débranchez et rebranchez son câble USB. La 0.1.1 pouvait rester bloquée après un
démarrage raté. C'est arrivé une fois, juste après la validation d'un plugin (`auval`) pendant que Live jouait ; la
cause exacte n'est pas connue. Depuis la 0.1.2, le pilote referme et rouvre la carte quand elle refuse de démarrer.
Depuis la 0.1.3, il réessaie aussi tant qu'un logiciel l'utilise.

## Fonctionnement

- `src/moteur.c` dialogue avec la carte. Chaque paquet envoyé reprend la taille du paquet reçu : la carte reste
  maîtresse de l'horloge, et les deux sens partagent une même ligne de temps.
- `src/pilote.c` présente la carte à Core Audio (AudioServerPlugIn).
- `essais/essai_moteur.c` et `essais/essai_pilote.c` vérifient chaque partie sans rien installer et n'envoient que du
  silence. `make essai` lance le second, carte branchée et pilote non installé (sinon, il occupe déjà la carte).
- `essais/essai_simule.c` remplace la carte par une fausse, qui perd des paquets, se tait ou refuse des réglages.
- `docs/source/` contient le modèle 3D de la bannière (`make banniere`) et le texte de la notice (`make notice`).

## Participer

Un problème, ou un essai réussi sur un autre Mac ? [Ouvrez un signalement](https://github.com/sebus066/fast-track-ultra/issues/new/choose).
Le [guide de contribution](CONTRIBUTING.md) explique comment compiler et essayer sans risque pour les oreilles, et le
[journal](CHANGELOG.md) liste les changements de chaque version.

## Remerciements

Le code est original, mais il doit beaucoup aux constats publiés par deux projets libres (MIT) :
[FastTrackUltra-AppleSilicon](https://github.com/bbatarelo/FastTrackUltra-AppleSilicon) de Bruno Batarelo et
[fasttrack-ultra-8r-macos](https://github.com/anagstez/fasttrack-ultra-8r-macos) d'anagstez.

Projet indépendant, sans lien avec M-Audio, inMusic ou Avid. Les marques citées appartiennent à leurs propriétaires.
Licence [MIT](LICENSE).
