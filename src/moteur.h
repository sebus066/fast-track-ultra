// Moteur USB de la M-Audio Fast Track Ultra (0763:2080), en espace utilisateur.
//
// Une seule ligne de temps, comptée en trames audio, sert aux deux sens : la trame S captée
// et la trame S jouée passent sur le bus USB au même instant (à quelques trames près).
#ifndef MOTEUR_H
#define MOTEUR_H

#include <IOKit/IOKitLib.h>
#include <stdbool.h>
#include <stdint.h>

#define FTU_VENDEUR   0x0763
#define FTU_PRODUIT   0x2080
#define FTU_VOIES     8
#define FTU_PERIODE   16384u   // trames entre deux repères d'horloge publiés
#define FTU_FILE_DEFAUT 4      // millisecondes de sortie en file d'attente USB

typedef struct Moteur Moteur;

typedef struct {
    uint64_t trames_entree;     // trames reçues depuis le démarrage
    uint64_t paquets_perdus;    // paquets USB en erreur (deux sens)
    uint64_t reprises;          // redémarrages du flux après incident
    uint64_t trames_tardives;   // trames de sortie arrivées trop tard, donc perdues
    uint64_t lectures_vides;    // trames d'entrée demandées avant leur arrivée
    double   frequence;         // fréquence réelle mesurée, en Hz
    double   retard_max_us;     // pire retard de réveil du moteur
    double   gigue_max_us;      // pire écart entre horloge lissée et mesure
    uint64_t octets_sortie;     // octets que l'USB confirme avoir envoyés
    float    crete[FTU_VOIES];  // plus fort niveau envoyé sur chaque sortie (0 à 1)
    int      voies_ouvertes;    // sorties reliées au son du Mac dans la table de mixage interne
} MoteurEtat;

bool     moteur_frequence_valide(double hz);

// `carte` : service IOUSBHostDevice. Ne démarre aucun flux.
Moteur  *moteur_ouvrir(io_service_t carte, kern_return_t *erreur);
void     moteur_fermer(Moteur *m);

// Bloque jusqu'à ce que l'horloge de la carte soit calée (ou échec).
kern_return_t moteur_demarrer(Moteur *m, uint32_t hz, int file_ms);
void     moteur_arreter(Moteur *m);
// Règle un point de la table de mixage interne. `source` : 1 à 8 = entrées, 9 à 16 = son du Mac.
// Volatile : la carte l'oublie quand elle n'est plus alimentée, et ne permet pas de le relire.
enum { FTU_COUPE = -32768 };    // sinon, gain en 1/256 dB, 0 au plus
kern_return_t moteur_melange(Moteur *m, int sortie, int source, int16_t gain);
// Écoute directe : la carte envoie elle-même ses entrées vers ses sorties, sans passer par le Mac.
typedef enum {
    ECOUTE_CARTE,       // laisse la table telle que la carte l'a réglée
    ECOUTE_CENTRE,      // entrées 1 à 4 au centre : sur les sorties 1 et 2, donc dans les deux écouteurs
    ECOUTE_COUPEE,      // aucune entrée vers aucune sortie
} Ecoute;
kern_return_t moteur_ecoute(Moteur *m, Ecoute e);   // gardée, et rétablie après chaque reprise
bool     moteur_vivant(const Moteur *m);
const char *moteur_etape(const Moteur *m);   // dernière étape tentée au démarrage

// Appelables depuis un fil temps réel : ni verrou, ni allocation.
void     moteur_lire(Moteur *m, int64_t trame, uint32_t n, float *dst);
void     moteur_ecrire(Moteur *m, int64_t trame, uint32_t n, const float *src);
void     moteur_repere(Moteur *m, double *trame, uint64_t *hote, uint64_t *serie);

void     moteur_etat(Moteur *m, MoteurEtat *e);

#endif
