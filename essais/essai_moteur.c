// Fait tourner le moteur en n'envoyant QUE du silence, et affiche ses mesures.
// essai_moteur [fréquence] [secondes] [file en ms]
#include "../src/moteur.h"
#include <IOKit/usb/IOUSBLib.h>
#include <CoreFoundation/CoreFoundation.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

int main(int argc, char **argv)
{
    uint32_t hz = argc > 1 ? atoi(argv[1]) : 48000;
    int duree = argc > 2 ? atoi(argv[2]) : 10, file = argc > 3 ? atoi(argv[3]) : FTU_FILE_DEFAUT;
    CFMutableDictionaryRef d = IOServiceMatching("IOUSBHostDevice");
    int v = FTU_VENDEUR, p = FTU_PRODUIT;
    CFNumberRef nv = CFNumberCreate(0, kCFNumberIntType, &v), np = CFNumberCreate(0, kCFNumberIntType, &p);
    CFDictionarySetValue(d, CFSTR("idVendor"), nv); CFDictionarySetValue(d, CFSTR("idProduct"), np);
    io_service_t s = IOServiceGetMatchingService(kIOMainPortDefault, d);
    if (!s) { puts("carte absente"); return 1; }
    kern_return_t r;
    Moteur *m = moteur_ouvrir(s, &r);
    if (!m) { printf("ouverture : 0x%x\n", r); return 1; }
    r = moteur_demarrer(m, hz, file);
    if (r) { printf("demarrage : 0x%x\n", r); moteur_fermer(m); return 1; }
    sleep(duree);
    MoteurEtat e; moteur_etat(m, &e);
    static float b[4096 * FTU_VOIES];
    moteur_lire(m, (int64_t)e.trames_entree - 4096, 4096, b);
    printf("%u Hz file %d ms : recu %llu, reel %.2f Hz, perdus %llu, reprises %llu, retard max %.0f us, gigue max %.0f us, vivant %d\n",
        hz, file, e.trames_entree, e.frequence, e.paquets_perdus, e.reprises, e.retard_max_us, e.gigue_max_us, moteur_vivant(m));
    printf("  niveau des entrees (dBFS) :");
    for (int c = 0; c < FTU_VOIES; c++) {
        double q = 0; for (int k = 0; k < 4096; k++) q += b[k*FTU_VOIES+c] * (double)b[k*FTU_VOIES+c];
        printf(" %.0f", 10 * log10(q / 4096 + 1e-20));
    }
    puts("");
    moteur_fermer(m);
    return 0;
}
