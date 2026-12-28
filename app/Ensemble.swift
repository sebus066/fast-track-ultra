// Écouter au casque de la carte et sur le Mac en même temps. Deux chemins, sans écho entre eux :
//  - le son du Mac part vers une sortie multiple « Casque + Mac », que macOS partage entre les deux ;
//  - les entrées de la carte, que le casque reçoit directement, sont recopiées ici vers le Mac.
import CoreAudio
import Foundation

// Les essais prennent d'autres noms, pour ne pas toucher à l'écoute de l'app ouverte.
var uidMultiple = "fr.sebus.fasttrackultra.ensemble", uidRecopie = "fr.sebus.fasttrackultra.recopie"
private let systeme = AudioObjectID(kAudioObjectSystemObject)

struct SortieMac: Identifiable, Equatable {
    let id: AudioObjectID, uid: String, nom: String, integree: Bool

    static func toutes() -> [SortieMac] {
        var a = adresse(kAudioHardwarePropertyDevices), n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(systeme, &a, 0, nil, &n) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(n) / 4)
        guard AudioObjectGetPropertyData(systeme, &a, 0, nil, &n, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            let t = lireValeur(id, kAudioDevicePropertyTransportType, UInt32(0)) ?? 0
            guard t != kAudioDeviceTransportTypeAggregate, t != kAudioDeviceTransportTypeVirtual, voies(id) >= 2,
                  let u = lireObjet(id, kAudioDevicePropertyDeviceUID) as? String, u != uidCarte,
                  let nom = lireObjet(id, kAudioObjectPropertyName) as? String else { return nil }
            return SortieMac(id: id, uid: u, nom: nom, integree: t == kAudioDeviceTransportTypeBuiltIn)
        }.sorted { ($0.integree ? 0 : 1, $0.nom) < ($1.integree ? 0 : 1, $1.nom) }
    }
    private static func voies(_ id: AudioObjectID) -> Int {
        var a = adresse(kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeOutput), n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &n) == noErr, n > 0 else { return 0 }
        let p = UnsafeMutableRawPointer.allocate(byteCount: Int(n), alignment: 16); defer { p.deallocate() }
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, p) == noErr else { return 0 }
        return UnsafeMutableAudioBufferListPointer(p.assumingMemoryBound(to: AudioBufferList.self)).reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    /// Volume de l'appareil, de 0 à 1. Nil si macOS ne le règle pas (écran HDMI, par exemple).
    var volume: Float? {
        get { Self.elements.compactMap { e -> Float? in
            var a = Self.ad(e), v: Float = 0, n: UInt32 = 4
            return AudioObjectHasProperty(id, &a) && AudioObjectGetPropertyData(id, &a, 0, nil, &n, &v) == noErr ? v : nil
        }.first }
        nonmutating set {
            guard var v = newValue else { return }
            for e in Self.elements {
                var a = Self.ad(e)
                if AudioObjectHasProperty(id, &a), AudioObjectSetPropertyData(id, &a, 0, nil, 4, &v) == noErr, e == 0 { return }
            }
        }
    }
    private static let elements: [UInt32] = [0, 1, 2]
    private static func ad(_ e: UInt32) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioObjectPropertyScopeOutput, mElement: e)
    }
}

enum Agregat {
    /// La carte donne l'horloge ; macOS rattrape la dérive de l'autre appareil.
    static func creer(_ uid: String, _ nom: String, avec s: SortieMac, multiple: Bool) -> AudioObjectID? {
        detruire(uid)
        let d: [String: Any] = [
            kAudioAggregateDeviceUIDKey: uid, kAudioAggregateDeviceNameKey: nom,
            kAudioAggregateDeviceMainSubDeviceKey: uidCarte,
            kAudioAggregateDeviceIsStackedKey: multiple ? 1 : 0, kAudioAggregateDeviceIsPrivateKey: multiple ? 0 : 1,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: uidCarte, kAudioSubDeviceDriftCompensationKey: 0],
                [kAudioSubDeviceUIDKey: s.uid, kAudioSubDeviceDriftCompensationKey: 1]] ]
        var id = AudioObjectID(0)
        return AudioHardwareCreateAggregateDevice(d as CFDictionary, &id) == noErr && id != 0 ? id : nil
    }
    static func trouver(_ uid: String) -> AudioObjectID? {
        var a = adresse(kAudioHardwarePropertyTranslateUIDToDevice), id = AudioObjectID(0), n: UInt32 = 4
        let u = uid as CFString
        var p = Unmanaged.passUnretained(u)
        let r = withExtendedLifetime(u) { AudioObjectGetPropertyData(systeme, &a, UInt32(MemoryLayout<UnsafeRawPointer>.size), &p, &n, &id) }
        return r == noErr && id != 0 ? id : nil
    }
    /// macOS retire l'appareil un instant plus tard : on attend, pour pouvoir réutiliser son nom.
    static func detruire(_ uid: String) {
        guard let id = trouver(uid) else { return }
        AudioHardwareDestroyAggregateDevice(id)
        for _ in 0..<50 where trouver(uid) != nil { usleep(20000) }
    }
}

/// Recopie les entrées de la carte vers le Mac, avec les niveaux du casque 1 et l'effet calculé par le Mac.
final class Recopie {
    private let voulu = UnsafeMutablePointer<Float>.allocate(capacity: 16), courant = UnsafeMutablePointer<Float>.allocate(capacity: 16)
    let compteur = UnsafeMutablePointer<Int>.allocate(capacity: 2)       // trames reçues, trames écrites
    let crete = UnsafeMutablePointer<Float>.allocate(capacity: 2)        // entrée, sortie
    let effet = EffetMac()
    private var id = AudioObjectID(0), procede: AudioDeviceIOProcID?

    init() { voulu.initialize(repeating: 0, count: 16); courant.initialize(repeating: 0, count: 16); compteur.initialize(repeating: 0, count: 2); crete.initialize(repeating: 0, count: 2) }
    deinit { arreter(); voulu.deallocate(); courant.deallocate(); compteur.deallocate(); crete.deallocate() }

    /// Gains du casque 1 pour les 8 entrées. Un réglage d'usine, inconnu, reste muet ici.
    func regler(_ t: Table) {
        for s in 0..<2 { for e in 0..<8 { voulu[s * 8 + e] = Self.gain(t[s, e]) } }
    }
    static func gain(_ g: Int16) -> Float { g == coupe || g == intact ? 0 : Float(pow(10, Double(g) / 256 / 20)) }

    func demarrer(vers s: SortieMac) -> OSStatus {
        arreter()
        guard let a = Agregat.creer(uidRecopie, "Recopie vers le Mac", avec: s, multiple: false) else { return kAudioHardwareUnspecifiedError }
        id = a
        ecrireValeur(id, kAudioDevicePropertyBufferFrameSize, UInt32(128))
        for i in 0..<16 { courant[i] = 0 }                // montée douce, sans claquement
        effet.preparer(hz: lireValeur(id, kAudioDevicePropertyNominalSampleRate, 0.0) ?? 48000)
        let effet = effet, voulu = voulu, courant = courant, compteur = compteur, crete = crete
        var r = AudioDeviceCreateIOProcIDWithBlock(&procede, id, nil) { _, entree, _, sortie, _ in
            let sorties = UnsafeMutableAudioBufferListPointer(sortie)
            for b in sorties { if let d = b.mData { memset(d, 0, Int(b.mDataByteSize)) } }
            let entrees = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: entree))
            guard let e = entrees.first, let src = e.mData?.assumingMemoryBound(to: Float.self), e.mNumberChannels >= 8 else { return }
            let pasE = Int(e.mNumberChannels), trames = Int(e.mDataByteSize) / 4 / pasE
            compteur[0] += trames
            let avecEffet = effet.calculer(src, pas: pasE, trames: trames)
            var voie = 0                                  // les 8 voies de la carte d'abord, restées muettes, puis le Mac
            for b in sorties {
                let n = Int(b.mNumberChannels)
                defer { voie += n }
                guard voie >= 8, let dst = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let cote = voie - 8
                let t = min(trames, Int(b.mDataByteSize) / 4 / n)
                if cote == 0 { compteur[1] += t }
                for i in 0..<t {
                    if cote == 0 { for k in 0..<16 { courant[k] += (voulu[k] - courant[k]) * 0.004 } }
                    for c in 0..<n where cote + c < 2 {
                        var v: Float = 0
                        for k in 0..<8 { v += src[i * pasE + k] * courant[(cote + c) * 8 + k] }
                        if avecEffet && i < EffetMac.trames { v = EffetMac.arrondir(v + (cote + c == 0 ? effet.gauche[i] : effet.droite[i])) }
                        v = max(-1, min(1, v))
                        dst[i * n + c] = v
                        crete[1] = max(crete[1], abs(v))
                    }
                    for k in 0..<8 { crete[0] = max(crete[0], abs(src[i * pasE + k])) }
                }
            }
        }
        if r == noErr { r = AudioDeviceStart(id, procede) }
        if r != noErr { arreter() }
        return r
    }
    func arreter() {
        if id != 0 {
            if let p = procede { AudioDeviceStop(id, p); AudioDeviceDestroyIOProcID(id, p) }
            Agregat.detruire(uidRecopie)
        }
        id = 0; procede = nil
    }
}

/// Les deux chemins ensemble. En s'arrêtant, rend au Mac la sortie qu'il avait.
final class Ensemble {
    let recopie = Recopie()
    private(set) var sortie: SortieMac?
    private(set) var multiple: AudioObjectID?
    private var avant: String?
    private var activite: NSObjectProtocol?

    /// `parDefaut` : fait jouer le Mac par la sortie multiple (faux pour les essais).
    func demarrer(vers s: SortieMac, table: Table, effet: Effet = Effet(), parDefaut: Bool = true) -> String? {
        arreter()
        recopie.regler(table); recopie.effet.regler(effet)
        guard let m = Agregat.creer(uidMultiple, "Casque + Mac", avec: s, multiple: true) else { return "macOS n'a pas pu créer la sortie « Casque + Mac »." }
        multiple = m; sortie = s
        let r = recopie.demarrer(vers: s)
        guard r == noErr else { arreter(); return "Le son de la carte n'a pas pu être recopié vers « \(s.nom) » (\(r))." }
        if parDefaut {
            let d = lireValeur(systeme, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)) ?? 0
            avant = lireObjet(d, kAudioDevicePropertyDeviceUID) as? String
            ecrireValeur(systeme, kAudioHardwarePropertyDefaultOutputDevice, m)
        }
        activite = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Écoute au casque et sur le Mac")
        return nil
    }
    func arreter() {
        recopie.arreter()
        if let m = multiple {
            if let u = avant, lireValeur(systeme, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)) == m, let d = Agregat.trouver(u) {
                ecrireValeur(systeme, kAudioHardwarePropertyDefaultOutputDevice, d)
            }
            Agregat.detruire(uidMultiple)
        }
        if let a = activite { ProcessInfo.processInfo.endActivity(a) }
        multiple = nil; sortie = nil; avant = nil; activite = nil
    }
    /// Après un arrêt brutal de l'app, la sortie multiple reste : on la retire.
    static func nettoyer() { Agregat.detruire(uidMultiple) }
}
