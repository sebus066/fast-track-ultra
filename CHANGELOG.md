# Journal des versions

## 0.2.1 (28 décembre 2026)

- Installeur à double-cliquer : une image disque contenant l'app, qui installe le pilote et se range dans Applications.
- L'app peut retirer le pilote, et ne remplace jamais une version plus récente.
- Une copie incomplète ou abîmée est refusée avant de toucher à la version installée.
- Page Effets : les six réverbérations et les deux échos de la carte, avec volume, durée, répétitions, dosage par source
  et par casque. Le pilote garde ces réglages et les renvoie à la carte après une coupure. À confirmer à l'oreille.
- L'effet s'entend au choix dans les casques, sur le Mac ou les deux. Côté Mac, l'app calcule le sien.
  À volume plein, il est à peu près aussi fort que le son direct, et ses crêtes sont arrondies au lieu de saturer. Vérifié à l'oreille.
- Les scènes et l'annulation comprennent aussi l'effet.

## 0.2.0 (28 décembre 2026)

- App de réglage : table de mixage, niveaux, écoute directe, fréquence, installation du pilote.
- Dans l'app : solo, annulation, scènes, noms des voies, niveaux tapés au clavier.
- Écoute au casque de la carte et sur le Mac en même temps.
- Page Prises : arrière de la carte, grille de liaison, son d'essai par sortie, MIDI.
- Le pilote garde toute la table de mixage et n'envoie à la carte que ce qui change.
- Il mesure le niveau des 16 voies.
- Nouveaux essais : réglages du pilote, table de mixage, gestes dans l'interface.

## 0.1.3 (28 décembre 2026)

- Après une panne USB en plein jeu, le pilote réessaie jusqu'à ce que le son revienne. Avant, une seconde erreur
  pendant la reprise rendait la carte muette jusqu'à la fermeture des logiciels de musique.
- Il rétablit la table de mixage interne après chaque reprise.
- Il ne prend plus pour une panne une réception annoncée juste avant l'envoi du même instant.
- Une carte rebranchée est reprise même si un logiciel a gardé longtemps l'ancienne session.
- Écoute directe : `make ecoute` envoie les entrées 1 à 4 dans les deux écouteurs du casque de la carte, sans
  logiciel ouvert.
- Une ligne de bilan par session dans le journal de macOS.
- Nouvel essai `make simulation` : le moteur face à une carte simulée et à ses pannes.

- Notice en français de la carte et du pilote, en PDF.
- Nouvelle présentation du dépôt, bannière en 3D, compilation vérifiée à chaque changement.

## 0.1.2 (28 décembre 2026)

- Le pilote referme et rouvre la carte quand elle refuse de démarrer.
- Le journal de macOS indique l'étape où un démarrage a échoué.
- Nouvel essai `make endurance` : 60 démarrages silencieux.

## 0.1.1 (28 décembre 2026)

- La table de mixage interne relie chaque voie du Mac à la sortie de même numéro.
- Compteurs du pilote et niveau réellement envoyé à la carte.
- Outils `make niveau`, `make etat`, `make bip` et `make midi`.

## 0.1.0 (28 décembre 2026)

- Première version : 8 entrées et 8 sorties, de 44,1 à 96 kHz, en dehors du noyau.
