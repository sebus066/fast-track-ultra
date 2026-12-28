// Lit ou règle l'écoute directe : ecoute [centre|coupee|carte]
#include <CoreAudio/CoreAudio.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>

int main(int argc, char **argv)
{
    AudioObjectPropertyAddress a = { kAudioHardwarePropertyTranslateUIDToDevice, kAudioObjectPropertyScopeGlobal, 0 };
    CFStringRef uid = CFSTR("fr.sebus.fasttrackultra:0763:2080");
    AudioObjectID id = 0; UInt32 n = sizeof id;
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, sizeof uid, &uid, &n, &id) || !id) {
        puts("Carte absente : la brancher et verifier son voyant bleu."); return 1;
    }
    a.mSelector = 'ftuD';
    if (!AudioObjectHasProperty(id, &a)) { puts("Pilote trop ancien : lancer d'abord make installer."); return 1; }
    if (argc > 1) {
        CFStringRef v = CFStringCreateWithCString(NULL, argv[1], kCFStringEncodingUTF8);
        OSStatus r = AudioObjectSetPropertyData(id, &a, 0, NULL, sizeof v, &v);
        CFRelease(v);
        if (r) { printf("Reglage refuse (%d)\n", (int)r); return 1; }
    }
    CFStringRef v = NULL; n = sizeof v;
    if (AudioObjectGetPropertyData(id, &a, 0, NULL, &n, &v) || !v) { puts("Lecture impossible"); return 1; }
    char t[32] = ""; CFStringGetCString(v, t, sizeof t, kCFStringEncodingUTF8); CFRelease(v);
    printf("Ecoute directe : %s\n", t);
    return 0;
}
