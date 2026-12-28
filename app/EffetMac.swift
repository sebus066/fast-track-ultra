// Réverbération et écho calculés par le Mac, pour les entrées recopiées vers sa sortie : la carte ajoute les siens
// après avoir envoyé le son au Mac, qui ne les reçoit donc jamais. Mêmes réglages que la page Effets, son voisin.
import Foundation

final class EffetMac {
    /// Grandeur de la pièce, durée la plus courte et la plus longue (s), adoucissement des aigus, retard du premier écho (s).
    private static let pieces: [(taille: Double, court: Double, long: Double, doux: Float, avance: Double)] = [
        (0.6, 0.3, 2.0, 0.25, 0.003), (0.8, 0.4, 2.8, 0.22, 0.006), (1.0, 0.5, 3.6, 0.2, 0.010),
        (1.35, 0.9, 6.0, 0.22, 0.020), (1.75, 1.2, 9.0, 0.2, 0.032), (0.9, 0.6, 5.0, 0.05, 0)]
    private static let peignes = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617], passes = [556, 441, 341, 225]     // à 44,1 kHz
    static let trames = 8192
    /// À −6 dB et volume plein, l'effet est au moins aussi fort que le son direct ; le haut des curseurs le fait passer devant.
    private static let force: Float = 0.18, forceEcho: Float = 2.7
    /// Arrondit ce qui dépasse 0,7 au lieu de le couper net : un effet fort ne grésille pas.
    static func arrondir(_ v: Float) -> Float {
        let a = abs(v)
        return a <= 0.7 ? v : (v < 0 ? -1 : 1) * (0.7 + 0.3 * tanhf((a - 0.7) / 0.3))
    }
    private static let P = 8192, Q = 2048, L = 131072        // places : peigne, passe-tout, ligne de retard

    private static func memoire(_ n: Int) -> UnsafeMutablePointer<Float> {
        let p = UnsafeMutablePointer<Float>.allocate(capacity: n); p.initialize(repeating: 0, count: n); return p
    }
    let gauche = memoire(trames), droite = memoire(trames)
    private let peigne = memoire(16 * P), passe = memoire(8 * Q), ligne = memoire(L), grave = memoire(17), retour = memoire(16)
    private let longueur = UnsafeMutablePointer<Int>.allocate(capacity: 24), place = UnsafeMutablePointer<Int>.allocate(capacity: 24)
    // Voulu, écrit par l'app ; courant, propre au fil du son.
    private let envoi = memoire(8), envoiCourant = memoire(8)
    private var programme = 0, duree = 64, repetition = 38, niveau: Float = 0
    private var enCours = -1, dureeCourante = -1, niveauCourant: Float = 0, ouverture: Float = 0
    private var tete = 0, retard = 0.0, vitesse = 0.0, avance = 0, entree: Float = 0, vide = true
    private var hz = 48000.0

    init() { longueur.initialize(repeating: 1, count: 24); place.initialize(repeating: 0, count: 24) }
    deinit {
        for p in [gauche, droite, peigne, passe, ligne, grave, retour, envoi, envoiCourant] { p.deallocate() }
        longueur.deallocate(); place.deallocate()
    }

    /// À appeler avant de lancer le son.
    func preparer(hz h: Double) { hz = h > 0 ? h : 48000; enCours = -1; ouverture = 0; niveauCourant = 0 }

    func regler(_ e: Effet) {
        for i in 0..<8 { envoi[i] = Self.gain(e.envois[i]) }
        programme = max(0, min(7, e.programme)); duree = e.duree; repetition = e.repetition
        niveau = e.actif && e.surMac ? Self.gain(e.mac) * Float(e.volume) / 127 : 0
    }
    private static func gain(_ d: Double?) -> Float { d.map { Float(pow(10, min(0, $0) / 20)) } ?? 0 }
    static func temps(_ duree: Int) -> Double { 0.04 + 0.96 * Double(duree) / 127 }        // entre deux répétitions, en s

    private func vider() {
        memset(peigne, 0, 16 * Self.P * 4); memset(passe, 0, 8 * Self.Q * 4); memset(ligne, 0, Self.L * 4); memset(grave, 0, 17 * 4)
        vide = true; ouverture = 0
    }
    private func changerProgramme(_ p: Int) {
        vider(); enCours = p; dureeCourante = -1; retard = Self.temps(duree) * hz; vitesse = 0
        guard p < 6 else { return }
        let k = hz / 44100, t = Self.pieces[p]
        for i in 0..<16 { longueur[i] = min(Self.P, Int(Double(Self.peignes[i % 8]) * k * t.taille) + (i >= 8 ? Int(23 * k) : 0)); place[i] = 0 }
        for i in 0..<8 { longueur[16 + i] = min(Self.Q, Int(Double(Self.passes[i % 4]) * k) + (i >= 4 ? Int(23 * k) : 0)); place[16 + i] = 0 }
        avance = Int(t.avance * hz)
    }
    private func changerDuree() {
        dureeCourante = duree
        guard enCours < 6 else { return }
        let t = Self.pieces[enCours], s = t.court * pow(t.long / t.court, Double(duree) / 127)
        for i in 0..<16 { retour[i] = Float(pow(10, -3 * Double(longueur[i]) / (hz * s))) }
        entree = Self.force * Float(sqrt(1 - Double(retour[3] * retour[3])))      // même force quelle que soit la durée
    }

    /// Remplit `gauche` et `droite`. Fil du son : ni verrou, ni mémoire demandée. Rend faux s'il n'y a rien à ajouter.
    func calculer(_ src: UnsafePointer<Float>, pas: Int, trames n: Int) -> Bool {
        let n = min(n, Self.trames), change = programme != enCours
        if niveau == 0 && niveauCourant < 0.00001 {                 // éteint : rien ne reste en mémoire pour la prochaine fois
            niveauCourant = 0; if !vide { vider() }
            return false
        }
        if change && (ouverture < 0.001 || vide) { changerProgramme(programme) }
        if duree != dureeCourante { changerDuree() }
        vide = false
        let ouvre: Float = programme == enCours ? 1 : 0             // on ferme avant de changer d'effet, sans claquement
        let douceur = Float(1 - exp(-1 / (0.012 * hz))), M = Self.L - 1
        let but = Self.temps(duree) * hz, glisse = 1 - exp(-1 / (0.08 * hz))
        let garde = Float(repetition) / 127 * 0.92, sombre: Float = enCours == 7 ? 0.45 : 0.1
        let doux = enCours < 6 ? Self.pieces[enCours].doux : 0
        for i in 0..<n {
            ouverture += (ouvre - ouverture) * douceur
            niveauCourant += (niveau - niveauCourant) * douceur
            var x: Float = 0
            for k in 0..<8 { envoiCourant[k] += (envoi[k] - envoiCourant[k]) * douceur; x += src[i * pas + k] * envoiCourant[k] }
            x *= ouverture                                          // sinon l'écho répéterait un départ brusque
            let force = niveauCourant * ouverture
            if enCours >= 6 {
                // Comme une bande qu'on ralentit : la hauteur glisse, sans à-coup.
                vitesse += (max(-0.5, min(0.5, (but - retard) * glisse)) - vitesse) * Double(douceur)
                retard += vitesse
                let r = Double(tete) - retard, b = r.rounded(.down), f = Float(r - b), j = Int(b)
                let y = ligne[j & M] * (1 - f) + ligne[(j + 1) & M] * f
                grave[16] = y + (grave[16] - y) * sombre
                ligne[tete & M] = Self.arrondir(x + grave[16] * garde)
                tete += 1
                gauche[i] = grave[16] * force * Self.forceEcho; droite[i] = gauche[i]
            } else {
                ligne[tete & M] = x
                let e = ligne[(tete - avance) & M] * entree
                tete += 1
                var g: Float = 0, d: Float = 0
                for c in 0..<16 {
                    let p = peigne + c * Self.P + place[c], y = p.pointee
                    grave[c] = y + (grave[c] - y) * doux
                    p.pointee = e + grave[c] * retour[c]
                    place[c] = place[c] + 1 >= longueur[c] ? 0 : place[c] + 1
                    if c < 8 { g += y } else { d += y }
                }
                for c in 16..<24 {
                    let p = passe + (c - 16) * Self.Q + place[c], y = p.pointee, v = c < 20 ? g : d
                    p.pointee = v + y * 0.5
                    if c < 20 { g = y - v } else { d = y - v }
                    place[c] = place[c] + 1 >= longueur[c] ? 0 : place[c] + 1
                }
                gauche[i] = g * force; droite[i] = d * force
            }
        }
        return true
    }
}
