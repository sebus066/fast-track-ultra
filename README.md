# Fast Track Ultra pour macOS

Pilote audio libre pour la carte son **M-Audio Fast Track Ultra** (USB `0763:2080`)
sur les Mac actuels, Apple Silicon compris. L'ancien pilote du constructeur est une
extension noyau Intel, qui ne se charge plus.

*Unofficial user-space Core Audio driver for the M-Audio Fast Track Ultra on modern macOS.*

> **En développement (0.1.2).** L'enregistrement fonctionne : une guitare sur l'entrée 1 a été
> jouée dans Ableton Live 12 sur un Mac Apple Silicon (macOS 26.1). Le son par les sorties de la
> carte n'a pas encore été entendu. Baissez les volumes de la carte avant le premier essai.

## Ce qui est vérifié

| | État |
|---|---|
| Entrée 1, dans Ableton Live | vérifié à l'écoute, 44,1 kHz, tampon de 128, sans paquet perdu pendant 11 minutes d'affilée |
| Sorties de la carte, casques compris | données envoyées sans erreur USB, mais son pas encore entendu |
| 44,1 / 48 / 88,2 / 96 kHz | flux vérifié dans les deux sens sur des essais de quelques secondes |
| Tampons de 64 trames | vérifié par simulation de l'hôte à 44,1, 48 et 96 kHz |
| Entrées 3 à 6 | pas encore essayées (bloc secteur nécessaire) |
| Reprise après un blocage de la carte | ajoutée en 0.1.2 : le pilote referme et rouvre la carte quand elle refuse de démarrer ; pas encore vue en conditions réelles |
| Branchement à chaud, longues sessions | pas encore essayés |
| Latence mesurée par câble | à faire |
| MIDI | port reconnu par macOS sans pilote ; pas encore essayé avec des notes |
| Table de mixage interne | le pilote relie chaque voie du Mac à la sortie de même numéro ; pas encore d'app de réglage |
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
  installer et n'envoient que du silence. `make essai` lance le second, carte branchée et
  pilote non installé (sinon, il occupe déjà la carte).

## Outils, une fois le pilote installé

| Commande | Effet |
|---|---|
| `make niveau` | affiche le niveau de chaque entrée pendant 20 s |
| `make etat` | affiche les compteurs du pilote et la sortie choisie dans macOS |
| `make bip` | joue des bips doux sur les sorties 1 et 2 de la carte |
| `make endurance` | démarre et arrête la carte 60 fois de suite, en silence ; à lancer sans autre logiciel qui l'utilise |
| `make midi` | liste les ports MIDI et compte les notes reçues pendant 10 s |

Pour écouter une entrée sur les haut-parleurs du Mac, choisissez dans le logiciel de musique
la Fast Track Ultra en entrée et le Mac en sortie, puis activez l'écoute de la piste.

## Problème connu

La version 0.1.1 pouvait rester muette après un démarrage raté : chaque essai suivant échouait aussi.
Cela s'est produit une fois, juste après la validation d'un plugin (`auval`) pendant qu'Ableton Live
jouait ; la cause exacte n'est pas connue. Si la carte reste muette malgré la 0.1.2, débranchez et
rebranchez son câble USB.

## Remerciements

Le code est original, mais il doit beaucoup aux constats publiés par deux projets libres (MIT) :
[FastTrackUltra-AppleSilicon](https://github.com/bbatarelo/FastTrackUltra-AppleSilicon) de Bruno Batarelo et
[fasttrack-ultra-8r-macos](https://github.com/anagstez/fasttrack-ultra-8r-macos) d'anagstez.

Projet indépendant, sans lien avec M-Audio, inMusic ou Avid. Licence [MIT](LICENSE).
