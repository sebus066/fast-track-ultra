// Charge le pilote hors de Core Audio, joue le rôle de l'hôte et vérifie ses réponses.
// N'envoie que du silence. essai_pilote [secondes par réglage]
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static AudioServerPlugInDriverRef P;
static volatile UInt64 demande;
static int echecs;
#define VERIF(c, ...) do { if (!(c)) { echecs++; printf("  ECHEC : " __VA_ARGS__); puts(""); } } while (0)

static OSStatus h_change(AudioServerPlugInHostRef h, AudioObjectID i, UInt32 n, const AudioObjectPropertyAddress *a) { return 0; }
static OSStatus h_lire(AudioServerPlugInHostRef h, CFStringRef k, CFPropertyListRef *v) { *v = NULL; return 0; }
static OSStatus h_ecrire(AudioServerPlugInHostRef h, CFStringRef k, CFPropertyListRef v) { return 0; }
static OSStatus h_suppr(AudioServerPlugInHostRef h, CFStringRef k) { return 0; }
static OSStatus h_config(AudioServerPlugInHostRef h, AudioObjectID i, UInt64 a, void *x) { demande = a; return 0; }
static AudioServerPlugInHostInterface HOTE = { h_change, h_lire, h_ecrire, h_suppr, h_config };

static OSStatus lire(AudioObjectID id, UInt32 s, UInt32 portee, UInt32 el, UInt32 place, void *d, UInt32 *n)
{
    AudioObjectPropertyAddress a = { s, portee, el };
    return (*P)->GetPropertyData(P, id, 0, &a, 0, NULL, place, n, d);
}
static UInt32 u32(AudioObjectID id, UInt32 s, UInt32 portee)
{ UInt32 v = 0, n; VERIF(!lire(id, s, portee, 0, 4, &v, &n), "lecture %x", s); return v; }

static UInt32 tampon; static double hz; static int secondes; static double pire;
static void *cycle(void *x)
{
    mach_timebase_info_data_t tb; mach_timebase_info(&tb);
    double tic = 1e9 * tb.denom / tb.numer;
    thread_time_constraint_policy_data_t pol = { tampon / hz * tic, 0.1e-3 * tic, 0.5e-3 * tic, 1 };
    thread_policy_set(mach_thread_self(), THREAD_TIME_CONSTRAINT_POLICY, (thread_policy_t)&pol, THREAD_TIME_CONSTRAINT_POLICY_COUNT);
    UInt32 me = u32(2, kAudioDevicePropertySafetyOffset, kAudioObjectPropertyScopeInput);
    UInt32 ms = u32(2, kAudioDevicePropertySafetyOffset, kAudioObjectPropertyScopeOutput);
    float *b = calloc(tampon * 8, 4);
    Float64 t0; UInt64 h0, g0; (*P)->GetZeroTimeStamp(P, 2, 1, &t0, &h0, &g0);
    double pas = tic / hz; Float64 tp = t0; UInt64 hp = h0;
    double s = ceil((t0 + (mach_absolute_time() - h0) / pas + 512) / tampon) * tampon, fin = s + secondes * hz;
    for (; s < fin; s += tampon) {
        mach_wait_until(hp + (UInt64)((s - tp) * pas));
        AudioServerPlugInIOCycleInfo c = { 0 };
        c.mInputTime.mSampleTime = s - me - tampon; c.mOutputTime.mSampleTime = s + ms;
        (*P)->DoIOOperation(P, 2, 3, 1, kAudioServerPlugInIOOperationReadInput, tampon, &c, b, NULL);
        memset(b, 0, tampon * 32);
        (*P)->DoIOOperation(P, 2, 4, 1, kAudioServerPlugInIOOperationWriteMix, tampon, &c, b, NULL);
        Float64 t; UInt64 h, g; (*P)->GetZeroTimeStamp(P, 2, 1, &t, &h, &g);
        VERIF(g == g0, "rupture de l'horloge");
        g0 = g;
        if (t != tp) {
            double e = fabs((h - hp) - (t - tp) * pas) / tic * 1e6;
            if (e > pire) pire = e;
            VERIF(t - tp == 16384, "repere de %f trames", t - tp);
            pas = (h - hp) / (t - tp); tp = t; hp = h;
        }
    }
    free(b); return NULL;
}

int main(int argc, char **argv)
{
    secondes = argc > 1 ? atoi(argv[1]) : 4;
    void *l = dlopen("build/FastTrackUltra.driver/Contents/MacOS/FastTrackUltra", RTLD_NOW);
    if (!l) { puts(dlerror()); return 1; }
    void *(*f)(CFAllocatorRef, CFUUIDRef) = dlsym(l, "FTU_Fabrique");
    P = f(NULL, kAudioServerPlugInTypeUUID);
    VERIF(!f(NULL, IUnknownUUID), "fabrique trop permissive");
    LPVOID q; VERIF(!(*P)->QueryInterface(P, CFUUIDGetUUIDBytes(kAudioServerPlugInDriverInterfaceUUID), &q) && q == P, "QueryInterface");
    (*P)->Initialize(P, &HOTE);
    UInt32 ids[4], n = 0;
    for (int i = 0; i < 40 && !n; i++) { usleep(100000); lire(1, kAudioPlugInPropertyDeviceList, 0, 0, 16, ids, &n); }
    VERIF(n == 4 && ids[0] == 2, "carte absente"); if (!n) return 1;

    // Toute propriété annoncée doit donner une taille et un contenu cohérents
    UInt32 sel[] = { 'bcls','clas','stdv','lnam','lmak','ownd','dev#','rsrc','uid ','muid','tran','akin','clkd','livn','goin',
        'dflt','sflt','ltnc','stm#','ctrl','saft','nsrt','nsr#','hidn','ring','cstb','clok','dch2','srnd','cust','ftuE',
        'sact','sdir','term','schn','sfmt','sfma','pft ','pfta','lchn' };
    UInt32 por[] = { kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyScopeInput, kAudioObjectPropertyScopeOutput };
    int lues = 0;
    for (UInt32 id = 1; id <= 4; id++) for (int i = 0; i < (int)(sizeof sel / 4); i++) for (int p = 0; p < 3; p++) for (UInt32 e = 0; e < 9; e += 8) {
        AudioObjectPropertyAddress a = { sel[i], por[p], e };
        if (!(*P)->HasProperty(P, id, 0, &a)) continue;
        UInt32 t = 0, w = 0; char d[2048]; Boolean m;
        VERIF(!(*P)->GetPropertyDataSize(P, id, 0, &a, 0, NULL, &t), "taille %u/%x", id, sel[i]);
        VERIF(!(*P)->IsPropertySettable(P, id, 0, &a, &m), "modifiable %u/%x", id, sel[i]);
        if (t) VERIF(!(*P)->GetPropertyData(P, id, 0, &a, 0, NULL, t, &w, d) && w == t, "contenu %u/%x", id, sel[i]);
        lues++;
    }
    printf("%d proprietes coherentes\n", lues);

    struct { double hz; UInt32 b; } cas[] = { {48000,64},{48000,512},{44100,64},{88200,128},{96000,64} };
    for (int i = 0; i < 5; i++) {
        AudioObjectPropertyAddress a = { kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, 0 };
        demande = 0;
        VERIF(!(*P)->SetPropertyData(P, 2, 0, &a, 0, NULL, 8, &cas[i].hz), "frequence");
        usleep(100000);
        if (demande) (*P)->PerformDeviceConfigurationChange(P, 2, demande, NULL);
        Float64 lu; UInt32 w; lire(2, a.mSelector, a.mScope, 0, 8, &lu, &w); VERIF(lu == cas[i].hz, "frequence lue %f", lu);
        hz = cas[i].hz; tampon = cas[i].b; pire = 0;
        UInt64 t0 = mach_absolute_time();
        OSStatus r = (*P)->StartIO(P, 2, 1);
        VERIF(!r, "demarrage %d", (int)r); if (r) continue;
        double dem = (mach_absolute_time() - t0) / 24000.0;
        pthread_t th; pthread_create(&th, NULL, cycle, NULL); pthread_join(th, NULL);
        CFStringRef s; lire(2, 'ftuE', kAudioObjectPropertyScopeGlobal, 0, 8, &s, &w);
        char txt[512]; CFStringGetCString(s, txt, 512, kCFStringEncodingUTF8); CFRelease(s);
        VERIF(strstr(txt, "perdus=0 reprises=0 tardives=0 vides=0"), "pertes");
        printf("%.0f Hz / %u trames, demarre en %.0f ms, ecart max entre reperes %.0f us\n  %s\n", hz, tampon, dem, pire, txt);
        (*P)->StopIO(P, 2, 1);
    }
    Float64 faux = 12345; AudioObjectPropertyAddress a = { kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal, 0 };
    VERIF((*P)->SetPropertyData(P, 2, 0, &a, 0, NULL, 8, &faux), "frequence impossible acceptee");
    printf(echecs ? "%d ECHEC(S)\n" : "TOUT EST BON\n", echecs);
    return echecs != 0;
}
