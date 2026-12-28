# Fast Track Ultra pour macOS

Pilote audio libre pour la carte son **M-Audio Fast Track Ultra** (USB `0763:2080`)
sur les Mac actuels, Apple Silicon compris. L'ancien pilote du constructeur est une
extension noyau Intel, qui ne se charge plus.

*Unofficial user-space Core Audio driver for the M-Audio Fast Track Ultra on modern macOS.*

> **En développement (0.1.0).** Le pilote passe ses essais hors du système, en silence.
> Il n'a pas encore été installé dans macOS, ni écouté, ni mesuré avec un câble.
> Baissez les volumes de la carte avant le premier essai.

## Ce qui est prévu et ce qui est vérifié

| | État |
|---|---|
| 8 entrées et 8 sorties, 24 bits | flux USB vérifié dans les deux sens, sans perte sur des essais de quelques secondes |
| 44,1 / 48 / 88,2 / 96 kHz | vérifié sur la carte |
| Tampons de 64 trames | vérifié par simulation de l'hôte à 44,1, 48 et 96 kHz |
| Branchement à chaud | écrit, pas encore essayé |
| Son réel, latence mesurée | à faire |
| MIDI | la carte est conforme à la norme USB MIDI ; à essayer |
| Table de mixage interne | à faire |
| Fast Track Ultra 8R | non prise en charge |

## Alimentation

Branchez le bloc secteur 5 V. D'après le manuel, sur la seule alimentation USB, la carte
n'active que les entrées et sorties analogiques 1 et 2, plus le S/PDIF : les autres voies
renvoient du silence.

## Construire et installer

Il faut macOS 13 ou plus récent et les outils de développement d'Apple (`xcode-select --install`).

```sh
make IDENTITE=-      # signature locale ; sans l'option, certificat « Developer ID Application »
make installer       # demande le mot de passe administrateur et relance le service audio
```

Pour le retirer : `make desinstaller`.

Le pilote n'installe ni extension noyau ni programme de fond, ne demande pas d'affaiblir la
sécurité du Mac et ne touche jamais au micrologiciel de la carte.

## Fonctionnement

- `src/moteur.c` dialogue avec la carte. Chaque paquet envoyé reprend la taille du paquet
  reçu : la carte reste maîtresse de l'horloge et les deux sens partagent une même ligne de temps.
- `src/pilote.c` présente la carte à Core Audio (AudioServerPlugIn).
- `essais/essai_moteur.c` et `essais/essai_pilote.c` vérifient chaque partie sans rien
  installer et n'envoient que du silence. `make essai` lance le second, carte branchée.

## Remerciements

Le code est original, mais il doit beaucoup aux constats publiés par deux projets libres (MIT) :
[FastTrackUltra-AppleSilicon](https://github.com/bbatarelo/FastTrackUltra-AppleSilicon) de Bruno Batarelo et
[fasttrack-ultra-8r-macos](https://github.com/anagstez/fasttrack-ultra-8r-macos) d'anagstez.

Projet indépendant, sans lien avec M-Audio, inMusic ou Avid. Licence [MIT](LICENSE).
