// Essaie l'écoute double sur la vraie carte, sans aucun son : gains à zéro et sortie du Mac inchangée.
import CoreAudio
import CoreMIDI
import Foundation

@main struct Essai {
    static func main() {
        var fautes = 0
        uidMultiple += ".essai"; uidRecopie += ".essai"
        func verifier(_ q: String, _ ok: Bool, _ d: String = "") { print(ok ? "  ok     " : "  FAUTE  ", q, d); if !ok { fautes += 1 } }
        let sorties = SortieMac.toutes()
        print("Sorties :", sorties.map { "\($0.nom) (volume \($0.volume.map { String(format: "%.2f", $0) } ?? "fixe"))" }.joined(separator: ", "))
        // MIDI : de fausses prises tiennent lieu de carte et de clavier.
        var cl = MIDIClientRef(), fauxIn = MIDIEndpointRef(), clavier = MIDIEndpointRef(), fauxOut = MIDIEndpointRef()
        let verrou = NSLock(); var arrives: [UInt32] = []
        MIDIClientCreate("essai" as CFString, nil, nil, &cl)
        MIDISourceCreateWithProtocol(cl, "Essai FTU" as CFString, ._1_0, &fauxIn)
        MIDISourceCreateWithProtocol(cl, "Clavier FTU" as CFString, ._1_0, &clavier)
        MIDIDestinationCreateWithProtocol(cl, "Essai FTU" as CFString, ._1_0, &fauxOut) { l, _ in
            verrou.lock(); for p in l.unsafeSequence() { arrives += Array(p.words()) }; verrou.unlock()
        }
        func jouer(_ s: MIDIEndpointRef, _ mot: UInt32) {
            var l = MIDIEventList(); let p = MIDIEventListInit(&l, ._1_0)
            _ = MIDIEventListAdd(&l, MemoryLayout<MIDIEventList>.size, p, 0, 1, [mot]); MIDIReceivedEventList(s, &l)
        }
        func attendre(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        func recus() -> [UInt32] { verrou.lock(); defer { arrives = []; verrou.unlock() }; return arrives }
        attendre(0.3)
        let midi = Midi(nom: "Essai FTU"); attendre(0.3)
        jouer(fauxIn, 0x2090_3C50); attendre(0.3)
        verifier("MIDI In : la note recue s'affiche", midi.presente && midi.dernier == "Note Do3, force 80, canal 1", midi.dernier ?? "rien")
        _ = recus(); midi.noteEssai(); attendre(0.8)
        verifier("MIDI Out : la note d'essai part et se relache", recus() == [0x2090_3C50, 0x2080_3C00])
        jouer(clavier, 0x2090_4040); attendre(0.2)
        verifier("clavier non relie : rien ne part", recus().isEmpty)
        midi.relier(midi.claviers.first { $0.nom == "Clavier FTU" }?.id); jouer(clavier, 0x2090_4040); attendre(0.2)
        verifier("clavier relie a MIDI Out : la note passe", recus() == [0x2090_4040])
        midi.relier(nil); attendre(0.1); _ = recus(); jouer(clavier, 0x2090_4040); attendre(0.2)
        verifier("delie : plus rien ne passe", recus().isEmpty)
        MIDIEndpointDispose(fauxIn); MIDIEndpointDispose(clavier); MIDIEndpointDispose(fauxOut)

        guard Agregat.trouver(uidCarte) != nil else { print("Carte absente"); exit(2) }
        let sys = AudioObjectID(kAudioObjectSystemObject)
        let defaut = lireValeur(sys, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0))
        for s in sorties {
            let e = Ensemble(), message = e.demarrer(vers: s, table: Table(), parDefaut: false)
            verifier("\(s.nom) : demarre", message == nil, message ?? "")
            guard message == nil else { continue }
            Thread.sleep(forTimeInterval: 1); let a = (e.recopie.compteur[0], e.recopie.compteur[1])
            Thread.sleep(forTimeInterval: 3); let n = (e.recopie.compteur[0] - a.0, e.recopie.compteur[1] - a.1)
            let hz = lireValeur(Agregat.trouver(uidCarte)!, kAudioDevicePropertyNominalSampleRate, 0.0) ?? 0
            verifier("\(s.nom) : le son passe sans trou", abs(Double(n.0) / 3 / hz - 1) < 0.03 && n.0 == n.1, "\(n.0 / 3) et \(n.1 / 3) trames/s")
            verifier("\(s.nom) : l'entree arrive", e.recopie.crete[0] > 0, String(format: "%.0f dB", 20 * log10(Double(max(e.recopie.crete[0], 1e-9)))))
            verifier("\(s.nom) : rien n'est sorti", e.recopie.crete[1] == 0)
            e.arreter()
            verifier("\(s.nom) : tout est retire", Agregat.trouver(uidMultiple) == nil && Agregat.trouver(uidRecopie) == nil)
        }
        verifier("la sortie du Mac n'a pas change", lireValeur(sys, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)) == defaut)
        print("\(fautes) faute(s)"); exit(fautes == 0 ? 0 : 1)
    }
}
