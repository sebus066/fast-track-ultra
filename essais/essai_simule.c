// Fait tourner le vrai moteur contre une carte simulée, sans matériel ni son, et provoque des pannes.
// La fausse carte remplace les interfaces USB d'IOKit : elle numérote ce qu'elle envoie et contrôle
// ce qu'elle reçoit.
#include "../src/moteur.c"
#include <stdio.h>
#include <unistd.h>

typedef struct {
    bool sens_entree;
    void *octets; IOUSBLowLatencyIsocFrame *paquets; UInt64 trame;
    IOAsyncCallback1 fin; void *ctx; bool abandon;
} Attente;

static struct {
    pthread_mutex_t v;
    Attente file[64]; int nb;
    uint64_t depart; double tics_ms, hz, accu;
    CFRunLoopRef boucle; CFRunLoopSourceRef source, muette;
    int64_t compteur;                   // trames envoyées par la carte
    int refus, refus_vus;               // prochains réglages refusés, puis total
    int perdre;                         // prochains paquets d'entrée perdus
    bool coupe, silence, absente;       // erreur au prochain envoi ; plus de réponse ; débranchée
    int64_t derniere; uint64_t bonnes, sauts; bool suivie;
    int melanges;
    int16_t table[9][17];               // table de mixage : [sortie][source]
    int16_t envois[17], retours[2][5], effet[5]; int octets[5];   // effet : [programme, volume, durée, répétition]
    int inconnues;                      // commandes qui ne visent aucun module
    bool entree_dabord;                 // ordre d'annonce de deux transferts simultanés
    _Atomic bool fini;
} C;

static UInt64 bus(void) { return (UInt64)((mach_absolute_time() - C.depart) / C.tics_ms); }
static int motif(int64_t trame, int voie) { return (int)((trame * 8 + voie) & 0x3fffff) + 1; }
static int entier(const UInt8 *p) { return p[0] | p[1] << 8 | (int8_t)p[2] << 16; }

static void recevoir(Attente *a)        // ce que la carte jouerait
{
    const UInt8 *p = a->octets;
    for (int i = 0; i < MICRO; i++) {
        a->paquets[i].frStatus = kIOReturnSuccess;
        a->paquets[i].frActCount = a->paquets[i].frReqCount;
        for (int k = 0; k < a->paquets[i].frReqCount / OCTETS_TRAME; k++, p += OCTETS_TRAME) {
            int x = entier(p);
            if (!x) { C.suivie = false; continue; }
            bool ok = true;
            for (int v = 1; v < FTU_VOIES; v++) if (entier(p + 3 * v) != x + v) ok = false;
            if (C.suivie && x != (C.derniere + 7) % 0x400000 + 1) ok = false;
            if (ok) C.bonnes++; else C.sauts++;
            C.derniere = x; C.suivie = true;
        }
    }
}

static void envoyer(Attente *a)         // ce que la carte capterait
{
    for (int i = 0; i < MICRO; i++) {
        C.accu += C.hz / 8000;
        int n = (int)C.accu; C.accu -= n;
        UInt8 *p = (UInt8 *)a->octets + i * PAQUET_MAX;
        bool perdu = C.perdre > 0 && C.perdre--;
        for (int k = 0; k < n; k++, C.compteur++)
            for (int v = 0; v < FTU_VOIES; v++, p += 3) {
                int x = motif(C.compteur, v); p[0] = x; p[1] = x >> 8; p[2] = x >> 16;
            }
        a->paquets[i].frStatus = perdu ? kIOReturnNotResponding : kIOReturnSuccess;
        a->paquets[i].frActCount = perdu ? 0 : n * OCTETS_TRAME;
        uint64_t t = C.depart + (uint64_t)((a->trame + (i + 1) / 8.0) * C.tics_ms);
        memcpy(&a->paquets[i].frTimeStamp, &t, sizeof t);
    }
}

static void servir(void *info)
{
    (void)info;
    for (;;) {
        Attente a; bool trouve = false;
        pthread_mutex_lock(&C.v);
        int j = -1;
        for (int i = 0; i < C.nb; i++) {
            Attente *f = &C.file[i];
            if (!f->abandon && (C.silence || f->trame >= bus())) continue;
            if (j < 0 || f->trame < C.file[j].trame
                || (f->trame == C.file[j].trame && f->sens_entree == C.entree_dabord)) j = i;
        }
        if (j >= 0) {
            a = C.file[j]; trouve = true;
            memmove(&C.file[j], &C.file[j + 1], (--C.nb - j) * sizeof a);
        }
        pthread_mutex_unlock(&C.v);
        if (!trouve) return;
        if (!a.abandon) { if (a.sens_entree) envoyer(&a); else recevoir(&a); }
        a.fin(a.ctx, a.abandon ? kIOReturnAborted : kIOReturnSuccess, a.paquets);
    }
}
static void inscrit(void *i, CFRunLoopRef b, CFRunLoopMode m) { (void)i; (void)m; C.boucle = b; }

static void *battre(void *x)
{
    while (!atomic_load(&C.fini)) {
        usleep(500);
        CFRunLoopRef b = C.boucle;
        if (b) { CFRunLoopSourceSignal(C.source); CFRunLoopWakeUp(b); }
    }
    return x;
}

// ---- Interfaces USB factices
static IOUSBInterfaceInterface300 g_sortie, g_entree, g_commande;
static IOUSBInterfaceInterface300 *p_sortie = &g_sortie, *p_entree = &g_entree, *p_commande = &g_commande;

static IOReturn f_voie(void *s, UInt8 n)
{
    (void)s;
    if (n == 0) return 0;
    if (C.absente) return kIOReturnNoDevice;
    if (C.refus > 0) { C.refus--; C.refus_vus++; return kIOReturnAborted; }
    return 0;
}
static IOReturn f_nb(void *s, UInt8 *n) { (void)s; *n = 1; return 0; }
static IOReturn f_tuyau(void *s, UInt8 p, UInt8 *d, UInt8 *n, UInt8 *t, UInt16 *m, UInt8 *i)
{
    (void)p; *d = s == &p_entree ? kUSBIn : kUSBOut; *n = 1; *t = kUSBIsoc; *m = PAQUET_MAX; *i = 1; return 0;
}
static IOReturn f_commande(void *s, UInt8 p, IOUSBDevRequestTO *q)
{
    (void)p;
    if (C.absente) return kIOReturnNoDevice;
    if (s == &p_commande) {
        C.melanges++;
        const UInt8 *d = q->pData;
        int rang = q->wValue >> 8, voie = q->wValue & 0xff;
        int16_t v = q->wLength == 2 ? (int16_t)(d[0] | d[1] << 8) : d[0];
        if (q->wIndex == 0x0500 && rang >= 1 && rang <= 8 && voie >= 1 && voie <= 16) C.table[rang][voie] = v;
        else if (q->wIndex == 0x0500 && rang == 9 && voie >= 1 && voie <= 16) C.envois[voie] = v;
        else if (q->wIndex == 0x0600 && rang >= 1 && rang <= 4 && voie == 0) { C.effet[rang] = v; C.octets[rang] = q->wLength; }
        else if (q->wIndex == 0x0700 && (rang == 7 || rang == 2) && voie >= 1 && voie <= 4) C.retours[rang == 7][voie] = v;
        else C.inconnues++;
    }
    q->wLenDone = q->wLength; return 0;
}
static IOReturn f_bus(void *s, UInt64 *n, AbsoluteTime *t)
{
    (void)s; (void)t; if (C.absente) return kIOReturnNoDevice; *n = bus(); return 0;
}
static CFRunLoopSourceRef f_source(void *s) { return s == &p_entree ? C.source : C.muette; }
static IOReturn f_abandon(void *s, UInt8 p)
{
    (void)p;
    pthread_mutex_lock(&C.v);
    for (int i = 0; i < C.nb; i++) if (C.file[i].sens_entree == (s == &p_entree)) C.file[i].abandon = true;
    pthread_mutex_unlock(&C.v);
    return 0;
}
static IOReturn f_transfert(void *s, UInt8 p, void *o, UInt64 trame, UInt32 n, UInt32 u,
                            IOUSBLowLatencyIsocFrame *q, IOAsyncCallback1 fin, void *ctx)
{
    (void)p; (void)n; (void)u;
    if (C.absente) return kIOReturnNoDevice;
    if (C.coupe) { C.coupe = false; return kIOReturnNotResponding; }
    pthread_mutex_lock(&C.v);
    C.file[C.nb++] = (Attente){ s == &p_entree, o, q, trame, fin, ctx, false };
    pthread_mutex_unlock(&C.v);
    return 0;
}

// ---- Un logiciel de musique factice : lit et écrit sans arrêt, comme Core Audio
typedef struct { Moteur *m; _Atomic bool stop; _Atomic uint64_t lues, fausses; } Hote;

static void *jouer(void *x)
{
    Hote *h = x; Moteur *m = h->m;
    enum { N = 128 };
    float b[N * FTU_VOIES];
    int64_t pos_s = -1, pos_e = -1; uint64_t serie = 0;
    while (!atomic_load(&h->stop)) {
        double t; uint64_t hote, se;
        moteur_repere(m, &t, &hote, &se);
        if (se != serie) { serie = se; pos_s = pos_e = -1; }
        if (!se) { usleep(1000); continue; }
        int64_t ici = (int64_t)(t + ((double)mach_absolute_time() - (double)hote) * m->hz / m->tics_s);
        if (pos_s < 0) { pos_s = ici + 1500; pos_e = ici - 600; }
        while (pos_s < ici + 1500) {
            for (int k = 0; k < N; k++) for (int v = 0; v < FTU_VOIES; v++)
                b[k * FTU_VOIES + v] = (float)(motif(pos_s + k, v) / 8388607.0);
            moteur_ecrire(m, pos_s, N, b); pos_s += N;
        }
        while (pos_e + N < ici - 600) {
            moteur_lire(m, pos_e, N, b); pos_e += N;
            for (int k = 0; k < N; k++) {
                int x0 = (int)(b[k * FTU_VOIES] * 8388608.0f);
                if (!x0) continue;                       // silence : paquet perdu ou reprise
                bool ok = true;
                for (int v = 1; v < FTU_VOIES; v++) if ((int)(b[k * FTU_VOIES + v] * 8388608.0f) != x0 + v) ok = false;
                atomic_fetch_add(ok ? &h->lues : &h->fausses, 1);
            }
        }
        usleep(1000);
    }
    return NULL;
}

// ---- Essais
static int g_fautes;
static void verifier(const char *quoi, bool ok) { printf("  %s  %s\n", ok ? "ok   " : "FAUTE", quoi); if (!ok) g_fautes++; }
static void ms(int n) { usleep(n * 1000); }

static Moteur *neuf(double hz)
{
    Moteur *m = calloc(1, sizeof *m);
    m->tics_s = C.tics_ms * 1000;
    m->pret = dispatch_semaphore_create(0);
    initialiser_table(m);
    m->sortie = &p_sortie; m->entree = &p_entree; m->commande = &p_commande;
    for (int i = 0; i < FILE_MAX; i++) {
        m->tx[i] = (Transfert){ .m = m, .octets = calloc(MICRO, PAQUET_MAX), .paquets = calloc(MICRO, sizeof(IOUSBLowLatencyIsocFrame)) };
        m->rx[i] = (Transfert){ .m = m, .octets = calloc(MICRO, PAQUET_MAX), .paquets = calloc(MICRO, sizeof(IOUSBLowLatencyIsocFrame)) };
    }
    C.hz = hz; C.accu = 0; C.compteur = 0; C.nb = 0; C.boucle = NULL;
    C.refus = C.refus_vus = C.perdre = C.melanges = 0;
    C.coupe = C.silence = C.absente = C.suivie = C.entree_dabord = false; C.bonnes = C.sauts = 0;
    return m;
}
static void jeter(Moteur *m)
{
    moteur_arreter(m);
    for (int i = 0; i < FILE_MAX; i++) { free(m->tx[i].octets); free(m->tx[i].paquets); free(m->rx[i].octets); free(m->rx[i].paquets); }
    dispatch_release(m->pret); free(m);
}
static bool avance(Moteur *m)           // du son arrive-t-il encore ?
{
    int64_t a = atomic_load(&m->recu); ms(60); return atomic_load(&m->recu) > a;
}
static bool revient(Moteur *m, int max_ms)
{
    for (int i = 0; i < max_ms / 60; i++) if (avance(m) && atomic_load(&m->actif)) return true;
    return false;
}

static void ordinaire(uint32_t hz, bool entree_dabord)
{
    printf("Lecture et enregistrement a %u Hz%s\n", hz, entree_dabord ? ", receptions annoncees avant les envois" : "");
    Moteur *m = neuf(hz * 1.0001);      // quartz de la carte décalé, comme en vrai
    C.entree_dabord = entree_dabord;
    verifier("demarre", !moteur_demarrer(m, hz, FTU_FILE_DEFAUT));
    Hote h = { .m = m }; pthread_t f; pthread_create(&f, NULL, jouer, &h);
    ms(900); atomic_store(&h.stop, true); pthread_join(f, NULL);
    verifier("tout ce que la carte recoit est intact et dans l'ordre", C.bonnes > hz / 2 && C.sauts == 0);
    float n[16]; moteur_niveaux(m, n);
    verifier("les niveaux montent des deux cotes", n[0] > 0 && n[7] > 0 && n[8] > 0 && n[15] > 0);
    verifier("tout ce que le Mac enregistre est intact", h.lues > hz / 2 && h.fausses == 0);
    verifier("aucun paquet perdu, aucune reprise", !m->perdus && !m->reprises);
    jeter(m);
}

static void pannes(void)
{
    puts("Paquets perdus en route");
    Moteur *m = neuf(48000);
    moteur_demarrer(m, 48000, FTU_FILE_DEFAUT);
    C.perdre = 5; ms(100);
    verifier("comptes, et le son continue", m->perdus == 5 && !m->reprises && avance(m));

    puts("Erreur USB en plein jeu");
    uint64_t s0 = atomic_load(&m->rep_serie); int64_t p0 = atomic_load(&m->recu); int melanges = C.melanges;
    C.coupe = true;
    ms(50);
    verifier("le son revient", revient(m, 1500));
    verifier("la ligne de temps n'est jamais revenue en arriere", atomic_load(&m->recu) > p0);
    verifier("macOS est prevenu du changement", atomic_load(&m->rep_serie) > s0);
    verifier("la table de mixage est reouverte", C.melanges >= melanges + 8);

    puts("La carte se tait sans erreur");
    C.silence = true; ms(400); C.silence = false;
    verifier("le son revient", revient(m, 1500));

    puts("Erreur USB, puis la carte refuse les reglages plusieurs fois");
    C.refus = 4; C.coupe = true;
    ms(50);
    verifier("le son revient", revient(m, 4000));
    verifier("la carte avait bien refuse", C.refus_vus == 4);

    puts("Dix coupures en moins de dix secondes");
    bool toujours = true;
    for (int i = 0; i < 10; i++) { C.coupe = true; ms(30); toujours &= revient(m, 2500); }
    verifier("le son revient a chaque fois", toujours);

    puts("Carte absente, puis arret demande");
    C.absente = true; ms(700);
    uint64_t t = mach_absolute_time();
    moteur_arreter(m);
    double d = (mach_absolute_time() - t) / C.tics_ms;
    verifier("l'arret prend moins de 0,4 s", d < 400);
    C.absente = false;
    verifier("le meme moteur redemarre ensuite", !moteur_demarrer(m, 96000, FTU_FILE_DEFAUT) && avance(m));
    jeter(m);
}

static bool table_juste(bool centre)      // chaque entrée vers chaque sortie, et le son du Mac intact
{
    for (int s = 1; s <= 8; s++) for (int e = 1; e <= 8; e++)
        if (C.table[s][e] != (centre && s <= 2 && e <= 4 ? 0 : FTU_COUPE)) return false;
    for (int s = 1; s <= 8; s++) if (C.table[s][8 + s] != 0) return false;
    return true;
}

static void faire_table(Table t, bool centre)
{
    for (int s = 0; s < 8; s++) for (int e = 0; e < 16; e++)
        t[s][e] = e < 8 ? (centre && s < 2 && e < 4 ? 0 : FTU_COUPE) : e == 8 + s ? 0 : FTU_INTACT;
}

static void ecoute(void)
{
    puts("Ecoute directe dans les deux ecouteurs");
    Moteur *m = neuf(48000);
    for (int s = 0; s < 9; s++) for (int e = 0; e < 17; e++) C.table[s][e] = 77;
    Table t; faire_table(t, true);
    moteur_table(m, t);
    verifier("se regle sans demarrer le son", C.table[1][1] == 0 && C.table[2][1] == 0 && C.table[3][1] == FTU_COUPE);
    moteur_demarrer(m, 48000, FTU_FILE_DEFAUT);
    verifier("tient avec le son du Mac", table_juste(true));
    for (int s = 0; s < 9; s++) for (int e = 0; e < 17; e++) C.table[s][e] = 77;   // carte réinitialisée
    C.coupe = true; ms(50);
    verifier("revient apres une panne", revient(m, 1500) && table_juste(true));
    faire_table(t, false); moteur_table(m, t);
    verifier("se coupe entierement", table_juste(false));
    int avant = C.melanges;
    t[4][2] = -6 * 256; moteur_table(m, t);
    verifier("un seul curseur bouge : une seule commande", C.melanges == avant + 1 && C.table[5][3] == -6 * 256);
    t[0][0] = 5;
    verifier("un gain interdit est refuse en bloc", moteur_table(m, t) == kIOReturnBadArgument && C.melanges == avant + 1);
    jeter(m);
}

static void effets(void)
{
    puts("Reverberation et echo de la carte");
    Moteur *m = neuf(48000);
    memset(C.envois, 77, sizeof C.envois); memset(C.retours, 77, sizeof C.retours); memset(C.effet, 77, sizeof C.effet);
    C.inconnues = 0;
    Table t; faire_table(t, true); moteur_table(m, t);
    moteur_demarrer(m, 48000, FTU_FILE_DEFAUT);
    verifier("rien n'est touche tant qu'on ne regle rien", C.effet[1] == 0x4d4d && C.envois[1] == 0x4d4d && C.retours[0][1] == 0x4d4d);
    Effets e = { [FX_PROGRAMME] = 7, [FX_VOLUME] = 100, [FX_DUREE] = 127, [FX_REPETITION] = 40 };
    for (int i = FX_ENVOI; i < FTU_EFFETS; i++) e[i] = FTU_COUPE;
    e[FX_ENVOI] = -1536; e[FX_ENVOI + 15] = -256; e[FX_RETOUR] = e[FX_RETOUR + 1] = -768;
    int avant = C.melanges;
    verifier("accepte", !moteur_effets(m, e));
    #define JUSTE (C.effet[1] == 7 && C.effet[2] == 100 && C.effet[3] == 0x7f00 && C.effet[4] == 40 \
        && C.envois[1] == -1536 && C.envois[2] == FTU_COUPE && C.envois[16] == -256 \
        && C.retours[0][1] == -768 && C.retours[1][2] == -768 && C.retours[0][4] == FTU_COUPE && C.retours[1][3] == FTU_COUPE)
    verifier("chaque reglage arrive au bon endroit", JUSTE);
    verifier("programme et duree sur deux octets, volume et repetition sur un", C.octets[1] == 2 && C.octets[2] == 1 && C.octets[3] == 2 && C.octets[4] == 1);
    verifier("la table de mixage ne bouge pas", table_juste(true) && C.melanges == avant + 28);
    avant = C.melanges; e[FX_DUREE] = 20; moteur_effets(m, e);
    verifier("un seul bouton tourne : une seule commande", C.melanges == avant + 1 && C.effet[3] == 20 << 8);
    e[FX_DUREE] = 127; moteur_effets(m, e);
    memset(C.envois, 77, sizeof C.envois); memset(C.retours, 77, sizeof C.retours); memset(C.effet, 77, sizeof C.effet);
    C.coupe = true; ms(50);
    verifier("tout revient apres une panne", revient(m, 1500) && JUSTE);
    avant = C.melanges;
    bool refuse = true;
    int faux[][2] = { { FX_PROGRAMME, 8 }, { FX_VOLUME, 128 }, { FX_DUREE, -1 }, { FX_ENVOI + 3, 1 }, { FX_RETOUR, 5 } };
    for (int i = 0; i < 5; i++) { Effets f; memcpy(f, e, sizeof f); f[faux[i][0]] = (int16_t)faux[i][1]; refuse &= moteur_effets(m, f) == kIOReturnBadArgument; }
    verifier("les valeurs interdites sont refusees sans rien envoyer", refuse && C.melanges == avant && !C.inconnues);
    jeter(m);
}

static void departs(void)
{
    puts("La carte refuse le premier demarrage");
    Moteur *m = neuf(48000);
    C.refus = 2;
    verifier("demarre quand meme", !moteur_demarrer(m, 48000, FTU_FILE_DEFAUT));
    jeter(m);
    puts("Carte qui refuse toujours");
    m = neuf(48000);
    C.refus = 1000;
    uint64_t t = mach_absolute_time();
    kern_return_t r = moteur_demarrer(m, 48000, FTU_FILE_DEFAUT);
    verifier("echec annonce en moins de 2 s", r && (mach_absolute_time() - t) / C.tics_ms < 2000);
    jeter(m);
}

int main(void)
{
    mach_timebase_info_data_t tb; mach_timebase_info(&tb);
    pthread_mutex_init(&C.v, NULL);
    C.tics_ms = 1e6 * tb.denom / tb.numer; C.depart = mach_absolute_time();
    CFRunLoopSourceContext c = { .perform = servir, .schedule = inscrit }, vide = { .perform = NULL };
    C.source = CFRunLoopSourceCreate(NULL, 0, &c); C.muette = CFRunLoopSourceCreate(NULL, 0, &vide);
    IOUSBInterfaceInterface300 f = {
        .SetAlternateInterface = f_voie, .GetNumEndpoints = f_nb, .GetPipeProperties = f_tuyau,
        .ControlRequestTO = f_commande, .GetBusFrameNumber = f_bus, .GetInterfaceAsyncEventSource = f_source,
        .AbortPipe = f_abandon, .LowLatencyReadIsochPipeAsync = f_transfert, .LowLatencyWriteIsochPipeAsync = f_transfert };
    g_sortie = g_entree = g_commande = f;
    pthread_t p; pthread_create(&p, NULL, battre, NULL);
    ordinaire(44100, false); ordinaire(48000, false); ordinaire(88200, false); ordinaire(96000, false);
    ordinaire(48000, true);
    departs(); ecoute(); effets(); pannes();
    atomic_store(&C.fini, true); pthread_join(p, NULL);
    printf("%d faute(s)\n", g_fautes);
    return g_fautes != 0;
}
