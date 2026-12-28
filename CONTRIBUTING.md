# Participer

Les essais sur d'autres Mac sont aussi utiles que le code, surtout pour les lignes ⏳ du
[tableau de vérification](README.md#ce-qui-est-vérifié).

## Signaler un problème

Utilisez le [formulaire](https://github.com/sebus066/fast-track-ultra/issues/new/choose). Le résultat de `make etat`
et le journal du pilote aident beaucoup :

```sh
/usr/bin/log show --last 10m --style compact --predicate 'subsystem == "fr.sebus.fasttrackultra"'
```

Relisez ce que vous collez : retirez les noms ou chemins personnels.

## Compiler et essayer

```sh
make IDENTITE=- all outils   # le pilote et tous les outils
make simulation              # pannes simulées, sans carte
make desinstaller            # libère la carte avant les essais directs
make essai                   # essai silencieux du pilote, sans l'installer
```

- **Protégez vos oreilles.** Casque hors des oreilles et volumes au minimum avant tout essai de sortie. Un nouvel essai
  automatique ne doit envoyer que du silence.
- **Le fil audio ne doit jamais attendre** : pas d'allocation, de verrou ni d'écriture dans le journal pendant le son.
- **N'écrivez pas dans le micrologiciel de la carte.**
- Indiquez ce que vous avez essayé sur une vraie carte, et ce que vous n'avez pas pu essayer.

## Documents

`make notice` refait le PDF à partir de `docs/source/notice.html` (Node 22 et Google Chrome). Ne recopiez pas de
passages ni d'images du guide de M-Audio, qui est protégé par le droit d'auteur.
