// Pilote Core Audio (AudioServerPlugIn) de la Fast Track Ultra.
// Présente la carte à macOS ; tout l'échange USB est dans moteur.c.
#include <unistd.h>
#include "moteur.h"

#include <CoreAudio/AudioServerPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <dispatch/dispatch.h>
#include <mach/mach_time.h>
#include <os/log.h>
#include <pthread.h>
#include <stdatomic.h>
#include <string.h>

enum { ID_CARTE = 2, ID_ENTREE = 3, ID_SORTIE = 4 };
enum { PROP_ETAT = 'ftuE', PROP_ECOUTE = 'ftuD', PROP_TABLE = 'ftuT', PROP_NIVEAUX = 'ftuN', PROP_EFFETS = 'ftuF' };
#define UID_CARTE  CFSTR("fr.sebus.fasttrackultra:0763:2080")
#define UID_MODELE CFSTR("fr.sebus.fasttrackultra:modele")
#define CLE_FREQUENCE CFSTR("frequence")
#define CLE_ECOUTE    CFSTR("ecoute")       // version 0.1.3 seulement
#define CLE_TABLE     CFSTR("table")
#define CLE_EFFETS    CFSTR("effets")

static const Float64 FREQUENCES[] = { 44100, 48000, 88200, 96000 };
enum { NB_FREQUENCES = 4 };

static AudioServerPlugInHostRef g_hote;
static _Atomic ULONG g_refs = 1;
static dispatch_queue_t g_file;               // arrivées et départs de la carte
static pthread_mutex_t g_verrou = PTHREAD_MUTEX_INITIALIZER;
// Protégés par g_verrou
static uint64_t g_registre;                   // identifiant IOKit de la carte branchée
static int g_clients;
static bool g_demarre;
static Table g_table;                         // table de mixage voulue, gardée d'une session à l'autre
static Effets g_effets;                       // réverbération et écho, de même
// Lisibles sans verrou
static _Atomic(Moteur *) g_moteur;
static _Atomic bool g_present;
static _Atomic uint32_t g_hz = 48000;
static _Atomic uint32_t g_flux_actifs = 3;    // bit 0 : entrée, bit 1 : sortie

static os_log_t journal(void)
{
    static os_log_t j; static dispatch_once_t une;
    dispatch_once(&une, ^{ j = os_log_create("fr.sebus.fasttrackultra", "pilote"); });
    return j;
}

// Marges de sécurité, en trames. L'entrée arrive par blocs de 1 ms ; la sortie est confiée
// à l'USB FTU_FILE_DEFAUT ms à l'avance.
static UInt32 marge_entree(void) { return atomic_load(&g_hz) * 2 / 1000; }
static UInt32 marge_sortie(void) { return atomic_load(&g_hz) * (2 * FTU_FILE_DEFAUT + 1) / 2000; }

// ---------------------------------------------------------------- Branchement à chaud

static void prevenir(AudioObjectID id, AudioObjectPropertySelector s)
{
    AudioObjectPropertyAddress a = { s, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain };
    g_hote->PropertiesChanged(g_hote, id, 1, &a);
}

// Écoute directe : un raccourci qui règle toute la partie « entrées » de la table.
static const char *const ECOUTES[] = { "centre", "coupee" };

static int16_t gain_ecoute(int mode, int sortie, int entree)
{
    return mode == 0 && sortie < 2 && entree < 4 ? 0 : FTU_COUPE;
}

static int ecoute_nommee(CFTypeRef t)
{
    char n[16] = "";
    if (t && CFGetTypeID(t) == CFStringGetTypeID()) CFStringGetCString(t, n, sizeof n, kCFStringEncodingUTF8);
    for (int i = 0; i < 2; i++) if (!strcmp(n, ECOUTES[i])) return i;
    return -1;
}

// Sous g_verrou
static void regler_entrees(int mode)
{
    for (int s = 0; s < FTU_VOIES; s++)
        for (int e = 0; e < FTU_VOIES; e++) g_table[s][e] = gain_ecoute(mode, s, e);
}

static CFStringRef nom_ecoute(void)
{
    int juste[2] = { 1, 1 }, intacts = 0;
    pthread_mutex_lock(&g_verrou);
    for (int s = 0; s < FTU_VOIES; s++)
        for (int e = 0; e < FTU_VOIES; e++) {
            intacts += g_table[s][e] == FTU_INTACT;
            for (int i = 0; i < 2; i++) juste[i] &= g_table[s][e] == gain_ecoute(i, s, e);
        }
    pthread_mutex_unlock(&g_verrou);
    return juste[0] ? CFSTR("centre") : juste[1] ? CFSTR("coupee")
         : intacts == FTU_VOIES * FTU_VOIES ? CFSTR("carte") : CFSTR("personnelle");
}

static bool table_valide(CFTypeRef d, Table t)
{
    if (!d || CFGetTypeID(d) != CFDataGetTypeID() || CFDataGetLength(d) != sizeof(Table)) return false;
    memcpy(t, CFDataGetBytePtr(d), sizeof(Table));
    for (int s = 0; s < FTU_VOIES; s++)
        for (int e = 0; e < FTU_SOURCES; e++) if (t[s][e] > 0 && t[s][e] != FTU_INTACT) return false;
    return true;
}

static bool effets_valides(CFTypeRef d, Effets e)
{
    if (!d || CFGetTypeID(d) != CFDataGetTypeID() || CFDataGetLength(d) != sizeof(Effets)) return false;
    memcpy(e, CFDataGetBytePtr(d), sizeof(Effets));
    return moteur_effets_valides(e);
}

// Sous g_verrou.
static void appliquer_effets(Moteur *m)
{
    kern_return_t r = moteur_effets(m, g_effets);
    if (r) os_log_error(journal(), "effets : 0x%x", r);
}

// Sous g_verrou. La table se règle sans démarrer le son : aucun logiciel n'a besoin d'être ouvert.
static void appliquer_table(Moteur *m)
{
    kern_return_t r = moteur_table(m, g_table);
    if (r) os_log_error(journal(), "table de mixage : 0x%x", r);
}

static void prevenir_liste(void)
{
    prevenir(kAudioObjectPlugInObject, kAudioPlugInPropertyDeviceList);
    prevenir(kAudioObjectPlugInObject, kAudioObjectPropertyOwnedObjects);
}

// La carte est-elle encore branchée ? (son identifiant disparaît avec elle)
static bool encore_la(uint64_t id)
{
    io_service_t s = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(id));
    if (s) IOObjectRelease(s);
    return s != 0;
}

// Réessaie tant que la carte est branchée : un logiciel peut garder longtemps l'ancienne session.
static void brancher(io_service_t carte, int essai)
{
    uint64_t id = 0;
    IORegistryEntryGetRegistryEntryID(carte, &id);
    if (essai && !encore_la(id)) { IOObjectRelease(carte); return; }
    kern_return_t r = kIOReturnBusy;
    bool ouvert = false;
    pthread_mutex_lock(&g_verrou);
    if (atomic_load(&g_present)) { pthread_mutex_unlock(&g_verrou); IOObjectRelease(carte); return; }
    Moteur *ancien = atomic_load(&g_moteur);
    if (ancien && g_clients == 0) {           // plus personne ne lit l'ancienne session
        atomic_store(&g_moteur, NULL);
        moteur_fermer(ancien);
        ancien = NULL;
    }
    if (!ancien) {
        Moteur *m = moteur_ouvrir(carte, &r);
        if (m) {
            appliquer_table(m);
            appliquer_effets(m);
            g_registre = id;
            atomic_store(&g_moteur, m);
            atomic_store(&g_present, true);
            ouvert = true;
        }
    }
    pthread_mutex_unlock(&g_verrou);

    if (ouvert) {
        os_log(journal(), "carte prete");
        IOObjectRelease(carte);
        prevenir_liste();
    } else {
        if (essai == 20) os_log_error(journal(), "ouverture toujours impossible : 0x%x", r);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (essai < 20 ? 500 : 2000) * NSEC_PER_MSEC), g_file,
                       ^{ brancher(carte, essai < 100 ? essai + 1 : essai); });
    }
}

static void arrivee(void *ctx, io_iterator_t it)
{
    (void)ctx;
    io_service_t s;
    while ((s = IOIteratorNext(it))) brancher(s, 0);
}

static void depart(void *ctx, io_iterator_t it)
{
    (void)ctx;
    io_service_t s;
    while ((s = IOIteratorNext(it))) {
        uint64_t id = 0;
        IORegistryEntryGetRegistryEntryID(s, &id);
        IOObjectRelease(s);
        pthread_mutex_lock(&g_verrou);
        bool notre = atomic_load(&g_present) && id == g_registre;
        if (notre) {
            atomic_store(&g_present, false);
            Moteur *m = atomic_load(&g_moteur);
            if (m) moteur_arreter(m);         // la mémoire reste valide tant que des clients lisent
            g_demarre = false;
        }
        pthread_mutex_unlock(&g_verrou);
        if (notre) { os_log(journal(), "carte debranchee"); prevenir_liste(); }
    }
}

static CFMutableDictionaryRef recherche(void)
{
    CFMutableDictionaryRef d = IOServiceMatching("IOUSBHostDevice");
    int v = FTU_VENDEUR, p = FTU_PRODUIT;
    CFNumberRef a = CFNumberCreate(NULL, kCFNumberIntType, &v), b = CFNumberCreate(NULL, kCFNumberIntType, &p);
    CFDictionarySetValue(d, CFSTR(kUSBVendorID), a);
    CFDictionarySetValue(d, CFSTR(kUSBProductID), b);
    CFRelease(a); CFRelease(b);
    return d;
}

static void surveiller(void)
{
    IONotificationPortRef port = IONotificationPortCreate(kIOMainPortDefault);
    IONotificationPortSetDispatchQueue(port, g_file);
    io_iterator_t it;
    if (!IOServiceAddMatchingNotification(port, kIOTerminatedNotification, recherche(), depart, NULL, &it))
        depart(NULL, it);
    if (!IOServiceAddMatchingNotification(port, kIOMatchedNotification, recherche(), arrivee, NULL, &it))
        arrivee(NULL, it);
}

// ---------------------------------------------------------------- Propriétés

static AudioStreamBasicDescription format(Float64 hz)
{
    return (AudioStreamBasicDescription){
        .mSampleRate = hz, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagsNativeEndian | kAudioFormatFlagIsPacked,
        .mBytesPerPacket = 4 * FTU_VOIES, .mFramesPerPacket = 1, .mBytesPerFrame = 4 * FTU_VOIES,
        .mChannelsPerFrame = FTU_VOIES, .mBitsPerChannel = 32 };
}

// Une ligne au journal par session, pour comprendre après coup ce qui s'est passé.
static void bilan(Moteur *m)
{
    MoteurEtat e;
    moteur_etat(m, &e);
    os_log(journal(), "fin de session : %.0f s a %u Hz, perdus %llu, reprises %llu, tardives %llu",
           (double)e.trames_entree / atomic_load(&g_hz), atomic_load(&g_hz), e.paquets_perdus, e.reprises,
           e.trames_tardives);
}

static CFStringRef texte_etat(void)
{
    MoteurEtat e = { 0 };
    pthread_mutex_lock(&g_verrou);
    Moteur *m = atomic_load(&g_moteur);
    if (m) moteur_etat(m, &e);
    CFStringRef s = CFStringCreateWithFormat(NULL, NULL,
        CFSTR("present=%d actif=%d clients=%d hz=%u reel=%.2f recu=%llu perdus=%llu reprises=%llu "
              "tardives=%llu vides=%llu retard_max_us=%.0f gigue_max_us=%.0f "
              "octets_sortie=%llu points_refuses=%d cretes=%.4f/%.4f/%.4f/%.4f/%.4f/%.4f/%.4f/%.4f"),
        atomic_load(&g_present), g_demarre, g_clients, atomic_load(&g_hz), e.frequence, e.trames_entree,
        e.paquets_perdus, e.reprises, e.trames_tardives, e.lectures_vides, e.retard_max_us, e.gigue_max_us,
        e.octets_sortie, e.points_refuses, e.crete[0], e.crete[1], e.crete[2], e.crete[3], e.crete[4],
        e.crete[5], e.crete[6], e.crete[7]);
    pthread_mutex_unlock(&g_verrou);
    return s;
}

// Une propriété est d'abord construite ici, puis sa taille ou son contenu est renvoyé :
// les deux ne peuvent donc pas se contredire.
typedef struct {
    union {
        UInt32 u32[16]; Float64 f64; CFTypeRef texte; AudioObjectID ids[4];
        AudioStreamBasicDescription format; AudioStreamRangedDescription formats[NB_FREQUENCES];
        AudioValueRange plages[NB_FREQUENCES]; AudioServerPlugInCustomPropertyInfo perso[5];
        UInt8 disposition[offsetof(AudioChannelLayout, mChannelDescriptions)
                          + FTU_VOIES * sizeof(AudioChannelDescription)];
    } v;
    UInt32 taille, element;     // element : pour tronquer une liste proprement
    bool est_texte;             // ou tout autre objet CoreFoundation à libérer
} Valeur;

static OSStatus v_u32(Valeur *x, UInt32 n) { x->v.u32[0] = n; x->taille = x->element = 4; return 0; }
static OSStatus v_f64(Valeur *x, Float64 n) { x->v.f64 = n; x->taille = x->element = 8; return 0; }
static OSStatus v_texte(Valeur *x, CFTypeRef s)   // prend possession de s
{
    x->v.texte = s; x->taille = x->element = sizeof s; x->est_texte = true; return 0;
}
static OSStatus v_ids(Valeur *x, UInt32 n, AudioObjectID a, AudioObjectID b)
{
    x->v.ids[0] = a; x->v.ids[1] = b; x->element = sizeof a; x->taille = n * x->element; return 0;
}

static CFStringRef nom_voie(bool entree, UInt32 n)
{
    if (n == 7) return CFSTR("S/PDIF gauche");
    if (n == 8) return CFSTR("S/PDIF droite");
    return CFStringCreateWithFormat(NULL, NULL, entree ? CFSTR("Entrée %u") : CFSTR("Sortie %u"), n);
}

static OSStatus lire_greffon(const AudioObjectPropertyAddress *a, UInt32 tq, const void *q, Valeur *x)
{
    bool la = atomic_load(&g_present);
    switch (a->mSelector) {
    case kAudioObjectPropertyBaseClass: return v_u32(x, kAudioObjectClassID);
    case kAudioObjectPropertyClass: return v_u32(x, kAudioPlugInClassID);
    case kAudioObjectPropertyOwner: return v_u32(x, kAudioObjectUnknown);
    case kAudioObjectPropertyManufacturer: return v_texte(x, CFSTR("M-Audio (pilote libre)"));
    case kAudioObjectPropertyOwnedObjects:
    case kAudioPlugInPropertyDeviceList: return v_ids(x, la, ID_CARTE, 0);
    case kAudioPlugInPropertyTranslateUIDToDevice:
        if (tq != sizeof(CFStringRef) || !q) return kAudioHardwareBadPropertySizeError;
        return v_u32(x, la && CFEqual(*(const CFStringRef *)q, UID_CARTE) ? ID_CARTE : kAudioObjectUnknown);
    case kAudioPlugInPropertyResourceBundle: return v_texte(x, CFSTR(""));
    }
    return kAudioHardwareUnknownPropertyError;
}

static OSStatus lire_carte(const AudioObjectPropertyAddress *a, Valeur *x)
{
    bool entree = a->mScope == kAudioObjectPropertyScopeInput, sortie = a->mScope == kAudioObjectPropertyScopeOutput;
    switch (a->mSelector) {
    case kAudioObjectPropertyBaseClass: return v_u32(x, kAudioObjectClassID);
    case kAudioObjectPropertyClass: return v_u32(x, kAudioDeviceClassID);
    case kAudioObjectPropertyOwner: return v_u32(x, kAudioObjectPlugInObject);
    case kAudioObjectPropertyName: return v_texte(x, CFSTR("Fast Track Ultra"));
    case kAudioObjectPropertyManufacturer: return v_texte(x, CFSTR("M-Audio"));
    case kAudioObjectPropertyElementName:
        if ((!entree && !sortie) || a->mElement < 1 || a->mElement > FTU_VOIES) break;
        return v_texte(x, nom_voie(entree, a->mElement));
    case kAudioObjectPropertyOwnedObjects:
    case kAudioDevicePropertyStreams:
        return entree ? v_ids(x, 1, ID_ENTREE, 0) : sortie ? v_ids(x, 1, ID_SORTIE, 0)
                      : v_ids(x, 2, ID_ENTREE, ID_SORTIE);
    case kAudioObjectPropertyControlList: return v_ids(x, 0, 0, 0);
    case kAudioDevicePropertyDeviceUID: return v_texte(x, UID_CARTE);
    case kAudioDevicePropertyModelUID: return v_texte(x, UID_MODELE);
    case kAudioDevicePropertyTransportType: return v_u32(x, kAudioDeviceTransportTypeUSB);
    case kAudioDevicePropertyRelatedDevices: return v_ids(x, 1, ID_CARTE, 0);
    case kAudioDevicePropertyClockDomain: return v_u32(x, 0);
    case kAudioDevicePropertyDeviceIsAlive: return v_u32(x, atomic_load(&g_present));
    case kAudioDevicePropertyDeviceIsRunning: {
        pthread_mutex_lock(&g_verrou); bool d = g_demarre; pthread_mutex_unlock(&g_verrou);
        return v_u32(x, d);
    }
    case kAudioDevicePropertyDeviceCanBeDefaultDevice:
    case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice:
        return entree || sortie ? v_u32(x, 1) : kAudioHardwareUnknownPropertyError;
    case kAudioDevicePropertyLatency: return entree || sortie ? v_u32(x, 0) : kAudioHardwareUnknownPropertyError;
    case kAudioDevicePropertySafetyOffset:
        return entree ? v_u32(x, marge_entree()) : sortie ? v_u32(x, marge_sortie())
                      : kAudioHardwareUnknownPropertyError;
    case kAudioDevicePropertyNominalSampleRate: return v_f64(x, atomic_load(&g_hz));
    case kAudioDevicePropertyAvailableNominalSampleRates:
        for (int i = 0; i < NB_FREQUENCES; i++) x->v.plages[i] = (AudioValueRange){ FREQUENCES[i], FREQUENCES[i] };
        x->element = sizeof(AudioValueRange); x->taille = NB_FREQUENCES * x->element; return 0;
    case kAudioDevicePropertyIsHidden: return v_u32(x, 0);
    case kAudioDevicePropertyZeroTimeStampPeriod: return v_u32(x, FTU_PERIODE);
    case kAudioDevicePropertyClockIsStable: return v_u32(x, 1);
    case kAudioDevicePropertyClockAlgorithm: return v_u32(x, kAudioDeviceClockAlgorithmRaw);  // déjà lissée
    case kAudioDevicePropertyPreferredChannelsForStereo:
        if (!entree && !sortie) break;
        x->v.u32[0] = 1; x->v.u32[1] = 2; x->element = x->taille = 8; return 0;
    case kAudioDevicePropertyPreferredChannelLayout: {
        if (!entree && !sortie) break;
        AudioChannelLayout *d = (AudioChannelLayout *)x->v.disposition;
        d->mChannelLayoutTag = kAudioChannelLayoutTag_UseChannelDescriptions;
        d->mNumberChannelDescriptions = FTU_VOIES;
        for (UInt32 i = 0; i < FTU_VOIES; i++)
            d->mChannelDescriptions[i].mChannelLabel = i == 0 ? kAudioChannelLabel_Left
                : i == 1 ? kAudioChannelLabel_Right : kAudioChannelLabel_Discrete_0 + i;
        x->element = x->taille = sizeof x->v.disposition; return 0;
    }
    case kAudioObjectPropertyCustomPropertyInfoList:
        x->v.perso[0] = (AudioServerPlugInCustomPropertyInfo){ PROP_ETAT,
            kAudioServerPlugInCustomPropertyDataTypeCFString, kAudioServerPlugInCustomPropertyDataTypeNone };
        for (int i = 1; i < 5; i++) x->v.perso[i] = x->v.perso[0];
        x->v.perso[1].mSelector = PROP_ECOUTE;
        x->v.perso[2].mSelector = PROP_TABLE;
        x->v.perso[3].mSelector = PROP_NIVEAUX;
        x->v.perso[4].mSelector = PROP_EFFETS;
        x->v.perso[2].mPropertyDataType = x->v.perso[3].mPropertyDataType = x->v.perso[4].mPropertyDataType
            = kAudioServerPlugInCustomPropertyDataTypeCFPropertyList;
        x->element = sizeof x->v.perso[0]; x->taille = sizeof x->v.perso; return 0;
    case PROP_ECOUTE:
        return v_texte(x, nom_ecoute());
    case PROP_TABLE: {
        pthread_mutex_lock(&g_verrou);
        CFDataRef d = CFDataCreate(NULL, (const UInt8 *)g_table, sizeof(Table));
        pthread_mutex_unlock(&g_verrou);
        return v_texte(x, d);
    }
    case PROP_EFFETS: {
        pthread_mutex_lock(&g_verrou);
        CFDataRef d = CFDataCreate(NULL, (const UInt8 *)g_effets, sizeof(Effets));
        pthread_mutex_unlock(&g_verrou);
        return v_texte(x, d);
    }
    case PROP_NIVEAUX: {                      // la lecture remet les crêtes à zéro
        float n[2 * FTU_VOIES] = { 0 };
        pthread_mutex_lock(&g_verrou);
        Moteur *m = atomic_load(&g_moteur);
        if (m && g_demarre) moteur_niveaux(m, n);
        pthread_mutex_unlock(&g_verrou);
        return v_texte(x, CFDataCreate(NULL, (const UInt8 *)n, sizeof n));
    }
    case PROP_ETAT: return v_texte(x, texte_etat());
    }
    return kAudioHardwareUnknownPropertyError;
}

static OSStatus lire_flux(AudioObjectID id, const AudioObjectPropertyAddress *a, Valeur *x)
{
    bool entree = id == ID_ENTREE;
    switch (a->mSelector) {
    case kAudioObjectPropertyBaseClass: return v_u32(x, kAudioObjectClassID);
    case kAudioObjectPropertyClass: return v_u32(x, kAudioStreamClassID);
    case kAudioObjectPropertyOwner: return v_u32(x, ID_CARTE);
    case kAudioObjectPropertyOwnedObjects: return v_ids(x, 0, 0, 0);
    case kAudioObjectPropertyName: return v_texte(x, entree ? CFSTR("Entrées") : CFSTR("Sorties"));
    case kAudioStreamPropertyIsActive: return v_u32(x, (atomic_load(&g_flux_actifs) >> (entree ? 0 : 1)) & 1);
    case kAudioStreamPropertyDirection: return v_u32(x, entree);
    case kAudioStreamPropertyTerminalType:
        return v_u32(x, entree ? kAudioStreamTerminalTypeMicrophone : kAudioStreamTerminalTypeLine);
    case kAudioStreamPropertyStartingChannel: return v_u32(x, 1);
    case kAudioStreamPropertyLatency: return v_u32(x, 0);
    case kAudioStreamPropertyVirtualFormat:
    case kAudioStreamPropertyPhysicalFormat:
        x->v.format = format(atomic_load(&g_hz)); x->element = x->taille = sizeof x->v.format; return 0;
    case kAudioStreamPropertyAvailableVirtualFormats:
    case kAudioStreamPropertyAvailablePhysicalFormats:
        for (int i = 0; i < NB_FREQUENCES; i++) {
            x->v.formats[i].mFormat = format(FREQUENCES[i]);
            x->v.formats[i].mSampleRateRange = (AudioValueRange){ FREQUENCES[i], FREQUENCES[i] };
        }
        x->element = sizeof x->v.formats[0]; x->taille = NB_FREQUENCES * x->element; return 0;
    }
    return kAudioHardwareUnknownPropertyError;
}

static OSStatus lire(AudioObjectID id, const AudioObjectPropertyAddress *a, UInt32 tq, const void *q, Valeur *x)
{
    if (!a) return kAudioHardwareIllegalOperationError;
    memset(x, 0, sizeof *x);
    switch (id) {
    case kAudioObjectPlugInObject: return lire_greffon(a, tq, q, x);
    case ID_CARTE: return lire_carte(a, x);
    case ID_ENTREE: case ID_SORTIE: return lire_flux(id, a, x);
    }
    return kAudioHardwareBadObjectError;
}

static Boolean P_Existe(AudioServerPlugInDriverRef p, AudioObjectID id, pid_t pid, const AudioObjectPropertyAddress *a)
{
    (void)p; (void)pid;
    if (a && id == kAudioObjectPlugInObject && a->mSelector == kAudioPlugInPropertyTranslateUIDToDevice) return true;
    Valeur x;
    OSStatus r = lire(id, a, 0, NULL, &x);
    if (!r && x.est_texte) CFRelease(x.v.texte);
    return r == 0;
}

static bool modifiable(AudioObjectID id, AudioObjectPropertySelector s)
{
    if (id == ID_CARTE) return s == kAudioDevicePropertyNominalSampleRate || s == PROP_ECOUTE || s == PROP_TABLE
        || s == PROP_EFFETS;
    if (id == ID_ENTREE || id == ID_SORTIE)
        return s == kAudioStreamPropertyIsActive || s == kAudioStreamPropertyVirtualFormat
            || s == kAudioStreamPropertyPhysicalFormat;
    return false;
}

static OSStatus P_Modifiable(AudioServerPlugInDriverRef p, AudioObjectID id, pid_t pid,
                             const AudioObjectPropertyAddress *a, Boolean *oui)
{
    if (!oui) return kAudioHardwareIllegalOperationError;
    if (!P_Existe(p, id, pid, a)) return kAudioHardwareUnknownPropertyError;
    *oui = modifiable(id, a->mSelector);
    return 0;
}

static OSStatus P_Taille(AudioServerPlugInDriverRef p, AudioObjectID id, pid_t pid,
                         const AudioObjectPropertyAddress *a, UInt32 tq, const void *q, UInt32 *taille)
{
    (void)p; (void)pid;
    if (!taille) return kAudioHardwareIllegalOperationError;
    if (a && id == kAudioObjectPlugInObject && a->mSelector == kAudioPlugInPropertyTranslateUIDToDevice) {
        *taille = sizeof(AudioObjectID); return 0;
    }
    Valeur x;
    OSStatus r = lire(id, a, tq, q, &x);
    if (r) return r;
    if (x.est_texte) CFRelease(x.v.texte);
    *taille = x.taille;
    return 0;
}

static OSStatus P_Lire(AudioServerPlugInDriverRef p, AudioObjectID id, pid_t pid, const AudioObjectPropertyAddress *a,
                       UInt32 tq, const void *q, UInt32 place, UInt32 *ecrit, void *dst)
{
    (void)p; (void)pid;
    if (!ecrit || !dst) return kAudioHardwareIllegalOperationError;
    Valeur x;
    OSStatus r = lire(id, a, tq, q, &x);
    if (r) return r;
    UInt32 n = x.taille;
    if (place < n) {                          // une liste peut être tronquée, pas une valeur simple
        n = x.element ? place / x.element * x.element : 0;
        if (n == 0) { if (x.est_texte) CFRelease(x.v.texte); return kAudioHardwareBadPropertySizeError; }
    }
    memcpy(dst, &x.v, n);
    *ecrit = n;
    return 0;
}

static OSStatus demander_frequence(Float64 hz)
{
    if (!moteur_frequence_valide(hz)) return kAudioDeviceUnsupportedFormatError;
    if ((uint32_t)hz != atomic_load(&g_hz))   // jamais depuis l'appel en cours
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            g_hote->RequestDeviceConfigurationChange(g_hote, ID_CARTE, (UInt64)hz, NULL);
        });
    return 0;
}

// Un curseur qu'on fait glisser écrit souvent : un seul enregistrement, une fois le geste calmé. Prend `d`.
static void garder(CFStringRef cle, CFDataRef d, _Atomic uint32_t *tour)
{
    uint32_t ce_tour = atomic_fetch_add(tour, 1) + 1;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), g_file, ^{
        if (atomic_load(tour) == ce_tour) g_hote->WriteToStorage(g_hote, cle, d);
        CFRelease(d);
    });
}

static OSStatus changer_effets(const Effets e)
{
    static _Atomic uint32_t tour;
    pthread_mutex_lock(&g_verrou);
    memcpy(g_effets, e, sizeof(Effets));
    CFDataRef d = CFDataCreate(NULL, (const UInt8 *)g_effets, sizeof(Effets));
    Moteur *m = atomic_load(&g_moteur);
    if (m && atomic_load(&g_present)) appliquer_effets(m);
    pthread_mutex_unlock(&g_verrou);
    garder(CLE_EFFETS, d, &tour);
    prevenir(ID_CARTE, PROP_EFFETS);
    return 0;
}

// `table` : nouvelle table, ou NULL pour appliquer le raccourci `mode`.
static OSStatus changer_table(const int16_t (*table)[FTU_SOURCES], int mode)
{
    pthread_mutex_lock(&g_verrou);
    if (table) memcpy(g_table, table, sizeof(Table)); else regler_entrees(mode);
    CFDataRef d = CFDataCreate(NULL, (const UInt8 *)g_table, sizeof(Table));
    Moteur *m = atomic_load(&g_moteur);
    if (m && atomic_load(&g_present)) appliquer_table(m);
    pthread_mutex_unlock(&g_verrou);
    static _Atomic uint32_t tour;
    garder(CLE_TABLE, d, &tour);
    prevenir(ID_CARTE, PROP_TABLE);
    prevenir(ID_CARTE, PROP_ECOUTE);
    return 0;
}

static OSStatus P_Ecrire(AudioServerPlugInDriverRef p, AudioObjectID id, pid_t pid, const AudioObjectPropertyAddress *a,
                         UInt32 tq, const void *q, UInt32 taille, const void *src)
{
    (void)tq; (void)q;
    if (!src) return kAudioHardwareIllegalOperationError;
    if (!P_Existe(p, id, pid, a)) return kAudioHardwareUnknownPropertyError;
    if (!modifiable(id, a->mSelector)) return kAudioHardwareUnsupportedOperationError;
    if (id == ID_CARTE && a->mSelector == PROP_ECOUTE)
    {
        if (taille != sizeof(CFTypeRef)) return kAudioHardwareBadPropertySizeError;
        int mode = ecoute_nommee(*(const CFTypeRef *)src);
        return mode < 0 ? kAudioHardwareIllegalOperationError : changer_table(NULL, mode);
    }
    if (id == ID_CARTE && a->mSelector == PROP_TABLE) {
        if (taille != sizeof(CFTypeRef)) return kAudioHardwareBadPropertySizeError;
        Table t;
        return table_valide(*(const CFTypeRef *)src, t) ? changer_table(t, 0) : kAudioHardwareIllegalOperationError;
    }
    if (id == ID_CARTE && a->mSelector == PROP_EFFETS) {
        if (taille != sizeof(CFTypeRef)) return kAudioHardwareBadPropertySizeError;
        Effets e;
        return effets_valides(*(const CFTypeRef *)src, e) ? changer_effets(e) : kAudioHardwareIllegalOperationError;
    }
    if (id == ID_CARTE)
        return taille == sizeof(Float64) ? demander_frequence(*(const Float64 *)src) : kAudioHardwareBadPropertySizeError;
    if (a->mSelector == kAudioStreamPropertyIsActive) {
        if (taille != sizeof(UInt32)) return kAudioHardwareBadPropertySizeError;
        uint32_t bit = id == ID_ENTREE ? 1 : 2;
        uint32_t avant = *(const UInt32 *)src ? atomic_fetch_or(&g_flux_actifs, bit) : atomic_fetch_and(&g_flux_actifs, ~bit);
        if (!!(avant & bit) != !!*(const UInt32 *)src) prevenir(id, kAudioStreamPropertyIsActive);
        return 0;
    }
    if (taille != sizeof(AudioStreamBasicDescription)) return kAudioHardwareBadPropertySizeError;
    const AudioStreamBasicDescription *f = src;
    AudioStreamBasicDescription n = format(f->mSampleRate);
    if (memcmp(&n, f, offsetof(AudioStreamBasicDescription, mReserved))) return kAudioDeviceUnsupportedFormatError;
    return demander_frequence(f->mSampleRate);
}

// ---------------------------------------------------------------- Entrées / sorties

// Referme puis rouvre la session USB, quand la carte refuse de démarrer. Sous g_verrou, sans client.
static Moteur *rouvrir(void)
{
    io_service_t carte = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(g_registre));
    if (!carte) return NULL;                  // débranchée : depart() s'en occupe
    Moteur *vieux = atomic_exchange(&g_moteur, NULL), *m = NULL;
    moteur_fermer(vieux);
    kern_return_t r = 0;
    for (int i = 0; i < 10 && !m; i++) {
        if (i) usleep(50000);
        m = moteur_ouvrir(carte, &r);
    }
    if (m) { appliquer_table(m); atomic_store(&g_moteur, m); IOObjectRelease(carte); return m; }
    os_log_error(journal(), "reouverture impossible : 0x%x", r);
    atomic_store(&g_present, false);          // retirée de la liste, puis nouvel essai en tâche de fond
    dispatch_async(g_file, ^{ prevenir_liste(); brancher(carte, 0); });
    return NULL;
}

static OSStatus P_Demarrer(AudioServerPlugInDriverRef p, AudioObjectID id, UInt32 client)
{
    (void)p; (void)client;
    if (id != ID_CARTE) return kAudioHardwareBadObjectError;
    OSStatus r = 0;
    pthread_mutex_lock(&g_verrou);
    Moteur *m = atomic_load(&g_moteur);
    if (!m || !atomic_load(&g_present)) r = kAudioHardwareNotRunningError;
    else {
        if (g_demarre && !moteur_vivant(m)) { moteur_arreter(m); g_demarre = false; }
        if (!g_demarre) {
            kern_return_t k = moteur_demarrer(m, atomic_load(&g_hz), FTU_FILE_DEFAUT);
            if (k) {
                os_log_error(journal(), "demarrage impossible : 0x%x (%{public}s), reouverture", k, moteur_etape(m));
                m = g_clients == 0 ? rouvrir() : NULL;   // jamais sous les pieds d'un client qui lit
                if (m) k = moteur_demarrer(m, atomic_load(&g_hz), FTU_FILE_DEFAUT);
                if (m && k) os_log_error(journal(), "toujours bloque : 0x%x (%{public}s)", k, moteur_etape(m));
                if (m && !k) os_log(journal(), "carte repartie apres reouverture");
            }
            if (k) r = kAudioHardwareUnspecifiedError;
            else g_demarre = true;
        }
        if (!r) g_clients++;
    }
    pthread_mutex_unlock(&g_verrou);
    return r;
}

static OSStatus P_Arreter(AudioServerPlugInDriverRef p, AudioObjectID id, UInt32 client)
{
    (void)p; (void)client;
    if (id != ID_CARTE) return kAudioHardwareBadObjectError;
    pthread_mutex_lock(&g_verrou);
    if (g_clients > 0 && --g_clients == 0) {
        Moteur *m = atomic_load(&g_moteur);
        if (m) moteur_arreter(m);
        if (m && g_demarre) bilan(m);
        g_demarre = false;
    }
    pthread_mutex_unlock(&g_verrou);
    return 0;
}

static OSStatus P_Repere(AudioServerPlugInDriverRef p, AudioObjectID id, UInt32 client,
                         Float64 *trame, UInt64 *hote, UInt64 *serie)
{
    (void)p; (void)client;
    if (id != ID_CARTE) return kAudioHardwareBadObjectError;
    Moteur *m = atomic_load(&g_moteur);
    if (!m) return kAudioHardwareNotRunningError;
    moteur_repere(m, trame, hote, serie);
    return 0;
}

static OSStatus P_Operations(AudioServerPlugInDriverRef p, AudioObjectID id, UInt32 client, UInt32 op,
                             Boolean *oui, Boolean *surplace)
{
    (void)p; (void)client;
    if (id != ID_CARTE) return kAudioHardwareBadObjectError;
    if (oui) *oui = op == kAudioServerPlugInIOOperationReadInput || op == kAudioServerPlugInIOOperationWriteMix;
    if (surplace) *surplace = true;
    return 0;
}

static OSStatus P_Cycle(AudioServerPlugInDriverRef p, AudioObjectID id, UInt32 client, UInt32 op, UInt32 n,
                        const AudioServerPlugInIOCycleInfo *c)
{
    (void)p; (void)client; (void)op; (void)n; (void)c;
    return id == ID_CARTE ? 0 : kAudioHardwareBadObjectError;
}

static OSStatus P_Echanger(AudioServerPlugInDriverRef p, AudioObjectID id, AudioObjectID flux, UInt32 client, UInt32 op,
                           UInt32 n, const AudioServerPlugInIOCycleInfo *c, void *tampon, void *second)
{
    (void)p; (void)flux; (void)client; (void)second;
    if (id != ID_CARTE) return kAudioHardwareBadObjectError;
    Moteur *m = atomic_load(&g_moteur);
    if (!m || !tampon) return 0;
    if (op == kAudioServerPlugInIOOperationReadInput) moteur_lire(m, (int64_t)c->mInputTime.mSampleTime, n, tampon);
    else if (op == kAudioServerPlugInIOOperationWriteMix) moteur_ecrire(m, (int64_t)c->mOutputTime.mSampleTime, n, tampon);
    return 0;
}

// ---------------------------------------------------------------- Cycle de vie du greffon

static OSStatus P_Initialiser(AudioServerPlugInDriverRef p, AudioServerPlugInHostRef hote)
{
    (void)p;
    g_hote = hote;
    CFPropertyListRef v = NULL;
    if (!hote->CopyFromStorage(hote, CLE_FREQUENCE, &v) && v) {
        int hz = 0;
        if (CFGetTypeID(v) == CFNumberGetTypeID() && CFNumberGetValue(v, kCFNumberIntType, &hz)
            && moteur_frequence_valide(hz)) atomic_store(&g_hz, (uint32_t)hz);
        CFRelease(v);
    }
    v = NULL;
    for (int s = 0; s < FTU_VOIES; s++)
        for (int e = 0; e < FTU_SOURCES; e++) g_table[s][e] = e == FTU_VOIES + s ? 0 : FTU_INTACT;
    Table t;
    bool gardee = !hote->CopyFromStorage(hote, CLE_TABLE, &v) && table_valide(v, t);
    if (gardee) memcpy(g_table, t, sizeof(Table));
    if (v) CFRelease(v);
    v = NULL;
    if (!gardee && !hote->CopyFromStorage(hote, CLE_ECOUTE, &v) && ecoute_nommee(v) >= 0) regler_entrees(ecoute_nommee(v));
    if (v) CFRelease(v);
    v = NULL;
    Effets e;
    bool connus = !hote->CopyFromStorage(hote, CLE_EFFETS, &v) && effets_valides(v, e);
    for (int i = 0; i < FTU_EFFETS; i++) g_effets[i] = connus ? e[i] : FTU_NEUTRE;
    if (v) CFRelease(v);
    g_file = dispatch_queue_create("fr.sebus.fasttrackultra.usb", DISPATCH_QUEUE_SERIAL);
    dispatch_async(g_file, ^{ surveiller(); });
    return 0;
}

static OSStatus P_Changer(AudioServerPlugInDriverRef p, AudioObjectID id, UInt64 action, void *info)
{
    (void)p; (void)info;
    if (id != ID_CARTE) return kAudioHardwareBadObjectError;
    if (!moteur_frequence_valide((double)action)) return kAudioHardwareIllegalOperationError;
    pthread_mutex_lock(&g_verrou);
    atomic_store(&g_hz, (uint32_t)action);
    Moteur *m = atomic_load(&g_moteur);
    if (g_demarre && m) {                     // l'hôte arrête d'ordinaire tout avant d'appeler
        moteur_arreter(m);
        g_demarre = moteur_demarrer(m, (uint32_t)action, FTU_FILE_DEFAUT) == 0;
    }
    pthread_mutex_unlock(&g_verrou);
    int hz = (int)action;
    CFNumberRef n = CFNumberCreate(NULL, kCFNumberIntType, &hz);
    g_hote->WriteToStorage(g_hote, CLE_FREQUENCE, n);
    CFRelease(n);
    return 0;
}

static OSStatus P_Abandonner(AudioServerPlugInDriverRef p, AudioObjectID id, UInt64 action, void *info)
{ (void)p; (void)id; (void)action; (void)info; return 0; }
static OSStatus P_Creer(AudioServerPlugInDriverRef p, CFDictionaryRef d, const AudioServerPlugInClientInfo *c, AudioObjectID *id)
{ (void)p; (void)d; (void)c; (void)id; return kAudioHardwareUnsupportedOperationError; }
static OSStatus P_Detruire(AudioServerPlugInDriverRef p, AudioObjectID id)
{ (void)p; (void)id; return kAudioHardwareUnsupportedOperationError; }
static OSStatus P_Client(AudioServerPlugInDriverRef p, AudioObjectID id, const AudioServerPlugInClientInfo *c)
{ (void)p; (void)c; return id == ID_CARTE ? 0 : kAudioHardwareBadObjectError; }

static ULONG P_Retenir(void *p) { (void)p; return atomic_fetch_add(&g_refs, 1) + 1; }
static ULONG P_Relacher(void *p) { (void)p; return atomic_fetch_sub(&g_refs, 1) - 1; }
static HRESULT P_Interface(void *p, REFIID iid, LPVOID *out)
{
    if (!out) return E_POINTER;
    CFUUIDRef u = CFUUIDCreateFromUUIDBytes(NULL, iid);
    bool ok = CFEqual(u, IUnknownUUID) || CFEqual(u, kAudioServerPlugInDriverInterfaceUUID);
    CFRelease(u);
    *out = ok ? p : NULL;
    if (!ok) return E_NOINTERFACE;
    P_Retenir(p);
    return 0;
}

static AudioServerPlugInDriverInterface g_interface = {
    NULL, P_Interface, P_Retenir, P_Relacher, P_Initialiser, P_Creer, P_Detruire, P_Client, P_Client,
    P_Changer, P_Abandonner, P_Existe, P_Modifiable, P_Taille, P_Lire, P_Ecrire, P_Demarrer, P_Arreter,
    P_Repere, P_Operations, P_Cycle, P_Echanger, P_Cycle };
static AudioServerPlugInDriverInterface *g_pilote = &g_interface;

__attribute__((visibility("default")))
void *FTU_Fabrique(CFAllocatorRef a, CFUUIDRef type)
{
    (void)a;
    return CFEqual(type, kAudioServerPlugInTypeUUID) ? &g_pilote : NULL;
}
