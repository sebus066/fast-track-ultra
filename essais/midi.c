// Liste les ports MIDI et compte ce qui arrive sur chaque entrée. N'envoie rien.
// midi [secondes]
#include <CoreMIDI/CoreMIDI.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int notes[64], autres[64];
static void recevoir(const MIDIPacketList *l, void *x, void *src)
{
    (void)x; int i = (int)(intptr_t)src;
    const MIDIPacket *p = &l->packet[0];
    for (UInt32 k = 0; k < l->numPackets; k++, p = MIDIPacketNext(p)) {
        if (!p->length || p->data[0] >= 0xF8) continue;      // horloge et « active sensing »
        if ((p->data[0] & 0xF0) == 0x90) notes[i]++; else autres[i]++;
    }
}
static void nom(MIDIObjectRef o, char *b, size_t n)
{
    CFStringRef s = NULL; strcpy(b, "?");
    if (!MIDIObjectGetStringProperty(o, kMIDIPropertyDisplayName, &s) && s) {
        CFStringGetCString(s, b, n, kCFStringEncodingUTF8); CFRelease(s);
    }
}
int main(int argc, char **argv)
{
    MIDIClientRef c; MIDIPortRef p; char b[256];
    MIDIClientCreate(CFSTR("essai midi"), NULL, NULL, &c);
    MIDIInputPortCreate(c, CFSTR("entree"), recevoir, NULL, &p);
    int n = (int)MIDIGetNumberOfSources(); if (n > 64) n = 64;
    for (int i = 0; i < n; i++) MIDIPortConnectSource(p, MIDIGetSource(i), (void *)(intptr_t)i);
    for (ItemCount i = 0; i < MIDIGetNumberOfDestinations(); i++) { nom(MIDIGetDestination(i), b, sizeof b); printf("sortie MIDI : %s\n", b); }
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, argc > 1 ? atoi(argv[1]) : 10, false);
    for (int i = 0; i < n; i++) { nom(MIDIGetSource(i), b, sizeof b); printf("entree MIDI : %s : %d notes, %d autres messages\n", b, notes[i], autres[i]); }
    return 0;
}
