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
    int      points_refuses;    // réglages (table et effets) que la carte n'a pas acceptés
} MoteurEtat;

bool     moteur_frequence_valide(double hz);

// `carte` : service IOUSBHostDevice. Ne démarre aucun flux.
Moteur  *moteur_ouvrir(io_service_t carte, kern_return_t *erreur);
void     moteur_fermer(Moteur *m);

// Bloque jusqu'à ce que l'horloge de la carte soit calée (ou échec).
kern_return_t moteur_demarrer(Moteur *m, uint32_t hz, int file_ms);
void     moteur_arreter(Moteur *m);
// Table de mixage interne : table[sortie][source], sources 0 à 7 = entrées, 8 à 15 = son du Mac.
// Gain en 1/256 dB, 0 au plus. La carte ne permet pas de la relire et l'oublie sans alimentation :
// le moteur la garde, n'envoie que ce qui change, et la renvoie entière après chaque reprise.
enum { FTU_SOURCES = 16, FTU_COUPE = -32768, FTU_INTACT = 1 };   // FTU_INTACT : ne pas y toucher
typedef int16_t Table[FTU_VOIES][FTU_SOURCES];
kern_return_t moteur_table(Moteur *m, const Table t);
// Effet interne (réverbération ou écho), sur le même principe. Il ne s'entend que sur les sorties 1 à 4.
enum {
    FX_PROGRAMME,                        // 0 à 2 : pièces, 3 et 4 : salles, 5 : plaque, 6 : retard, 7 : écho
    FX_VOLUME, FX_DUREE, FX_REPETITION,  // 0 à 127
    FX_ENVOI,                            // ce que chaque source envoie à l'effet, en 1/256 dB
    FX_RETOUR = FX_ENVOI + FTU_SOURCES,  // ce qu'on en entend sur les sorties 1 à 4, en 1/256 dB
    FTU_EFFETS = FX_RETOUR + 4,
    FTU_NEUTRE = 32767                   // ne pas y toucher
};
typedef int16_t Effets[FTU_EFFETS];
bool     moteur_effets_valides(const Effets e);
kern_return_t moteur_effets(Moteur *m, const Effets e);
bool     moteur_vivant(const Moteur *m);
const char *moteur_etape(const Moteur *m);   // dernière étape tentée au démarrage

// Appelables depuis un fil temps réel : ni verrou, ni allocation.
void     moteur_lire(Moteur *m, int64_t trame, uint32_t n, float *dst);
void     moteur_ecrire(Moteur *m, int64_t trame, uint32_t n, const float *src);
void     moteur_repere(Moteur *m, double *trame, uint64_t *hote, uint64_t *serie);

void     moteur_etat(Moteur *m, MoteurEtat *e);
// Crêtes depuis le dernier appel : 8 entrées, puis les 8 voies du Mac.
void     moteur_niveaux(Moteur *m, float niveaux[2 * FTU_VOIES]);

#endif
