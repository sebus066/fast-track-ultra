// Affiche l'état du pilote installé et la sortie choisie dans macOS. Lecture seule.
#include <CoreAudio/CoreAudio.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#include <unistd.h>

static OSStatus lire(AudioObjectID id, UInt32 s, UInt32 portee, UInt32 n, void *d)
{
    AudioObjectPropertyAddress a = { s, portee, 0 };
    return AudioObjectGetPropertyData(id, &a, 0, NULL, &n, d);
}
static void texte(const char *t, AudioObjectID id, UInt32 s)
{
    CFStringRef c = NULL; char b[600] = "?";
    OSStatus r = lire(id, s, kAudioObjectPropertyScopeGlobal, sizeof c, &c);
    if (!r && c) { CFStringGetCString(c, b, sizeof b, kCFStringEncodingUTF8); CFRelease(c); }
    printf("%s : %s (%d)\n", t, b, (int)r);
}
int main(void)
{
    AudioObjectID sortie = 0, carte = 0;
    lire(kAudioObjectSystemObject, kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, 4, &sortie);
    texte("sortie choisie", sortie, kAudioObjectPropertyName);
    CFStringRef uid = CFSTR("fr.sebus.fasttrackultra:0763:2080");
    AudioObjectPropertyAddress a = { kAudioHardwarePropertyTranslateUIDToDevice, kAudioObjectPropertyScopeGlobal, 0 };
    UInt32 n = 4;
    AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, sizeof uid, &uid, &n, &carte);
    if (!carte) { puts("pilote absent"); return 1; }
    for (int i = 0; i < 2; i++) {
        UInt32 marche = 0, tampon = 0;
        lire(carte, kAudioDevicePropertyDeviceIsRunningSomewhere, kAudioObjectPropertyScopeGlobal, 4, &marche);
        lire(carte, kAudioDevicePropertyBufferFrameSize, kAudioObjectPropertyScopeGlobal, 4, &tampon);
        printf("utilisee par une appli : %u, tampon %u\n", marche, tampon);
        texte("pilote", carte, 'ftuE');
        if (!i) sleep(1);
    }
    return 0;
}
