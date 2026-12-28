// Vérifie les réglages que le pilote offre à macOS, avec un faux hôte et sans carte.
#include "../src/pilote.c"
#include <stdio.h>

static CFTypeRef g_garde; static CFStringRef g_ancienne; static int g_ecrits, g_fautes;
static OSStatus h_change(AudioServerPlugInHostRef h, AudioObjectID i, UInt32 n, const AudioObjectPropertyAddress *a)
{ (void)h; (void)i; (void)n; (void)a; return 0; }
static OSStatus h_lit(AudioServerPlugInHostRef h, CFStringRef k, CFPropertyListRef *v)
{
    (void)h;
    CFTypeRef x = CFEqual(k, CLE_TABLE) ? g_garde : CFEqual(k, CLE_ECOUTE) ? g_ancienne : NULL;
    *v = x ? CFRetain(x) : NULL; return 0;
}
static OSStatus h_ecrit(AudioServerPlugInHostRef h, CFStringRef k, CFPropertyListRef v)
{ (void)h; if (CFEqual(k, CLE_TABLE)) { g_garde = CFRetain(v); g_ecrits++; } return 0; }

static void verifier(const char *quoi, bool ok) { printf("  %s  %s\n", ok ? "ok   " : "FAUTE", quoi); if (!ok) g_fautes++; }
static CFTypeRef lis(AudioObjectPropertySelector p)
{
    AudioObjectPropertyAddress a = { p, kAudioObjectPropertyScopeGlobal, 0 }; CFTypeRef v = NULL; UInt32 n = 0;
    return P_Lire(NULL, ID_CARTE, 0, &a, 0, NULL, sizeof v, &n, &v) ? NULL : v;
}
static OSStatus ecris(AudioObjectPropertySelector p, CFTypeRef v)
{
    AudioObjectPropertyAddress a = { p, kAudioObjectPropertyScopeGlobal, 0 };
    return P_Ecrire(NULL, ID_CARTE, 0, &a, 0, NULL, sizeof v, &v);
}
static bool ecoute_est(CFStringRef n) { CFTypeRef v = lis(PROP_ECOUTE); bool b = v && CFEqual(v, n); if (v) CFRelease(v); return b; }

int main(void)
{
    AudioServerPlugInHostInterface h = { .PropertiesChanged = h_change, .CopyFromStorage = h_lit, .WriteToStorage = h_ecrit };
    puts("Reglages vus par macOS");
    P_Initialiser(NULL, &h);
    verifier("au premier lancement, les entrees sont laissees a la carte", ecoute_est(CFSTR("carte")) && g_table[0][8] == 0);
    g_ancienne = CFSTR("centre"); P_Initialiser(NULL, &h);
    verifier("le reglage de la 0.1.3 est repris", ecoute_est(CFSTR("centre")));

    Table t; memcpy(t, g_table, sizeof t); t[2][5] = -1280;
    CFDataRef d = CFDataCreate(NULL, (UInt8 *)t, sizeof t);
    for (int i = 0; i < 20; i++) ecris(PROP_TABLE, d);
    CFTypeRef lu = lis(PROP_TABLE);
    verifier("la table ecrite est relue a l'identique", lu && CFEqual(lu, d) && ecoute_est(CFSTR("personnelle")));
    usleep(800000);
    verifier("vingt gestes, un seul enregistrement", g_ecrits == 1 && CFEqual(g_garde, d));
    verifier("l'ecoute coupee ne touche pas au son du Mac", !ecris(PROP_ECOUTE, CFSTR("coupee")) && ecoute_est(CFSTR("coupee"))
             && g_table[2][5] == FTU_COUPE && g_table[3][11] == 0);
    P_Initialiser(NULL, &h);
    verifier("la table enregistree revient au redemarrage", g_table[2][5] == -1280);

    t[0][0] = 300;
    CFDataRef faux = CFDataCreate(NULL, (UInt8 *)t, sizeof t), court = CFDataCreate(NULL, (UInt8 *)t, 10);
    verifier("les reglages faux sont refuses", ecris(PROP_TABLE, faux) && ecris(PROP_TABLE, court) && ecris(PROP_TABLE, CFSTR("x"))
             && ecris(PROP_ECOUTE, CFSTR("x")) && ecris(PROP_ECOUTE, d) && g_table[2][5] == -1280);
    CFTypeRef n = lis(PROP_NIVEAUX);
    verifier("les niveaux se lisent meme sans carte", n && CFDataGetLength(n) == 64);
    printf("%d faute(s)\n", g_fautes);
    return g_fautes != 0;
}
