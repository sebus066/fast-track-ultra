#include "moteur.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <dispatch/dispatch.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <math.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef IOUSBInterfaceInterface300 **Interface;

enum {
    MICRO        = 8,                  // microtrames par transfert : 1 ms
    OCTETS_TRAME = FTU_VOIES * 3,      // 24 bits compactés
    PAQUET_MAX   = 312,
    FILE_ENTREE  = 16,                 // ms ; n'ajoute aucune latence
    FILE_MAX     = 16,
    ANNEAU       = 32768,              // trames, puissance de deux
    MASQUE       = ANNEAU - 1,
    CALAGE_MS    = 60,                 // durée de calage de l'horloge
    AVANCE_MS    = 12,                 // délai avant la première trame programmée
    RESERVE      = 2,                  // tampons de sortie en plus de la file (voir soumettre_sortie)
    DEPARTS_MAX  = 5,                  // tentatives avant de déclarer un démarrage impossible
    PAUSE_MIN    = 20,                 // ms entre deux tentatives, doublées à chaque échec
    PAUSE_MAX    = 1000,
    SILENCE_MS   = 200,                // sans rien recevoir, le flux est considéré comme perdu
};

typedef struct {
    Moteur *m;
    UInt8 *octets;                     // mémoire partagée avec le noyau
    IOUSBLowLatencyIsocFrame *paquets;
    UInt64 trame_bus;
    bool en_vol;
} Transfert;

struct Moteur {
    Interface sortie, entree, commande;  // commande : table de mixage, facultative
    UInt8 tuyau_sortie, tuyau_entree;
    Transfert tx[FILE_MAX], rx[FILE_ENTREE];

    pthread_t fil;
    bool fil_lance;
    CFRunLoopRef boucle;
    dispatch_semaphore_t pret;
    kern_return_t resultat;
    uint32_t hz;
    int file;                          // profondeur de la file de sortie, en ms
    double tics_s;                     // tics mach par seconde

    // Propres au fil USB
    int en_vol, tx_suivant;
    bool incident, annonce;
    bool signale;              // le démarrage a déjà rendu sa réponse
    const char *etape;         // dernière étape tentée, pour le journal
    UInt64 bus_sortie;
    int64_t pos_entree, pos_sortie;
    double t_lisse, tics_trame;        // horloge lissée : instant de pos_entree
    int nb_ms;
    int64_t prochain_repere;
    double accu;                       // répartition nominale des trames par paquet

    _Atomic bool arret, mort, actif;
    _Atomic int64_t recu, envoye;      // positions publiées
    _Atomic uint64_t perdus, reprises, tardives, vides;
    _Atomic double frequence, retard_max, gigue_max;
    _Atomic uint64_t octets_sortie;
    _Atomic float crete[FTU_VOIES];
    _Atomic float niveau[2 * FTU_VOIES];   // crêtes lues puis remises à zéro par moteur_niveaux
    _Atomic int refus, refus_effets;

    pthread_mutex_t reglage;           // jamais pris pendant le son
    Table voulue, envoyee;
    Effets fx_voulus, fx_envoyes;

    // Repère publié, protégé par un compteur pair/impair
    _Atomic uint32_t version;
    _Atomic int64_t rep_trame;
    _Atomic uint64_t rep_hote, rep_serie;

    float anneau_entree[ANNEAU * FTU_VOIES];
    float anneau_sortie[ANNEAU * FTU_VOIES];
};

bool moteur_frequence_valide(double hz)
{
    return hz == 44100 || hz == 48000 || hz == 88200 || hz == 96000;
}

static void maximum(_Atomic double *a, double v)
{
    if (v > atomic_load_explicit(a, memory_order_relaxed))
        atomic_store_explicit(a, v, memory_order_relaxed);
}

// ---------------------------------------------------------------- Repère d'horloge

static void publier_repere(Moteur *m, int64_t trame, double hote, bool nouvelle_serie)
{
    atomic_fetch_add(&m->version, 1);
    atomic_store(&m->rep_trame, trame);
    atomic_store(&m->rep_hote, (uint64_t)hote);
    if (nouvelle_serie) atomic_fetch_add(&m->rep_serie, 1);
    atomic_fetch_add(&m->version, 1);
}

void moteur_repere(Moteur *m, double *trame, uint64_t *hote, uint64_t *serie)
{
    uint32_t a, b;
    do {
        a = atomic_load(&m->version);
        *trame = (double)atomic_load(&m->rep_trame);
        *hote = atomic_load(&m->rep_hote);
        *serie = atomic_load(&m->rep_serie);
        b = atomic_load(&m->version);
    } while (a != b || (a & 1));
}

// Boucle à verrouillage de phase du second ordre, une mesure par milliseconde.
static void horloge_avancer(Moteur *m, int n, double mesure)
{
    if (m->nb_ms == 0) {
        m->t_lisse = mesure;
        m->tics_trame = m->tics_s / m->hz;
    } else {
        double prevu = m->t_lisse + n * m->tics_trame;
        double ecart = mesure - prevu;
        // Large bande pendant le calage, puis étroite pour gommer la gigue
        double hz = m->nb_ms < CALAGE_MS ? 8.0 : m->nb_ms < 2000 ? 1.0 : 0.1;
        double w = 2 * M_PI * hz / 1000.0;
        m->t_lisse = prevu + M_SQRT2 * w * ecart;
        m->tics_trame += w * w * ecart / (m->hz / 1000.0);
        if (m->nb_ms > 4000) maximum(&m->gigue_max, fabs(ecart) * 1e6 / m->tics_s);
    }
    m->nb_ms++;
    atomic_store_explicit(&m->frequence, m->tics_s / m->tics_trame, memory_order_relaxed);
}

// ---------------------------------------------------------------- Conversion

static inline float lire24(const UInt8 *p)
{
    int32_t v = (int32_t)((uint32_t)p[0] << 8 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 24);
    return (float)v * (1.0f / 2147483648.0f);
}

static inline void ecrire24(UInt8 *p, float x)
{
    if (!(x > -1.0f)) x = x <= -1.0f ? -1.0f : 0.0f;   // NaN devient silence
    if (x > 1.0f) x = 1.0f;
    int32_t v = (int32_t)lrintf(x * 8388607.0f);
    p[0] = (UInt8)v; p[1] = (UInt8)(v >> 8); p[2] = (UInt8)(v >> 16);
}

// ---------------------------------------------------------------- Transferts

static void fin_entree(void *ctx, IOReturn r, void *arg);
static void fin_sortie(void *ctx, IOReturn r, void *arg);

static int taille_nominale(Moteur *m)
{
    m->accu += m->hz / 8000.0;
    int n = (int)m->accu;
    m->accu -= n;
    return n;
}

static bool soumettre_entree(Moteur *m, Transfert *t)
{
    for (int i = 0; i < MICRO; i++) {
        t->paquets[i].frStatus = kIOReturnInvalid;
        t->paquets[i].frReqCount = PAQUET_MAX;
        t->paquets[i].frActCount = 0;
    }
    IOReturn r = (*m->entree)->LowLatencyReadIsochPipeAsync(m->entree, m->tuyau_entree,
        t->octets, t->trame_bus, MICRO, 0, t->paquets, fin_entree, t);
    if (r) return false;
    t->en_vol = true; m->en_vol++;
    return true;
}

static inline void monter(_Atomic float *a, float v)
{
    if (v > atomic_load_explicit(a, memory_order_relaxed)) atomic_store_explicit(a, v, memory_order_relaxed);
}

static bool soumettre_sortie(Moteur *m, const int tailles[MICRO])
{
    Transfert *t = &m->tx[m->tx_suivant];
    if (t->en_vol) return false;
    // Une réception peut être annoncée avant l'envoi du même instant : la réserve évite de
    // réclamer un tampon que le noyau n'a pas encore rendu.
    m->tx_suivant = (m->tx_suivant + 1) % (m->file + RESERVE);

    UInt8 *p = t->octets;
    int64_t s = m->pos_sortie;
    float crete[FTU_VOIES] = { 0 };
    for (int i = 0; i < MICRO; i++) {
        for (int k = 0; k < tailles[i]; k++, s++) {
            float *f = &m->anneau_sortie[(s & MASQUE) * FTU_VOIES];
            for (int v = 0; v < FTU_VOIES; v++, p += 3) {
                ecrire24(p, f[v]);
                float n = fabsf(lire24(p));       // relu dans la mémoire USB elle-même
                if (n > crete[v]) crete[v] = n;
                f[v] = 0;
            }
        }
        t->paquets[i].frStatus = kIOReturnInvalid;
        t->paquets[i].frReqCount = (UInt16)(tailles[i] * OCTETS_TRAME);
        t->paquets[i].frActCount = 0;
    }
    for (int v = 0; v < FTU_VOIES; v++) {
        if (crete[v] > atomic_load_explicit(&m->crete[v], memory_order_relaxed))
            atomic_store_explicit(&m->crete[v], crete[v], memory_order_relaxed);
        monter(&m->niveau[FTU_VOIES + v], crete[v]);
    }
    m->pos_sortie = s;
    atomic_store_explicit(&m->envoye, s, memory_order_release);

    t->trame_bus = m->bus_sortie++;
    IOReturn r = (*m->sortie)->LowLatencyWriteIsochPipeAsync(m->sortie, m->tuyau_sortie,
        t->octets, t->trame_bus, MICRO, 0, t->paquets, fin_sortie, t);
    if (r) return false;
    t->en_vol = true; m->en_vol++;
    return true;
}

static void incident(Moteur *m)
{
    m->incident = true;
    CFRunLoopStop(m->boucle);
}

static void fin_sortie(void *ctx, IOReturn r, void *arg)
{
    (void)arg;
    Transfert *t = ctx; Moteur *m = t->m;
    t->en_vol = false; m->en_vol--;
    if (m->incident || atomic_load(&m->arret)) { CFRunLoopStop(m->boucle); return; }
    if (r && r != kIOReturnUnderrun) { incident(m); return; }
    uint64_t octets = 0;
    for (int i = 0; i < MICRO; i++) {
        if (t->paquets[i].frStatus) atomic_fetch_add(&m->perdus, 1);
        octets += t->paquets[i].frActCount;
    }
    atomic_fetch_add_explicit(&m->octets_sortie, octets, memory_order_relaxed);
}

static void fin_entree(void *ctx, IOReturn r, void *arg)
{
    (void)arg;
    Transfert *t = ctx; Moteur *m = t->m;
    t->en_vol = false; m->en_vol--;
    if (m->incident || atomic_load(&m->arret)) { CFRunLoopStop(m->boucle); return; }
    if (r && r != kIOReturnUnderrun) { incident(m); return; }

    int tailles[MICRO], total = 0;
    int64_t s = m->pos_entree;
    float crete[FTU_VOIES] = { 0 };
    for (int i = 0; i < MICRO; i++) {
        IOUSBLowLatencyIsocFrame *q = &t->paquets[i];
        int nominal = taille_nominale(m), n = q->frActCount / OCTETS_TRAME;
        bool bon = q->frStatus == kIOReturnSuccess || q->frStatus == kIOReturnUnderrun;
        if (!bon || n == 0) {           // paquet perdu : silence de durée nominale
            atomic_fetch_add(&m->perdus, 1);
            n = nominal; bon = false;
        }
        const UInt8 *p = t->octets + i * PAQUET_MAX;
        for (int k = 0; k < n; k++, s++) {
            float *f = &m->anneau_entree[(s & MASQUE) * FTU_VOIES];
            if (bon) for (int v = 0; v < FTU_VOIES; v++, p += 3) {
                f[v] = lire24(p);
                if (fabsf(f[v]) > crete[v]) crete[v] = fabsf(f[v]);
            }
            else memset(f, 0, FTU_VOIES * sizeof(float));
        }
        tailles[i] = n; total += n;
    }
    for (int v = 0; v < FTU_VOIES; v++) monter(&m->niveau[v], crete[v]);
    m->pos_entree = s;
    atomic_store_explicit(&m->recu, s, memory_order_release);

    AbsoluteTime brut = t->paquets[MICRO - 1].frTimeStamp;
    uint64_t instant;
    memcpy(&instant, &brut, sizeof instant);
    uint64_t maintenant = mach_absolute_time();
    if (instant == 0 || instant > maintenant) instant = maintenant;
    if (m->nb_ms > CALAGE_MS) maximum(&m->retard_max, (maintenant - instant) * 1e6 / m->tics_s);
    horloge_avancer(m, total, (double)instant);

    if (!m->annonce && m->nb_ms >= CALAGE_MS) {
        int64_t base = m->pos_entree / FTU_PERIODE * FTU_PERIODE;
        publier_repere(m, base, m->t_lisse - (m->pos_entree - base) * m->tics_trame, true);
        m->prochain_repere = base + FTU_PERIODE;
        m->annonce = true;
        atomic_store(&m->actif, true);
        if (!m->signale) {               // une seule fois par démarrage, même après une reprise
            m->signale = true;
            m->resultat = kIOReturnSuccess;
            dispatch_semaphore_signal(m->pret);
        }
    } else if (m->annonce && m->pos_entree >= m->prochain_repere) {
        publier_repere(m, m->prochain_repere,
                       m->t_lisse - (m->pos_entree - m->prochain_repere) * m->tics_trame, false);
        m->prochain_repere += FTU_PERIODE;
    }

    if (!soumettre_sortie(m, tailles)) { incident(m); return; }
    t->trame_bus += FILE_ENTREE;
    if (!soumettre_entree(m, t)) incident(m);
}

// ---------------------------------------------------------------- Session USB

static IOReturn regler_frequence(Interface i, UInt8 point, uint32_t hz)
{
    UInt8 d[3] = { (UInt8)hz, (UInt8)(hz >> 8), (UInt8)(hz >> 16) };
    IOUSBDevRequestTO q = {
        .bmRequestType = 0x22, .bRequest = 0x01, .wValue = 0x0100, .wIndex = point,
        .wLength = 3, .pData = d, .noDataTimeout = 500, .completionTimeout = 500 };
    return (*i)->ControlRequestTO(i, 0, &q);
}

// Règle un point d'un module interne : 5 = table de mixage, 6 = effet, 7 = retours de l'effet.
static kern_return_t envoyer_reglage(Moteur *m, int module, int rang, int voie, int octets, int16_t v)
{
    if (!m->commande) return kIOReturnNotReady;
    UInt8 d[2] = { (UInt8)v, (UInt8)((uint16_t)v >> 8) };
    IOUSBDevRequestTO q = {
        .bmRequestType = 0x21, .bRequest = 0x01, .wValue = (UInt16)(rang << 8 | voie), .wIndex = (UInt16)(module << 8),
        .wLength = (UInt16)octets, .pData = d, .noDataTimeout = 200, .completionTimeout = 200 };
    IOReturn r = (*m->commande)->ControlRequestTO(m->commande, 0, &q);
    return r ? r : q.wLenDone == (UInt32)octets ? kIOReturnSuccess : kIOReturnUnderrun;
}

static bool inutile_d_insister(kern_return_t r)
{
    return r == kIOUSBTransactionTimeout || r == kIOReturnNoDevice || r == kIOReturnNotReady;
}

// Met la carte d'accord avec la table voulue. Sous m->reglage.
static kern_return_t accorder_table(Moteur *m)
{
    kern_return_t pire = kIOReturnSuccess;
    int refus = 0;
    for (int s = 0; s < FTU_VOIES; s++)
        for (int e = 0; e < FTU_SOURCES; e++) {
            int16_t g = m->voulue[s][e];
            if (g == FTU_INTACT || g == m->envoyee[s][e]) continue;
            kern_return_t r = envoyer_reglage(m, 5, s + 1, e + 1, 2, g);
            if (!r) { m->envoyee[s][e] = g; continue; }
            pire = r; refus++;
            if (inutile_d_insister(r)) goto fin;
        }
fin:
    atomic_store(&m->refus, refus);
    return pire;
}

kern_return_t moteur_table(Moteur *m, const Table t)
{
    for (int s = 0; s < FTU_VOIES; s++)
        for (int e = 0; e < FTU_SOURCES; e++)
            if (t[s][e] > 0 && t[s][e] != FTU_INTACT) return kIOReturnBadArgument;
    pthread_mutex_lock(&m->reglage);
    memcpy(m->voulue, t, sizeof(Table));
    kern_return_t r = accorder_table(m);
    pthread_mutex_unlock(&m->reglage);
    return r;
}

static kern_return_t envoyer_effet(Moteur *m, int i, int16_t v)
{
    switch (i) {
    case FX_PROGRAMME:  return envoyer_reglage(m, 6, 1, 0, 2, v);
    case FX_VOLUME:     return envoyer_reglage(m, 6, 2, 0, 1, v);
    case FX_DUREE:      return envoyer_reglage(m, 6, 3, 0, 2, (int16_t)(v << 8));
    case FX_REPETITION: return envoyer_reglage(m, 6, 4, 0, 1, v);
    }
    if (i < FX_RETOUR) return envoyer_reglage(m, 5, 9, i - FX_ENVOI + 1, 2, v);
    // Linux et le logiciel d'origine ne règlent pas les retours par le même numéro, et la carte
    // accepte tout sans rien dire : on envoie les deux, avec la même valeur.
    kern_return_t a = envoyer_reglage(m, 7, 7, i - FX_RETOUR + 1, 2, v);
    if (inutile_d_insister(a)) return a;
    kern_return_t b = envoyer_reglage(m, 7, 2, i - FX_RETOUR + 1, 2, v);
    return a && b ? a : inutile_d_insister(b) ? b : kIOReturnSuccess;
}

// Sous m->reglage.
static kern_return_t accorder_effets(Moteur *m)
{
    kern_return_t pire = kIOReturnSuccess;
    int refus = 0;
    for (int i = 0; i < FTU_EFFETS; i++) {
        int16_t v = m->fx_voulus[i];
        if (v == FTU_NEUTRE || v == m->fx_envoyes[i]) continue;
        kern_return_t r = envoyer_effet(m, i, v);
        if (!r) { m->fx_envoyes[i] = v; continue; }
        pire = r; refus++;
        if (inutile_d_insister(r)) break;
    }
    atomic_store(&m->refus_effets, refus);
    return pire;
}

bool moteur_effets_valides(const Effets e)
{
    for (int i = 0; i < FTU_EFFETS; i++) {
        if (e[i] == FTU_NEUTRE) continue;
        if (i >= FX_ENVOI ? e[i] > 0 : e[i] < 0 || e[i] > (i == FX_PROGRAMME ? 7 : 127)) return false;
    }
    return true;
}

kern_return_t moteur_effets(Moteur *m, const Effets e)
{
    if (!moteur_effets_valides(e)) return kIOReturnBadArgument;
    pthread_mutex_lock(&m->reglage);
    memcpy(m->fx_voulus, e, sizeof(Effets));
    kern_return_t r = accorder_effets(m);
    pthread_mutex_unlock(&m->reglage);
    return r;
}

static void oublier_effets(Effets e) { for (int i = 0; i < FTU_EFFETS; i++) e[i] = FTU_NEUTRE; }

static void oublier_table(Table t)
{
    for (int s = 0; s < FTU_VOIES; s++) for (int e = 0; e < FTU_SOURCES; e++) t[s][e] = FTU_INTACT;
}

// Une carte réinitialisée a tout oublié : on lui renvoie tout.
static void retablir_table(Moteur *m)
{
    pthread_mutex_lock(&m->reglage);
    oublier_table(m->envoyee); oublier_effets(m->fx_envoyes);
    if (!inutile_d_insister(accorder_table(m))) accorder_effets(m);
    pthread_mutex_unlock(&m->reglage);
}

static UInt8 trouver_tuyau(Interface i, UInt8 sens, UInt8 numero)
{
    UInt8 nb = 0;
    (*i)->GetNumEndpoints(i, &nb);
    for (UInt8 p = 1; p <= nb; p++) {
        UInt8 d, n, type, intervalle; UInt16 taille;
        if (!(*i)->GetPipeProperties(i, p, &d, &n, &type, &taille, &intervalle)
            && d == sens && n == numero && type == kUSBIsoc) return p;
    }
    return 0;
}

static IOReturn preparer(Moteur *m)
{
    IOReturn r;
    m->etape = "voie de sortie";
    if ((r = (*m->sortie)->SetAlternateInterface(m->sortie, 1))) return r;
    m->etape = "voie d'entree";
    if ((r = (*m->entree)->SetAlternateInterface(m->entree, 1))) return r;
    m->tuyau_sortie = trouver_tuyau(m->sortie, kUSBOut, 1);
    m->tuyau_entree = trouver_tuyau(m->entree, kUSBIn, 1);
    m->etape = "points de transfert";
    if (!m->tuyau_sortie || !m->tuyau_entree) return kIOReturnNotFound;
    m->etape = "frequence";
    if ((r = regler_frequence(m->sortie, 0x01, m->hz))) return r;
    return regler_frequence(m->entree, 0x81, m->hz);
}

static IOReturn lancer_flux(Moteur *m)
{
    UInt64 bus; AbsoluteTime t;
    m->etape = "flux";
    IOReturn r = (*m->entree)->GetBusFrameNumber(m->entree, &bus, &t);
    if (r) return r;
    m->incident = m->annonce = false;
    m->nb_ms = 0; m->accu = 0; m->tx_suivant = 0;

    // Après un incident, la ligne de temps reprend au repère suivant : jamais de retour en arrière.
    int64_t max = m->pos_sortie > m->pos_entree ? m->pos_sortie : m->pos_entree;
    int64_t depart = max ? (max / FTU_PERIODE + 1) * FTU_PERIODE : 0;
    m->pos_entree = m->pos_sortie = depart;
    memset(m->anneau_sortie, 0, sizeof m->anneau_sortie);
    memset(m->anneau_entree, 0, sizeof m->anneau_entree);
    atomic_store(&m->recu, depart);
    atomic_store(&m->envoye, depart);

    UInt64 premier = bus + AVANCE_MS;
    m->bus_sortie = premier;
    for (int i = 0; i < FILE_ENTREE; i++) {
        m->rx[i].trame_bus = premier + i;
        if (!soumettre_entree(m, &m->rx[i])) return kIOReturnIOError;
    }
    for (int i = 0; i < m->file; i++) {
        int tailles[MICRO];
        for (int k = 0; k < MICRO; k++) tailles[k] = taille_nominale(m);
        if (!soumettre_sortie(m, tailles)) return kIOReturnIOError;
    }
    return kIOReturnSuccess;
}

static void vider(Moteur *m)
{
    m->incident = true;
    (*m->entree)->AbortPipe(m->entree, m->tuyau_entree);
    (*m->sortie)->AbortPipe(m->sortie, m->tuyau_sortie);
    for (int i = 0; i < 100 && m->en_vol > 0; i++)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, false);
}

static void temps_reel(Moteur *m)
{
    double ms = m->tics_s / 1000.0;
    thread_time_constraint_policy_data_t p = {
        .period = (uint32_t)ms, .computation = (uint32_t)(0.15 * ms),
        .constraint = (uint32_t)(0.6 * ms), .preemptible = 1 };
    thread_policy_set(pthread_mach_thread_np(pthread_self()), THREAD_TIME_CONSTRAINT_POLICY,
                      (thread_policy_t)&p, THREAD_TIME_CONSTRAINT_POLICY_COUNT);
}

static void *fil_usb(void *ctx)
{
    Moteur *m = ctx;
    pthread_setname_np("FastTrackUltra USB");
    m->boucle = CFRunLoopGetCurrent();
    CFRunLoopSourceRef a = (*m->sortie)->GetInterfaceAsyncEventSource(m->sortie);
    CFRunLoopSourceRef b = (*m->entree)->GetInterfaceAsyncEventSource(m->entree);
    CFRunLoopAddSource(m->boucle, a, kCFRunLoopDefaultMode);
    CFRunLoopAddSource(m->boucle, b, kCFRunLoopDefaultMode);
    temps_reel(m);

    // Tant que le démarrage n'est pas annoncé, les échecs sont comptés. Ensuite, un logiciel compte
    // sur nous : on réessaie jusqu'à l'arrêt, sinon la carte resterait muette pour de bon.
    IOReturn r = kIOReturnSuccess;
    int essais = 0, pause = PAUSE_MIN;
    while (!atomic_load(&m->arret)) {
        retablir_table(m);
        r = preparer(m);
        if (!r) r = lancer_flux(m);
        int64_t avant = m->pos_entree;
        uint64_t vu = mach_absolute_time();
        while (!r && !m->incident && !atomic_load(&m->arret)) {
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.25, false);   // peut rendre la main plus tôt
            uint64_t t = mach_absolute_time();
            if (m->pos_entree != avant) { avant = m->pos_entree; vu = t; }
            else if ((double)(t - vu) > SILENCE_MS * m->tics_s / 1000) m->incident = true;
        }
        atomic_store(&m->actif, false);
        vider(m);
        if (m->en_vol > 0) { r = kIOReturnBusy; break; }
        if (atomic_load(&m->arret)) break;
        if (!m->signale && ++essais >= DEPARTS_MAX) { if (!r) r = kIOReturnIOError; break; }
        atomic_fetch_add(&m->reprises, 1);
        if (m->nb_ms > 2000) pause = PAUSE_MIN;               // le flux tenait bien avant l'incident
        m->nb_ms = 0;
        for (int i = 0; i < pause && !atomic_load(&m->arret); i += 10) usleep(10000);
        pause = pause * 2 < PAUSE_MAX ? pause * 2 : PAUSE_MAX;
    }

    atomic_store(&m->actif, false);
    if (r && !atomic_load(&m->arret)) atomic_store(&m->mort, true);
    (*m->sortie)->SetAlternateInterface(m->sortie, 0);
    (*m->entree)->SetAlternateInterface(m->entree, 0);
    CFRunLoopRemoveSource(m->boucle, a, kCFRunLoopDefaultMode);
    CFRunLoopRemoveSource(m->boucle, b, kCFRunLoopDefaultMode);
    if (!m->signale) {
        m->signale = true;
        m->resultat = r ? r : kIOReturnAborted;
        dispatch_semaphore_signal(m->pret);
    }
    return NULL;
}

// ---------------------------------------------------------------- Ouverture et cycle de vie

static Interface ouvrir_interface(io_service_t service, IOReturn *r)
{
    IOCFPlugInInterface **greffon = NULL;
    SInt32 score;
    Interface i = NULL;
    *r = IOCreatePlugInInterfaceForService(service, kIOUSBInterfaceUserClientTypeID,
                                           kIOCFPlugInInterfaceID, &greffon, &score);
    if (*r || !greffon) { if (!*r) *r = kIOReturnNoResources; return NULL; }
    (*greffon)->QueryInterface(greffon, CFUUIDGetUUIDBytes(kIOUSBInterfaceInterfaceID300), (LPVOID *)&i);
    IODestroyPlugInInterface(greffon);
    if (!i) { *r = kIOReturnUnsupported; return NULL; }
    if (!(*r = (*i)->USBInterfaceOpen(i))) {
        CFRunLoopSourceRef s;
        if (!(*r = (*i)->CreateInterfaceAsyncEventSource(i, &s))) return i;
        (*i)->USBInterfaceClose(i);
    }
    (*i)->Release(i);
    return NULL;
}

static IOReturn allouer(Interface i, Transfert *t, int nb, UInt32 type)
{
    for (int k = 0; k < nb; k++) {
        IOReturn r = (*i)->LowLatencyCreateBuffer(i, (void **)&t[k].octets, MICRO * PAQUET_MAX, type);
        if (!r) r = (*i)->LowLatencyCreateBuffer(i, (void **)&t[k].paquets,
                        MICRO * sizeof(IOUSBLowLatencyIsocFrame), kUSBLowLatencyFrameListBuffer);
        if (r) return r;
    }
    return kIOReturnSuccess;
}

// Au départ, chaque voie du Mac va à la sortie de même numéro ; le reste est laissé à la carte.
static void initialiser_table(Moteur *m)
{
    pthread_mutex_init(&m->reglage, NULL);
    oublier_table(m->voulue); oublier_table(m->envoyee);
    oublier_effets(m->fx_voulus); oublier_effets(m->fx_envoyes);
    for (int v = 0; v < FTU_VOIES; v++) m->voulue[v][FTU_VOIES + v] = 0;
}

Moteur *moteur_ouvrir(io_service_t carte, kern_return_t *erreur)
{
    Moteur *m = calloc(1, sizeof *m);
    IOReturn r = kIOReturnNoMemory;
    if (m) {
        mach_timebase_info_data_t tb;
        mach_timebase_info(&tb);
        m->tics_s = 1e9 * tb.denom / tb.numer;
        m->pret = dispatch_semaphore_create(0);
        initialiser_table(m);
        for (int i = 0; i < FILE_MAX; i++) m->tx[i].m = m;
        for (int i = 0; i < FILE_ENTREE; i++) m->rx[i].m = m;

        io_iterator_t it = 0;
        r = IORegistryEntryGetChildIterator(carte, kIOServicePlane, &it);
        io_service_t s;
        while (!r && (s = IOIteratorNext(it))) {
            CFNumberRef n = IOObjectConformsTo(s, "IOUSBHostInterface")
                ? IORegistryEntryCreateCFProperty(s, CFSTR("bInterfaceNumber"), NULL, 0) : NULL;
            int numero = -1;
            if (n) { CFNumberGetValue(n, kCFNumberIntType, &numero); CFRelease(n); }
            if (numero == 0) { IOReturn sans_gravite; m->commande = ouvrir_interface(s, &sans_gravite); }
            if (numero == 1) m->sortie = ouvrir_interface(s, &r);
            if (numero == 2) m->entree = ouvrir_interface(s, &r);
            IOObjectRelease(s);
        }
        if (it) IOObjectRelease(it);
        if (!r && (!m->sortie || !m->entree)) r = kIOReturnNotReady;
        if (!r) r = allouer(m->sortie, m->tx, FILE_MAX, kUSBLowLatencyWriteBuffer);
        if (!r) r = allouer(m->entree, m->rx, FILE_ENTREE, kUSBLowLatencyReadBuffer);
        if (r) { moteur_fermer(m); m = NULL; }
    }
    if (erreur) *erreur = r;
    return m;
}

static void liberer(Interface i, Transfert *t, int nb)
{
    if (!i) return;
    for (int k = 0; k < nb; k++) {
        if (t[k].octets) (*i)->LowLatencyDestroyBuffer(i, t[k].octets);
        if (t[k].paquets) (*i)->LowLatencyDestroyBuffer(i, t[k].paquets);
    }
    (*i)->USBInterfaceClose(i);
    (*i)->Release(i);
}

void moteur_fermer(Moteur *m)
{
    if (!m) return;
    moteur_arreter(m);
    if (m->en_vol > 0) return;   // le noyau tient encore la mémoire : la garder est plus sûr
    liberer(m->commande, NULL, 0);
    liberer(m->sortie, m->tx, FILE_MAX);
    liberer(m->entree, m->rx, FILE_ENTREE);
    dispatch_release(m->pret);
    free(m);
}

kern_return_t moteur_demarrer(Moteur *m, uint32_t hz, int file_ms)
{
    if (m->fil_lance) return kIOReturnBusy;
    if (m->en_vol > 0) return kIOReturnNotReady;
    if (!moteur_frequence_valide(hz) || file_ms < 3 || file_ms > FILE_MAX - RESERVE) return kIOReturnBadArgument;
    m->hz = hz; m->file = file_ms;
    m->pos_entree = m->pos_sortie = 0;
    atomic_store(&m->arret, false);
    atomic_store(&m->mort, false);
    atomic_store(&m->perdus, 0); atomic_store(&m->reprises, 0);
    atomic_store(&m->tardives, 0); atomic_store(&m->vides, 0);
    atomic_store(&m->retard_max, 0); atomic_store(&m->gigue_max, 0);
    atomic_store(&m->octets_sortie, 0);
    for (int v = 0; v < FTU_VOIES; v++) atomic_store(&m->crete[v], 0);
    m->signale = false; m->etape = "depart";
    if (pthread_create(&m->fil, NULL, fil_usb, m)) return kIOReturnNoResources;
    m->fil_lance = true;
    dispatch_semaphore_wait(m->pret, DISPATCH_TIME_FOREVER);   // borné par les reprises du fil
    kern_return_t r = m->resultat;
    if (r) moteur_arreter(m);
    return r;
}

void moteur_arreter(Moteur *m)
{
    if (!m->fil_lance) return;
    atomic_store(&m->arret, true);
    pthread_join(m->fil, NULL);  // la fin du prochain transfert (1 ms) réveille le fil
    m->fil_lance = false;
}

const char *moteur_etape(const Moteur *m) { return m->etape; }
bool moteur_vivant(const Moteur *m) { return !atomic_load(&((Moteur *)m)->mort); }

// ---------------------------------------------------------------- Côté Core Audio

void moteur_lire(Moteur *m, int64_t trame, uint32_t n, float *dst)
{
    int64_t recu = atomic_load_explicit(&m->recu, memory_order_acquire);
    uint32_t vides = 0;
    for (uint32_t k = 0; k < n; k++, dst += FTU_VOIES) {
        int64_t s = trame + k;
        if (s >= 0 && s < recu && s > recu - ANNEAU + 1024)
            memcpy(dst, &m->anneau_entree[(s & MASQUE) * FTU_VOIES], FTU_VOIES * sizeof(float));
        else { memset(dst, 0, FTU_VOIES * sizeof(float)); vides++; }
    }
    if (vides) atomic_fetch_add_explicit(&m->vides, vides, memory_order_relaxed);
}

void moteur_ecrire(Moteur *m, int64_t trame, uint32_t n, const float *src)
{
    if (!atomic_load(&m->actif)) return;
    int64_t envoye = atomic_load_explicit(&m->envoye, memory_order_acquire);
    uint32_t tard = 0;
    for (uint32_t k = 0; k < n; k++, src += FTU_VOIES) {
        int64_t s = trame + k;
        if (s >= envoye && s < envoye + ANNEAU - 1024)
            memcpy(&m->anneau_sortie[(s & MASQUE) * FTU_VOIES], src, FTU_VOIES * sizeof(float));
        else tard++;
    }
    if (tard) atomic_fetch_add_explicit(&m->tardives, tard, memory_order_relaxed);
}

void moteur_etat(Moteur *m, MoteurEtat *e)
{
    e->trames_entree = (uint64_t)atomic_load(&m->recu);
    e->paquets_perdus = atomic_load(&m->perdus);
    e->reprises = atomic_load(&m->reprises);
    e->trames_tardives = atomic_load(&m->tardives);
    e->lectures_vides = atomic_load(&m->vides);
    e->frequence = atomic_load(&m->frequence);
    e->retard_max_us = atomic_load(&m->retard_max);
    e->gigue_max_us = atomic_load(&m->gigue_max);
    e->octets_sortie = atomic_load(&m->octets_sortie);
    e->points_refuses = atomic_load(&m->refus) + atomic_load(&m->refus_effets);
    for (int v = 0; v < FTU_VOIES; v++) e->crete[v] = atomic_load(&m->crete[v]);
}

void moteur_niveaux(Moteur *m, float niveaux[2 * FTU_VOIES])
{
    for (int v = 0; v < 2 * FTU_VOIES; v++) niveaux[v] = atomic_exchange(&m->niveau[v], 0);
}
