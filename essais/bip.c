// Joue des bips doux directement sur la carte, quelle que soit la sortie choisie dans macOS :
// un bip à gauche (sortie 1), puis deux bips à droite (sortie 2), pendant 12 s.
// bip [niveau en dBFS, -30 par défaut, -12 au plus ; « muet » pour un essai silencieux]
#include <AudioToolbox/AudioToolbox.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static double gain; static UInt64 pos;
static void remplir(void *x, AudioQueueRef q, AudioQueueBufferRef b)
{
    (void)x;
    float *f = b->mAudioData; UInt32 n = b->mAudioDataBytesCapacity / 8;
    for (UInt32 i = 0; i < n; i++, pos++) {
        double t = fmod(pos / 48000.0, 3.0), g = 0, d = 0;
        #define NOTE(a) (t > (a) && t < (a) + 0.35 ? pow(sin(M_PI * (t - (a)) / 0.35), 2) : 0)
        g = NOTE(0.2); d = NOTE(1.4) + NOTE(2.0);
        double s = gain * sin(2 * M_PI * 440 * pos / 48000.0);
        f[2 * i] = (float)(s * g); f[2 * i + 1] = (float)(s * d);
    }
    b->mAudioDataByteSize = n * 8;
    AudioQueueEnqueueBuffer(q, b, 0, NULL);
}
int main(int argc, char **argv)
{
    double db = argc > 1 && strcmp(argv[1], "muet") ? atof(argv[1]) : -30;
    if (db > -12) db = -12;
    gain = argc > 1 && !strcmp(argv[1], "muet") ? 0 : pow(10, db / 20);
    AudioStreamBasicDescription f = { 48000, kAudioFormatLinearPCM,
        kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 8, 1, 8, 2, 32, 0 };
    AudioQueueRef q; CFStringRef uid = CFSTR("fr.sebus.fasttrackultra:0763:2080");
    OSStatus r = AudioQueueNewOutput(&f, remplir, NULL, NULL, NULL, 0, &q);
    if (!r) r = AudioQueueSetProperty(q, kAudioQueueProperty_CurrentDevice, &uid, sizeof uid);
    for (int i = 0; !r && i < 3; i++) {
        AudioQueueBufferRef b;
        if (!(r = AudioQueueAllocateBuffer(q, 4800 * 8, &b))) remplir(NULL, q, b);
    }
    if (!r) r = AudioQueueStart(q, NULL);
    if (r) { printf("La carte ne répond pas (%d)\n", (int)r); return 1; }
    puts("Bips en cours : un à gauche, deux à droite.");
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 12, false);
    AudioQueueDispose(q, true);
    puts("Fini.");
    return 0;
}
