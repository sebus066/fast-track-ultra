// Les prises MIDI rondes de la carte. macOS les gère déjà : l'app montre ce qui passe,
// envoie une note d'essai et peut relier un clavier USB à la prise MIDI Out.
import CoreMIDI
import Foundation

struct AppareilMidi: Identifiable, Equatable { let id: Int32, nom: String }

enum LectureMidi {
    static let notes = ["Do", "Do♯", "Ré", "Ré♯", "Mi", "Fa", "Fa♯", "Sol", "Sol♯", "La", "La♯", "Si"]
    /// Un mot MIDI 1.0 en clair. Nil pour l'horloge et la surveillance, qui défilent sans cesse.
    static func texte(_ mot: UInt32) -> String? {
        guard mot >> 28 == 2 else { return nil }
        let s = mot >> 16 & 0xF0, canal = (mot >> 16 & 0x0F) + 1, a = Int(mot >> 8 & 0x7F), b = Int(mot & 0x7F)
        let note = notes[a % 12] + "\(a / 12 - 2)"          // Do3 = 60, comme dans Live
        switch s {
        case 0x90 where b > 0: return "Note \(note), force \(b), canal \(canal)"
        case 0x80, 0x90: return "Note \(note) relâchée, canal \(canal)"
        case 0xB0: return "Contrôle \(a) à \(b), canal \(canal)"
        case 0xC0: return "Programme \(a + 1), canal \(canal)"
        case 0xE0: return "Molette de hauteur \((b << 7 | a) - 8192), canal \(canal)"
        case 0xA0, 0xD0: return "Pression, canal \(canal)"
        default: return nil
        }
    }
}

final class Midi: ObservableObject {
    @Published private(set) var presente = false
    @Published private(set) var dernier: String?
    @Published private(set) var recus = 0
    @Published private(set) var claviers: [AppareilMidi] = []
    @Published private(set) var relie: Int32?
    private let nom: String
    private var client = MIDIClientRef(), entree = MIDIPortRef(), relais = MIDIPortRef(), sortie = MIDIPortRef()
    private var source = MIDIEndpointRef(), clavier = MIDIEndpointRef(), destination = MIDIEndpointRef()

    init(nom: String = "Fast Track Ultra") {
        self.nom = nom
        MIDIClientCreateWithBlock("Fast Track Ultra, réglage" as CFString, &client) { [weak self] n in
            if n.pointee.messageID == .msgSetupChanged { DispatchQueue.main.async { self?.chercher() } }
        }
        MIDIInputPortCreateWithProtocol(client, "Entrée" as CFString, ._1_0, &entree) { [weak self] l, _ in
            var textes: [String] = []
            for p in l.unsafeSequence() { for m in p.words() { if let t = LectureMidi.texte(m) { textes.append(t) } } }
            guard let t = textes.last else { return }
            DispatchQueue.main.async { self?.dernier = t; self?.recus += textes.count }
        }
        MIDIOutputPortCreate(client, "Sortie" as CFString, &sortie)
        MIDIInputPortCreateWithProtocol(client, "Relais" as CFString, ._1_0, &relais) { [weak self] l, _ in
            guard let s = self, s.destination != 0 else { return }
            MIDISendEventList(s.sortie, s.destination, l)
        }
        chercher()
    }
    deinit { MIDIClientDispose(client) }

    private static func texte(_ o: MIDIObjectRef) -> String {
        var s: Unmanaged<CFString>?
        return MIDIObjectGetStringProperty(o, kMIDIPropertyDisplayName, &s) == noErr ? (s?.takeRetainedValue() as String? ?? "") : ""
    }
    private static func cle(_ o: MIDIObjectRef) -> Int32 { var v: Int32 = 0; MIDIObjectGetIntegerProperty(o, kMIDIPropertyUniqueID, &v); return v }

    func chercher() {
        let sources = (0..<MIDIGetNumberOfSources()).map(MIDIGetSource), dest = (0..<MIDIGetNumberOfDestinations()).map(MIDIGetDestination)
        let s = sources.first { Self.texte($0).hasPrefix(nom) } ?? 0
        if s != source {
            if source != 0 { MIDIPortDisconnectSource(entree, source) }
            source = s
            if s != 0 { MIDIPortConnectSource(entree, s, nil) }
        }
        destination = dest.first { Self.texte($0).hasPrefix(nom) } ?? 0
        presente = source != 0 && destination != 0
        claviers = sources.filter { $0 != source }.map { AppareilMidi(id: Self.cle($0), nom: Self.texte($0)) }
        if let r = relie, !claviers.contains(where: { $0.id == r }) { relier(nil) }
    }

    /// Tout ce que joue cet appareil part aussi par la prise MIDI Out de la carte.
    func relier(_ id: Int32?) {
        if clavier != 0 { MIDIPortDisconnectSource(relais, clavier); clavier = 0; silence() }
        relie = nil
        guard let id, let s = (0..<MIDIGetNumberOfSources()).map(MIDIGetSource).first(where: { Self.cle($0) == id }), s != source else { return }
        if MIDIPortConnectSource(relais, s, nil) == noErr { clavier = s; relie = id }
    }
    private func envoyer(_ mot: UInt32) {
        guard destination != 0 else { return }
        var l = MIDIEventList()
        let p = MIDIEventListInit(&l, ._1_0)
        _ = MIDIEventListAdd(&l, MemoryLayout<MIDIEventList>.size, p, 0, 1, [mot])
        MIDISendEventList(sortie, destination, &l)
    }
    func noteEssai() {
        envoyer(0x2090_3C50)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.envoyer(0x2080_3C00) }
    }
    /// Relâche tout, sur les 16 canaux : utile quand une note reste bloquée.
    func silence() { for c in UInt32(0)..<16 { envoyer(0x20B0_7B00 | c << 16) } }
}
