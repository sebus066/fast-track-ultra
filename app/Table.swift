// Table de mixage de la carte : 8 sorties, 16 sources (8 entrées, puis 8 voies du Mac).
import Foundation

let coupe = Int16.min, intact = Int16(1)     // mêmes valeurs que dans moteur.h

struct Table: Equatable {
    var g = [Int16](repeating: intact, count: 128)
    subscript(sortie: Int, source: Int) -> Int16 {
        get { g[sortie * 16 + source] } set { g[sortie * 16 + source] = newValue }
    }
    init() {}
    init?(_ d: Data) {
        guard d.count == 256 else { return nil }
        g = d.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
    }
    var donnees: Data { g.withUnsafeBytes { Data($0) } }

    static var depart: Table { var t = Table(); for v in 0..<8 { t[v, 8 + v] = 0 }; return t }
    static var exemple: Table {
        var t = depart.avecEntrees(centrees: true)
        for paire in 0..<4 { for tr in Tranche.toutes {
            var r = tr.reglage(t, paire)
            if tr.id == 1 { r = Reglage(db: -9, pan: -0.4) }
            if tr.id == 2 || tr.id == 3 { r = Reglage(db: nil, pan: 0) }
            tr.appliquer(r, &t, paire)
        } }
        return t
    }
    /// Raccourci « écoute directe » : entrées 1 à 4 dans les deux écouteurs, ou tout coupé.
    func avecEntrees(centrees: Bool) -> Table {
        var t = self
        for s in 0..<8 { for e in 0..<8 { t[s, e] = centrees && s < 2 && e < 4 ? 0 : coupe } }
        return t
    }
}

/// Position d'un curseur : niveau en dB (nil = coupé) et panoramique de -1 (gauche) à 1 (droite).
struct Reglage: Equatable {
    static let mini = -60.0
    var db: Double?
    var pan: Double
}

/// Une tranche de la console : une entrée mono, ou deux voies du Mac en stéréo.
struct Tranche: Identifiable, Hashable {
    let id: Int, nom: String, detail: String, sources: [Int]
    var stereo: Bool { sources.count == 2 }

    static let entrees: [Tranche] = (0..<8).map {
        $0 < 6 ? Tranche(id: $0, nom: "\($0 + 1)", detail: $0 < 2 ? "Micro, guitare" : $0 < 4 ? "Micro" : "Ligne", sources: [$0])
               : Tranche(id: $0, nom: $0 == 6 ? "S/PDIF G" : "S/PDIF D", detail: "Numérique", sources: [$0])
    }
    static let mac: [Tranche] = (0..<4).map {
        Tranche(id: 8 + $0, nom: "\($0 * 2 + 1)-\($0 * 2 + 2)", detail: "Voies du Mac", sources: [8 + $0 * 2, 9 + $0 * 2])
    }
    static let toutes = entrees + mac

    func inconnu(_ t: Table, _ paire: Int) -> Bool {
        t[paire * 2, sources[0]] == intact && t[paire * 2 + 1, sources.last!] == intact
    }

    func reglage(_ t: Table, _ paire: Int) -> Reglage {
        func db(_ x: Int16) -> Double? { x == intact || x == coupe ? nil : max(Reglage.mini, Double(x) / 256) }
        let g = db(t[paire * 2, sources[0]]), d = db(t[paire * 2 + 1, sources.last!])
        switch (g, d) {
        case (nil, nil): return Reglage(db: nil, pan: 0)
        case (let g?, nil): return Reglage(db: g, pan: -1)
        case (nil, let d?): return Reglage(db: d, pan: 1)
        case (let g?, let d?):
            let p = 1 - pow(10, -abs(g - d) / 20)
            return Reglage(db: max(g, d), pan: abs(g - d) < 0.01 ? 0 : g > d ? -p : p)
        }
    }

    func appliquer(_ r: Reglage, _ t: inout Table, _ paire: Int) {
        func brut(_ att: Double) -> Int16 {      // att : part gardée de ce côté, 0 à 1
            guard let db = r.db, att > 0.001 else { return coupe }
            let v = db + 20 * log10(att)
            return v < Reglage.mini ? coupe : Int16((min(0, v) * 256).rounded())
        }
        let gauche = brut(1 - max(0, r.pan)), droite = brut(1 + min(0, r.pan))
        t[paire * 2, sources[0]] = gauche
        t[paire * 2 + 1, sources.last!] = droite
        if stereo { t[paire * 2, sources[1]] = coupe; t[paire * 2 + 1, sources[0]] = coupe }
    }
}

/// Course d'un curseur ou d'une jauge : plus de place près de 0 dB, là où l'on règle finement.
enum Course {
    static func position(_ db: Double?) -> Double {
        guard let db, db > Reglage.mini else { return 0 }
        return pow(1 + max(Reglage.mini, min(0, db)) / 60, 1.7)
    }
    static func db(_ x: Double) -> Double? {
        x <= 0.0005 ? nil : (pow(min(1, x), 1 / 1.7) - 1) * 60
    }
    static func position(lineaire v: Float) -> Double { v <= 0 ? 0 : position(20 * log10(Double(v))) }
}
