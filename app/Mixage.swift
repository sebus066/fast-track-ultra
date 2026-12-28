// Ce que l'utilisateur règle. La carte ne connaît que des gains : la position d'un curseur coupé,
// les solos, les noms et les scènes vivent ici.
import Foundation

struct Voie: Codable, Equatable {
    var db: Double?                 // nil : curseur tout en bas
    var pan = 0.0
    var coupee = false, solo = false
    var origine = false             // réglage d'usine, que la carte ne permet pas de lire
}

struct Mixage: Codable, Equatable {
    var voies: [[Voie]]             // [paire de sorties][tranche]
    var muettes: Set<Int> = []      // paires de sorties coupées
    var effet = Effet()

    init() { voies = .init(repeating: .init(repeating: Voie(), count: Tranche.toutes.count), count: 4) }

    /// Reprend les gains que le pilote a gardés.
    init(_ t: Table) {
        self.init()
        for p in 0..<4 { for tr in Tranche.toutes {
            let r = tr.reglage(t, p)
            voies[p][tr.id] = Voie(db: r.db, pan: r.pan, origine: !tr.stereo && tr.inconnu(t, p))
        } }
    }

    func soloActif(_ p: Int) -> Bool { voies[p].contains { $0.solo } }
    func audible(_ p: Int, _ i: Int) -> Bool {
        let v = voies[p][i]
        return !muettes.contains(p) && v.db != nil && !v.coupee && (v.solo || !soloActif(p))
    }

    var table: Table {
        var t = Table()
        for p in 0..<4 { for tr in Tranche.toutes {
            let v = voies[p][tr.id]
            if v.origine && !v.coupee && !soloActif(p) && !muettes.contains(p) { continue }      // laissé tel quel
            tr.appliquer(Reglage(db: audible(p, tr.id) ? v.db : nil, pan: v.pan), &t, p)
        } }
        return t
    }

    /// Un point d'usine qu'on a dû couper est désormais connu : son réglage d'origine ne peut pas être retrouvé.
    mutating func fixer() {
        for p in 0..<4 { for i in voies[p].indices where voies[p][i].origine && (voies[p][i].coupee || soloActif(p) || muettes.contains(p)) {
            voies[p][i].origine = false; voies[p][i].db = nil
        } }
    }
    /// Relie ou coupe une source, en gardant la place de son curseur.
    mutating func relier(_ p: Int, _ i: Int) {
        let etait = audible(p, i)
        voies[p][i].origine = false
        if etait { voies[p][i].coupee = true; voies[p][i].solo = false; return }
        muettes.remove(p); voies[p][i].coupee = false
        if voies[p][i].db == nil { voies[p][i].db = 0 }
        if soloActif(p) { voies[p][i].solo = true }
    }

    static var exemple: Mixage {
        var m = Mixage(Table.depart).ecouteDirecte()
        m.voies[0][1] = Voie(db: -9, pan: -0.4); m.voies[0][2] = Voie(db: -14, pan: 0.3, coupee: true); m.voies[0][3].db = nil
        m.voies[0][8].db = -4.5
        for p in 1..<4 { for i in 0..<8 { m.voies[p][i].origine = false } }
        return m
    }

    /// Écoute sans logiciel : entrées 1 à 4 au centre du casque 1, avec le son du Mac.
    func ecouteDirecte() -> Mixage { casque1 { $0 < 4 || $0 == 8 } }
    /// Écoute à travers un logiciel : le casque 1 ne reçoit que le son du Mac.
    func ecouteLogiciel() -> Mixage { casque1 { $0 == 8 } }
    private func casque1(_ ouverte: (Int) -> Bool) -> Mixage {
        var m = self; m.muettes.remove(0)
        for tr in Tranche.toutes { m.voies[0][tr.id] = Voie(db: ouverte(tr.id) ? 0 : nil) }
        return m
    }
}

extension Mixage {
    // Les mixages enregistrés avant l'arrivée de `muettes` ou de `effet` se relisent aussi.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        voies = try c.decode([[Voie]].self, forKey: .voies)
        muettes = try c.decodeIfPresent(Set<Int>.self, forKey: .muettes) ?? []
        effet = try c.decodeIfPresent(Effet.self, forKey: .effet) ?? Effet()
    }
}

struct SceneGardee: Codable, Identifiable, Equatable {
    var id = UUID()
    var nom: String
    var mixage: Mixage
}

/// Annuler et rétablir : un geste entier compte pour un pas.
struct Historique {
    private var avant: [Mixage] = [], apres: [Mixage] = []
    private var enGeste = false
    var peutAnnuler: Bool { !avant.isEmpty }
    var peutRetablir: Bool { !apres.isEmpty }
    mutating func noter(_ m: Mixage, geste: Bool) {
        if !enGeste { avant.append(m); if avant.count > 100 { avant.removeFirst() }; apres = [] }
        enGeste = geste
    }
    mutating func finir() { enGeste = false }
    mutating func annuler(_ m: Mixage) -> Mixage? { enGeste = false; guard let a = avant.popLast() else { return nil }; apres.append(m); return a }
    mutating func retablir(_ m: Mixage) -> Mixage? { enGeste = false; guard let a = apres.popLast() else { return nil }; avant.append(m); return a }
}

enum Decibels {
    static func texte(_ d: Double?) -> String {
        guard let d else { return "−∞" }
        return d > -0.05 ? "0,0" : String(format: "%.1f", d).replacingOccurrences(of: ".", with: ",").replacingOccurrences(of: "-", with: "−")
    }
    /// Lit « -6 », « −6,5 dB », « 0 » ou « off ». Rend nil si ce n'est pas un niveau.
    static func lire(_ s: String) -> Double?? {
        let t = s.lowercased().replacingOccurrences(of: "db", with: "").replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "−", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        if ["off", "-∞", "∞", "-inf"].contains(t) { return .some(nil) }
        guard let v = Double(t), v.isFinite else { return nil }
        let n = v > 0 ? -v : v                      // la carte ne sait qu'atténuer
        return .some(n <= Reglage.mini ? nil : n)
    }
}
