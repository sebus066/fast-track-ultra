// Démarre et arrête la carte très vite, à travers macOS, sans émettre de son.
// Vérifie qu'elle repart à chaque fois et que l'entrée avance bien.
#include <CoreAudio/CoreAudio.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
static _Atomic long tours;
static OSStatus io(AudioObjectID d, const AudioTimeStamp *n, const AudioBufferList *e, const AudioTimeStamp *te,
                   AudioBufferList *s, const AudioTimeStamp *ts, void *c)
{
    (void)d; (void)n; (void)e; (void)te; (void)ts; (void)c;
    for (UInt32 i = 0; i < s->mNumberBuffers; i++) memset(s->mBuffers[i].mData, 0, s->mBuffers[i].mDataByteSize);
    atomic_fetch_add(&tours, 1); return 0;
}
int main(int argc, char **argv)
{
    int nb = argc > 1 ? atoi(argv[1]) : 60, fautes = 0;
    CFStringRef uid = CFSTR("fr.sebus.fasttrackultra:0763:2080"); AudioObjectID d = 0; UInt32 t = sizeof d;
    AudioObjectPropertyAddress a = { kAudioHardwarePropertyTranslateUIDToDevice, kAudioObjectPropertyScopeGlobal, 0 };
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &a, sizeof uid, &uid, &t, &d) || !d) { puts("carte absente"); return 1; }
    AudioDeviceIOProcID p; if (AudioDeviceCreateIOProcID(d, io, NULL, &p)) return 1;
    const int attente[] = { 0, 2, 20, 150 }, marche[] = { 60, 5, 150, 0 };
    for (int i = 0; i < nb; i++) {
        long avant = atomic_load(&tours);
        OSStatus r = AudioDeviceStart(d, p);
        usleep(marche[(i / 4) % 4] * 1000 + (i % 10 == 9 ? 300000 : 0));
        bool avance = i % 10 != 9 || atomic_load(&tours) > avant;
        AudioDeviceStop(d, p);
        if (r || !avance) { fautes++; printf("tour %d : erreur %d%s\n", i, r, avance ? "" : ", rien ne bouge"); if (fautes > 5) break; }
        usleep(attente[i % 4] * 1000);
    }
    AudioDeviceDestroyIOProcID(d, p);
    printf("%d demarrages, %d faute(s)\n", nb, fautes); return fautes != 0;
}
