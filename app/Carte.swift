// Dialogue avec le pilote : tout passe par les propriétés Core Audio de la carte.
import AppKit
import CoreAudio
import SwiftUI

let uidCarte = "fr.sebus.fasttrackultra:0763:2080"
private let cleCarte = uidCarte as CFString      // gardée en vie : le HAL reçoit son adresse
let cheminPilote = "/Library/Audio/Plug-Ins/HAL/FastTrackUltra.driver"
private func code(_ s: String) -> AudioObjectPropertySelector { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }

func adresse(_ s: AudioObjectPropertySelector, _ p: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: s, mScope: p, mElement: kAudioObjectPropertyElementMain)
}
func lireValeur<T>(_ id: AudioObjectID, _ s: AudioObjectPropertySelector, _ depart: T) -> T? {
    var a = adresse(s), v = depart, n = UInt32(MemoryLayout<T>.size)
    let r = withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(id, &a, 0, nil, &n, $0) }
    return r == noErr ? v : nil
}
@discardableResult
func ecrireValeur<T>(_ id: AudioObjectID, _ s: AudioObjectPropertySelector, _ valeur: T) -> Bool {
    var a = adresse(s), v = valeur
    return withUnsafePointer(to: &v) { AudioObjectSetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<T>.size), $0) } == noErr
}
func lireObjet(_ id: AudioObjectID, _ s: AudioObjectPropertySelector) -> AnyObject? {
    var a = adresse(s), v: Unmanaged<AnyObject>?, n = UInt32(MemoryLayout<UnsafeRawPointer>.size)
    let r = withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(id, &a, 0, nil, &n, $0) }
    return r == noErr ? v?.takeRetainedValue() : nil
}
func ecrireObjet(_ id: AudioObjectID, _ s: AudioObjectPropertySelector, _ o: AnyObject) -> Bool {
    ecrireValeur(id, s, Unmanaged.passUnretained(o))
}

struct Etat: Equatable {
    var frequenceReelle = 0.0, perdus = 0, reprises = 0, tardives = 0, refuses = 0, actif = false
    init() {}
    init(texte: String) {
        var d: [Substring: Substring] = [:]
        for mot in texte.split(separator: " ") {
            let p = mot.split(separator: "=", maxSplits: 1)
            if p.count == 2 { d[p[0]] = p[1] }
        }
        func entier(_ k: Substring) -> Int { Int(d[k] ?? "0") ?? 0 }
        actif = entier("actif") == 1; frequenceReelle = Double(d["reel"] ?? "0") ?? 0
        perdus = entier("perdus"); reprises = entier("reprises"); tardives = entier("tardives")
        refuses = entier("points_refuses")
    }
}

/// Niveaux affichés, 25 fois par seconde. Ils préviennent directement les jauges, sans passer par SwiftUI.
final class Niveaux {
    private(set) var valeurs = [Float](repeating: 0, count: 16)
    private(set) var tenues = [Float](repeating: 0, count: 16)       // repère de crête
    private(set) var satures = [Bool](repeating: false, count: 16)
    private var age = [Int](repeating: 0, count: 16)
    let jauges = NSHashTable<VueJauge>.weakObjects()

    func recevoir(_ n: [Float]) {
        for i in 0..<16 {
            valeurs[i] = max(n[i], valeurs[i] < 0.0005 ? 0 : valeurs[i] * 0.8)
            if n[i] >= tenues[i] { tenues[i] = n[i]; age[i] = 0 } else { age[i] += 1; if age[i] > 35 { tenues[i] = tenues[i] < 0.0005 ? 0 : tenues[i] * 0.9 } }
            if n[i] >= 0.999 { satures[i] = true }
        }
        montrer()
    }
    func vider() { valeurs = .init(repeating: 0, count: 16); tenues = valeurs; montrer() }
    func oublierSaturation(_ i: [Int]) { for k in i { satures[k] = false }; montrer() }
    private func montrer() { for j in jauges.allObjects { j.actualiser() } }
}

@MainActor
final class Carte: ObservableObject {
    enum Situation: Equatable { case piloteAbsent, piloteAncien, debranchee, prete }
    @Published var situation = Situation.debranchee
    @Published var etat = Etat()
    @Published var frequence = 48000.0
    @Published var sortieMac = false
    @Published var entreeMac = false
    @Published var table = Table.depart
    @Published var installation = false
    @Published var message: String?
    @Published var versionInstallee = Carte.version(cheminPilote)
    let niveaux = Niveaux()
    let demo: Bool

    private var id = AudioObjectID(kAudioObjectUnknown)
    private var procede: AudioDeviceIOProcID?
    private var minuteur: Timer?
    private var tours = 0
    private let file = DispatchQueue(label: "fr.sebus.fasttrackultra.app")
    private var aEnvoyer: Table?, envoiEnCours = false
    private var lecture = false
    private var fenetreVisible = true

    static func version(_ chemin: String) -> String? {
        NSDictionary(contentsOfFile: chemin + "/Contents/Info.plist")?["CFBundleShortVersionString"] as? String
    }
    var piloteFourni: String? { Bundle.main.path(forResource: "FastTrackUltra", ofType: "driver") }
    var versionFournie: String? { piloteFourni.flatMap(Carte.version) }
    var miseAJour: Bool {
        guard let f = versionFournie else { return false }
        return versionInstallee.map { $0.compare(f, options: .numeric) == .orderedAscending } ?? true
    }

    init(demo: Bool) {
        self.demo = demo
        if demo {
            situation = .prete; versionInstallee = versionFournie ?? "0.2.0"; table = .exemple
            etat = Etat(texte: "actif=1 reel=48004.60 perdus=0 reprises=0 tardives=0 points_refuses=0")
        } else {
            chercher()
            for s in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultInputDevice,
                      kAudioHardwarePropertyServiceRestarted] {
                var a = adresse(s)
                AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.chercher() }
                }
            }
        }
        minuteur = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.battre() }
        }
        minuteur?.tolerance = 0.01
    }

    func visible(_ oui: Bool) {
        fenetreVisible = oui
        if oui { demarrerLecture() } else { arreterLecture() }
    }

    // MARK: Présence de la carte

    private func chercher() {
        versionInstallee = Carte.version(cheminPilote)
        var a = adresse(kAudioHardwarePropertyTranslateUIDToDevice), uid = Unmanaged.passUnretained(cleCarte)
        var trouve = AudioObjectID(kAudioObjectUnknown), n = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, UInt32(MemoryLayout<UnsafeRawPointer>.size), &uid, &n, &trouve)
        if trouve != id {
            arreterLecture(); id = trouve; etat = Etat(); niveaux.vider()
        }
        guard trouve != kAudioObjectUnknown else {
            situation = versionInstallee == nil ? .piloteAbsent : .debranchee
            return
        }
        var t = adresse(code("ftuT"))
        guard AudioObjectHasProperty(id, &t) else { situation = .piloteAncien; return }
        situation = .prete
        relire()
        if fenetreVisible { demarrerLecture() }
    }

    private func relire() {
        frequence = lireValeur(id, kAudioDevicePropertyNominalSampleRate, 0.0) ?? frequence
        let systeme = AudioObjectID(kAudioObjectSystemObject)
        sortieMac = lireValeur(systeme, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)) == id
        entreeMac = lireValeur(systeme, kAudioHardwarePropertyDefaultInputDevice, AudioObjectID(0)) == id
        if let s = lireObjet(id, code("ftuE")) as? String { let e = Etat(texte: s); if e != etat { etat = e } }
        if aEnvoyer == nil, !envoiEnCours, let d = lireObjet(id, code("ftuT")) as? Data, let t = Table(d), t != table { table = t }
    }

    // MARK: Niveaux

    // Les jauges ne vivent que si le flux tourne : l'app le garde ouvert en n'envoyant que du silence.
    // Elle ne demande pas les entrées, donc macOS n'a pas à autoriser le micro.
    private func demarrerLecture() {
        guard !demo, situation == .prete, procede == nil else { return }
        var p: AudioDeviceIOProcID?
        let r = AudioDeviceCreateIOProcIDWithBlock(&p, id, nil) { _, _, _, sortie, _ in
            for b in UnsafeMutableAudioBufferListPointer(sortie) { if let d = b.mData { memset(d, 0, Int(b.mDataByteSize)) } }
        }
        guard r == noErr, let p else { return }
        var a = adresse(kAudioDevicePropertyIOProcStreamUsage, kAudioObjectPropertyScopeInput)
        var n: UInt32 = 0
        if AudioObjectGetPropertyDataSize(id, &a, 0, nil, &n) == noErr, n > 0 {
            let m = UnsafeMutableRawPointer.allocate(byteCount: Int(n), alignment: 16); defer { m.deallocate() }
            memset(m, 0, Int(n))
            let u = m.assumingMemoryBound(to: AudioHardwareIOProcStreamUsage.self)
            u.pointee.mIOProc = unsafeBitCast(p, to: UnsafeMutableRawPointer.self)
            u.pointee.mNumberStreams = 1
            withUnsafeMutablePointer(to: &u.pointee.mStreamIsOn) { $0.pointee = 0 }
            AudioObjectSetPropertyData(id, &a, 0, nil, n, m)
        }
        if AudioDeviceStart(id, p) == noErr { procede = p } else { AudioDeviceDestroyIOProcID(id, p) }
    }
    private func arreterLecture() {
        guard let p = procede else { return }
        AudioDeviceStop(id, p); AudioDeviceDestroyIOProcID(id, p)
        procede = nil; niveaux.vider()
    }

    private func battre() {
        tours += 1
        guard situation == .prete, fenetreVisible else { return }
        if demo {
            let t = Double(tours) * 0.04
            niveaux.recevoir((0..<16).map { i in
                let base: [Double] = [0.32, 0.12, 0.0002, 0.0002, 0, 0, 0, 0, 0.5, 0.45, 0, 0, 0, 0, 0, 0]
                return Float(base[i] * (0.65 + 0.35 * sin(t * (3 + Double(i)))))
            })
            return
        }
        if tours % 25 == 0 { relire() }
        guard !lecture else { return }
        lecture = true
        let id = self.id, s = code("ftuN")
        file.async {
            let d = lireObjet(id, s) as? Data
            let n = d.map { x in x.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } }
            DispatchQueue.main.async { MainActor.assumeIsolated {
                self.lecture = false
                if let n, n.count == 16 { self.niveaux.recevoir(n) }
            } }
        }
    }

    // MARK: Réglages

    func regler(_ t: Table) {
        table = t
        guard !demo else { return }
        aEnvoyer = t
        envoyerSuite()
    }
    // Pendant un geste, seules la table en cours d'envoi et la dernière voulue comptent.
    private func envoyerSuite() {
        guard !envoiEnCours, let t = aEnvoyer else { return }
        aEnvoyer = nil; envoiEnCours = true
        let id = self.id, s = code("ftuT"), d = t.donnees
        file.async {
            let ok = ecrireObjet(id, s, d as NSData)
            DispatchQueue.main.async { MainActor.assumeIsolated {
                self.envoiEnCours = false
                if !ok { self.message = "La carte n'a pas accepté le réglage. Débranchez puis rebranchez son câble USB." }
                self.envoyerSuite()
            } }
        }
    }

    func changerFrequence(_ hz: Double) {
        frequence = hz
        if !demo { ecrireValeur(id, kAudioDevicePropertyNominalSampleRate, hz) }
    }
    func choisir(sortie: Bool) {
        if demo { if sortie { sortieMac = true } else { entreeMac = true }; return }
        ecrireValeur(AudioObjectID(kAudioObjectSystemObject),
                     sortie ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice, id)
    }

    // MARK: Pilote

    /// macOS affiche sa propre demande de mot de passe ; l'app ne le voit jamais.
    func installerPilote() {
        guard let source = piloteFourni, !installation else { return }
        installation = true; arreterLecture()
        let q = { (s: String) in "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let c = "/usr/bin/codesign --verify --strict \(q(source)) && /bin/rm -rf \(q(cheminPilote)) && /usr/bin/ditto \(q(source)) \(q(cheminPilote)) && /usr/sbin/chown -R root:wheel \(q(cheminPilote)) && /usr/bin/killall coreaudiod"
        let script = "do shell script \"" + c.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            + "\" with administrator privileges with prompt \"Installer le pilote de la Fast Track Ultra. Le son du Mac se coupe une seconde.\""
        let p = Process(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.arguments = ["-e", script]; p.standardError = err; p.standardOutput = Pipe()
        p.terminationHandler = { p in
            let e = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            DispatchQueue.main.async { MainActor.assumeIsolated {
                self.installation = false
                if p.terminationStatus != 0 && !e.contains("-128") { self.message = "L'installation a échoué.\n" + e }
                self.chercher()
            } }
        }
        do { try p.run() } catch { installation = false; message = "L'installation n'a pas pu démarrer." }
    }
}
