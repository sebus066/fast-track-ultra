// Affiche le niveau de crête de chaque entrée de la carte, seconde par seconde.
// N'enregistre rien et n'émet aucun son. niveau [secondes]
#include <AudioToolbox/AudioToolbox.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static float crete[8], max[8]; static UInt64 trames;
static void recevoir(void *x, AudioQueueRef q, AudioQueueBufferRef b, const AudioTimeStamp *t,
                     UInt32 n, const AudioStreamPacketDescription *d)
{
    (void)x; (void)t; (void)n; (void)d;
    const float *f = b->mAudioData;
    for (UInt32 i = 0; i < b->mAudioDataByteSize / 4; i++) {
        float a = fabsf(f[i]);
        if (a > crete[i % 8]) crete[i % 8] = a;
        if (a > max[i % 8]) max[i % 8] = a;
    }
    trames += b->mAudioDataByteSize / 32;
    AudioQueueEnqueueBuffer(q, b, 0, NULL);
}
static void afficher(const char *t, float *c)
{
    printf("%s", t);
    for (int v = 0; v < 8; v++) {
        if (c[v] > 0) printf(" %5.0f", 20 * log10(c[v])); else printf("  zero");
    }
    puts(""); fflush(stdout);
}
int main(int argc, char **argv)
{
    int s = argc > 1 ? atoi(argv[1]) : 20;
    AudioStreamBasicDescription f = { 48000, kAudioFormatLinearPCM,
        kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 32, 1, 32, 8, 32, 0 };
    AudioQueueRef q; CFStringRef uid = CFSTR("fr.sebus.fasttrackultra:0763:2080");
    OSStatus r = AudioQueueNewInput(&f, recevoir, NULL, NULL, NULL, 0, &q);
    if (!r) r = AudioQueueSetProperty(q, kAudioQueueProperty_CurrentDevice, &uid, sizeof uid);
    for (int i = 0; !r && i < 4; i++) {
        AudioQueueBufferRef b;
        if (!(r = AudioQueueAllocateBuffer(q, 4800 * 32, &b))) r = AudioQueueEnqueueBuffer(q, b, 0, NULL);
    }
    if (!r) r = AudioQueueStart(q, NULL);
    if (r) { printf("La carte ne répond pas (%d)\n", (int)r); return 1; }
    puts("dBFS     1     2     3     4     5     6   SP-G  SP-D   (0 = maximum)");
    for (int i = 0; i < s; i++) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1, false);
        char t[8]; snprintf(t, sizeof t, "%2d s", i + 1);
        afficher(t, crete);
        for (int v = 0; v < 8; v++) crete[v] = 0;
    }
    AudioQueueDispose(q, true);
    afficher("max ", max);
    if (!trames) puts("Aucune donnée reçue.");
    else if (max[0] == 0 && max[1] == 0) puts("Silence parfait : l'accès au micro est sans doute refusé à cette application.");
    return 0;
}
