// Dialogue avec le pilote : tout passe par les propriétés Core Audio de la carte.
import AppKit
import AVFoundation
import CoreAudio
import SwiftUI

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
    private(set) var pics = [Float](repeating: 0, count: 16)         // plus haut depuis la remise à zéro
    private(set) var satures = [Bool](repeating: false, count: 16)
    private var age = [Int](repeating: 0, count: 16)
    let jauges = NSHashTable<VueNiveau>.weakObjects()

    func recevoir(_ n: [Float]) {
        for i in 0..<16 {
            valeurs[i] = max(n[i], valeurs[i] < 0.0005 ? 0 : valeurs[i] * 0.8)
            if n[i] >= tenues[i] { tenues[i] = n[i]; age[i] = 0 } else { age[i] += 1; if age[i] > 35 { tenues[i] = tenues[i] < 0.0005 ? 0 : tenues[i] * 0.9 } }
            pics[i] = max(pics[i], n[i])
            if n[i] >= 0.999 { satures[i] = true }
        }
        montrer()
    }
    func vider() { valeurs = .init(repeating: 0, count: 16); tenues = valeurs; montrer() }
    func oublierPics(_ i: [Int]) { for k in i { satures[k] = false; pics[k] = 0 }; montrer() }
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
    @Published private(set) var mixage = Mixage(Table.depart)
    @Published private(set) var historique = Historique()
    @Published var scenes: [SceneGardee] = [] { didSet { garder(scenes, "scenes") } }
    @Published var noms: [Int: String] = [:] { didSet { garder(noms, "noms") } }
    @Published var installation = false
    @Published var message: String?
    @Published var aInstaller = Installation.provisoire(Bundle.main.bundlePath)     // ouverte depuis l'image disque
    @Published var versionInstallee = Carte.version(cheminPilote)
    @Published private(set) var ensembleActif = false
    @Published private(set) var sorties: [SortieMac] = []
    @Published var sortieVoulue: String = "" { didSet { garder(sortieVoulue, "sortie"); if ensembleActif, sortieVoulue != oldValue { demarrerEnsemble() } } }
    @Published private(set) var volumeMac: Float?
    @Published private(set) var essaiSortie: Int?
    private let ensemble = Ensemble(), bip = Bip()
    let midi = Midi()
    static weak var courante: Carte?
    let niveaux = Niveaux()
    let demo: Bool

    private var id = AudioObjectID(kAudioObjectUnknown)
    private var procede: AudioDeviceIOProcID?
    private var minuteur: Timer?
    private var tours = 0
    private let file = DispatchQueue(label: "fr.sebus.fasttrackultra.app")
    private var aEnvoyer: Table?, envoiEnCours = false
    private var connue: Table?          // dernière table commune à l'app et au pilote
    private var effetConnu: Data?       // de même pour l'effet
    private var effetAEnvoyer: Data?
    private var effetRegle = false      // tant qu'on n'y a jamais touché, l'effet reste tel que la carte l'a laissé
    @Published private(set) var effetsPossibles = false
    private var lecture = false
    private var fenetreVisible = true

    static func version(_ chemin: String) -> String? {
        NSDictionary(contentsOfFile: chemin + "/Contents/Info.plist")?["CFBundleShortVersionString"] as? String
    }
    var piloteFourni: String? { Bundle.main.path(forResource: "FastTrackUltra", ofType: "driver") }
    var versionFournie: String? { piloteFourni.flatMap(Carte.version) }
    var miseAJour: Bool { Installation.depasse(versionInstallee, par: versionFournie) }

    init(demo: Bool) {
        self.demo = demo
        if demo {
            situation = .prete; effetsPossibles = true; versionInstallee = versionFournie ?? "0.2.1"; mixage = .exemple
            noms = [0: "Guitare", 1: "Voix"]; sorties = [SortieMac(id: 1, uid: "demo", nom: "Haut-parleurs MacBook Pro", integree: true)]; volumeMac = 0.3
            scenes = [SceneGardee(nom: "Répétition", mixage: mixage), SceneGardee(nom: "Prise de voix", mixage: mixage.ecouteLogiciel())]
            etat = Etat(texte: "actif=1 reel=48004.60 perdus=0 reprises=0 tardives=0 points_refuses=0")
        } else {
            Carte.courante = self
            if Self.autres.isEmpty { Ensemble.nettoyer() }
            sortieVoulue = lire("sortie") ?? ""
            scenes = lire("scenes") ?? []; noms = lire("noms") ?? [:]
            if let m: Mixage = lire("mixage"), m.voies.count == 4, m.voies.allSatisfy({ $0.count == Tranche.toutes.count }) { mixage = m }
            effetRegle = lire("effetRegle") ?? false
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

    /// Les autres exemplaires ouverts de cette app.
    static var autres: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: Installation.identifiant).filter { $0 != .current && !$0.isTerminated }
    }

    func visible(_ oui: Bool) {
        fenetreVisible = oui
        if oui { demarrerLecture() } else { arreterLecture() }
    }

    // MARK: Présence de la carte

    private func chercher() {
        versionInstallee = Carte.version(cheminPilote)
        guard !aInstaller else { return }              // l'installeur ne touche ni au son ni aux réglages
        var a = adresse(kAudioHardwarePropertyTranslateUIDToDevice), uid = Unmanaged.passUnretained(cleCarte)
        var trouve = AudioObjectID(kAudioObjectUnknown), n = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, UInt32(MemoryLayout<UnsafeRawPointer>.size), &uid, &n, &trouve)
        sorties = SortieMac.toutes()
        if ensembleActif, trouve != id || !sorties.contains(where: { $0.uid == ensemble.sortie?.uid }) { couperEnsemble() }
        if trouve != id {
            arreterLecture(); id = trouve; etat = Etat(); niveaux.vider(); connue = nil; effetConnu = nil
        }
        guard trouve != kAudioObjectUnknown else {
            situation = versionInstallee == nil ? .piloteAbsent : .debranchee
            return
        }
        var t = adresse(code("ftuT"))
        guard AudioObjectHasProperty(id, &t) else { situation = .piloteAncien; return }
        var f = adresse(code("ftuF")); effetsPossibles = AudioObjectHasProperty(id, &f)
        situation = .prete
        relire()
        if fenetreVisible { demarrerLecture() }
    }

    private func relire() {
        frequence = lireValeur(id, kAudioDevicePropertyNominalSampleRate, 0.0) ?? frequence
        let systeme = AudioObjectID(kAudioObjectSystemObject)
        let sortie = lireValeur(systeme, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0))
        sortieMac = sortie == id || (ensemble.multiple != nil && sortie == ensemble.multiple)
        let v = sortieRetenue?.volume; if v != volumeMac { volumeMac = v }
        entreeMac = lireValeur(systeme, kAudioHardwarePropertyDefaultInputDevice, AudioObjectID(0)) == id
        if let s = lireObjet(id, code("ftuE")) as? String { let e = Etat(texte: s); if e != etat { etat = e } }
        if aEnvoyer == nil, !envoiEnCours, let d = lireObjet(id, code("ftuT")) as? Data, let t = Table(d), t != connue { accorder(t) }
        if effetsPossibles, effetAEnvoyer == nil, !envoiEnCours, let d = lireObjet(id, code("ftuF")) as? Data, d != effetConnu { accorderEffet(d) }
    }
    /// Comme pour la table : ce que le pilote a gardé l'emporte, sauf s'il n'a encore rien reçu.
    private func accorderEffet(_ d: Data) {
        effetConnu = d
        guard let e = Effet(d, base: mixage.effet) else { if effetRegle { envoyer() }; return }
        effetRegle = true; garder(true, "effetRegle")
        if mixage.effet.donnees != d { mixage.effet = e; garder(mixage, "mixage"); ensemble.recopie.effet.regler(e) }
    }

    // MARK: Niveaux

    // Les jauges ne vivent que si le flux tourne : l'app le garde ouvert en n'envoyant que du silence.
    // Elle ne demande pas les entrées, donc macOS n'a pas à autoriser le micro.
    private func demarrerLecture() {
        guard !demo, situation == .prete, procede == nil else { return }
        var p: AudioDeviceIOProcID?
        let bip = bip
        let r = AudioDeviceCreateIOProcIDWithBlock(&p, id, nil) { _, _, _, sortie, _ in
            for (i, b) in UnsafeMutableAudioBufferListPointer(sortie).enumerated() {
                guard let d = b.mData else { continue }
                memset(d, 0, Int(b.mDataByteSize))
                if i == 0 { bip.remplir(d.assumingMemoryBound(to: Float.self), voies: Int(b.mNumberChannels), trames: Int(b.mDataByteSize) / 4 / Int(b.mNumberChannels)) }
            }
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

    /// Le pilote a la table `t` : soit elle correspond au mixage gardé ici, soit elle a changé ailleurs et on la reprend.
    private func accorder(_ t: Table) {
        let premiere = connue == nil
        connue = t
        if mixage.table != t {
            var m = Mixage(t); m.effet = mixage.effet
            mixage = m; garder(mixage, "mixage"); ensemble.recopie.regler(mixage.table)
            if premiere && mixage.table != t { envoyer() }      // fixe les points du Mac que la carte seule connaissait
        }
    }

    /// `geste` : le changement fait partie d'un mouvement en cours, clos par finGeste.
    func changer(geste: Bool = false, _ f: (inout Mixage) -> Void) {
        var m = mixage; f(&m); m.fixer()
        guard m != mixage else { return }
        historique.noter(mixage, geste: geste)
        if m.effet != mixage.effet, !effetRegle { effetRegle = true; if !demo { garder(true, "effetRegle") } }
        mixage = m; envoyer()
    }
    func finGeste() { historique.finir() }
    func annuler() { if let m = historique.annuler(mixage) { mixage = m; envoyer() } }
    func retablir() { if let m = historique.retablir(mixage) { mixage = m; envoyer() } }

    private func envoyer() {
        guard !demo else { return }
        garder(mixage, "mixage")
        var t = mixage.table
        ensemble.recopie.regler(t); ensemble.recopie.effet.regler(mixage.effet)
        if let p = essaiSortie { t[p * 2, 8 + p * 2] = 0; t[p * 2 + 1, 9 + p * 2] = 0 }      // le bip passe même si le Mac est coupé
        if t != connue || aEnvoyer != nil { connue = t; aEnvoyer = t }
        if effetsPossibles, effetRegle {
            let e = mixage.effet.donnees
            if e != effetConnu || effetAEnvoyer != nil { effetConnu = e; effetAEnvoyer = e }
        }
        envoyerSuite()
    }

    private func garder<T: Encodable>(_ v: T, _ cle: String) {
        if !demo, let d = try? JSONEncoder().encode(v) { UserDefaults.standard.set(d, forKey: cle) }
    }
    private func lire<T: Decodable>(_ cle: String) -> T? {
        UserDefaults.standard.data(forKey: cle).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    /// Bips sur une paire de sorties. Le mélange est rendu tel quel à la fin.
    func essayer(_ p: Int) {
        guard essaiSortie == nil, demo || procede != nil else { return }
        essaiSortie = p; envoyer()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { MainActor.assumeIsolated { if !self.demo { self.bip.lancer(paire: p, hz: self.frequence) } } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4 + Bip.duree) { MainActor.assumeIsolated { self.essaiSortie = nil; self.envoyer() } }
    }
    func nom(_ t: Tranche) -> String { noms[t.id] ?? t.nom }
    func renommer(_ t: Tranche, _ n: String) {
        let n = n.trimmingCharacters(in: .whitespacesAndNewlines)
        noms[t.id] = n.isEmpty || n == t.nom ? nil : String(n.prefix(24))
    }

    // Pendant un geste, seules la table en cours d'envoi et la dernière voulue comptent.
    private func envoyerSuite() {
        guard !envoiEnCours, aEnvoyer != nil || effetAEnvoyer != nil else { return }
        let id = self.id, t = aEnvoyer?.donnees, e = effetAEnvoyer
        aEnvoyer = nil; effetAEnvoyer = nil; envoiEnCours = true
        file.async {
            var ok = true
            if let t { ok = ecrireObjet(id, code("ftuT"), t as NSData) }
            if let e { ok = ecrireObjet(id, code("ftuF"), e as NSData) && ok }
            DispatchQueue.main.async { MainActor.assumeIsolated {
                self.envoiEnCours = false
                if !ok { self.message = "La carte n'a pas accepté le réglage. Débranchez puis rebranchez son câble USB." }
                self.envoyerSuite()
            } }
        }
    }

    func changerFrequence(_ hz: Double) {
        frequence = hz
        guard !demo else { return }
        let reprendre = ensembleActif
        if reprendre { couperEnsemble() }
        ecrireValeur(id, kAudioDevicePropertyNominalSampleRate, hz)
        if reprendre { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { MainActor.assumeIsolated { self.demarrerEnsemble() } } }
    }
    // MARK: Casque et Mac en même temps

    var sortieRetenue: SortieMac? { sorties.first { $0.uid == sortieVoulue } ?? sorties.first }
    func basculerEnsemble() {
        if demo { ensembleActif.toggle(); return }
        if ensembleActif { couperEnsemble(); relire(); return }
        AVCaptureDevice.requestAccess(for: .audio) { ok in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                if ok { self.demarrerEnsemble() } else {
                    self.message = "Pour envoyer la guitare sur le Mac, autorisez « Fast Track Ultra » dans Réglages Système > Confidentialité et sécurité > Microphone, puis rouvrez l'app."
                }
            } }
        }
    }
    private func demarrerEnsemble() {
        guard situation == .prete, let s = sortieRetenue else { return }
        if !ensembleActif, let v = s.volume, v > 0.3 { s.volume = 0.3 }        // pas de surprise au premier son
        if let m = ensemble.demarrer(vers: s, table: mixage.table, effet: mixage.effet) { message = m }
        ensembleActif = ensemble.sortie != nil
        relire()
    }
    func couperEnsemble() { ensemble.arreter(); ensembleActif = false }
    func reglerVolume(_ v: Float) { volumeMac = v; if !demo { sortieRetenue?.volume = v } }

    func choisir(sortie: Bool) {
        if sortie && ensembleActif { return }              // le Mac joue déjà par la carte
        if demo { if sortie { sortieMac = true } else { entreeMac = true }; return }
        ecrireValeur(AudioObjectID(kAudioObjectSystemObject),
                     sortie ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice, id)
    }

    // MARK: Pilote

    /// Installe ou met à jour. macOS affiche sa propre demande de mot de passe ; l'app ne le voit jamais.
    func installerPilote() {
        let i = Installation(app: Bundle.main.bundlePath)
        let avecApp = aInstaller && i.poserApp, avecPilote = aInstaller ? i.poserPilote : true
        guard piloteFourni != nil, !installation else { return }
        if aInstaller, !i.placeLibre { message = "Une autre app nommée « Fast Track Ultra » est déjà dans Applications. Renommez-la, puis recommencez."; return }
        guard avecApp || avecPilote else { ouvrirInstallee(i.destination); return }
        administrer(i.commande(pilote: avecPilote, app: avecApp),
                    avecPilote ? "Installer Fast Track Ultra. Le son du Mac se coupe une seconde." : "Installer Fast Track Ultra dans Applications.",
                    echec: "L'installation a échoué. Rien n'a été remplacé si la copie était incomplète.") {
            if self.aInstaller { self.ouvrirInstallee(i.destination) }
        }
    }
    func retirerPilote() {
        administrer(Installation(app: Bundle.main.bundlePath).retrait, "Retirer le pilote de la Fast Track Ultra. Le son du Mac se coupe une seconde.",
                    echec: "Le pilote n'a pas pu être retiré.") {
            self.message = "Le pilote est retiré. Vous pouvez mettre l'app « Fast Track Ultra » à la corbeille."
        }
    }
    /// Ferme l'ancienne version si elle est ouverte, puis passe la main à celle d'Applications.
    private func ouvrirInstallee(_ chemin: String, attente: Int = 0) {
        let autres = Self.autres
        if !autres.isEmpty && attente < 20 {
            if attente == 0 { autres.forEach { $0.terminate() } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { MainActor.assumeIsolated { self.ouvrirInstallee(chemin, attente: attente + 1) } }
            return
        }
        let c = NSWorkspace.OpenConfiguration(); c.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: chemin), configuration: c) { _, e in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                if let e { self.message = "L'app est installée dans Applications, mais elle n'a pas pu s'ouvrir.\n" + e.localizedDescription } else { NSApp.terminate(nil) }
            } }
        }
    }
    private func administrer(_ commande: String, _ invite: String, echec: String, _ suite: @escaping @MainActor () -> Void) {
        guard !installation else { return }
        installation = true; couperEnsemble(); arreterLecture()
        let p = Process(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript"); p.arguments = ["-e", Installation.avecMotDePasse(commande, invite)]
        p.standardError = err; p.standardOutput = FileHandle.nullDevice
        p.terminationHandler = { p in
            let e = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "", code = p.terminationStatus
            DispatchQueue.main.async { MainActor.assumeIsolated {
                self.installation = false
                self.chercher()
                if code == 0 { suite() } else if !e.contains("-128") { self.message = echec + "\n" + e }      // -128 : demande annulée
            } }
        }
        do { try p.run() } catch { installation = false; message = echec }
    }
}
