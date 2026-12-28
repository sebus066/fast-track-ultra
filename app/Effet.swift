// Réglages de l'effet : la carte le calcule pour ses casques, l'app (EffetMac) pour la sortie du Mac.
// Vers la carte : Même ordre et mêmes valeurs que `Effets` dans moteur.h.
import Foundation

struct Effet: Codable, Equatable {
    static let programmes = ["Pièce 1", "Pièce 2", "Pièce 3", "Salle 1", "Salle 2", "Plaque", "Retard", "Écho"]
    static let neutre = Int16.max
    var actif = false
    var programme = 3
    var volume = 100, duree = 64, repetition = 38            // 0 à 127
    var envois: [Double?] = (0..<12).map { $0 < 4 ? 0 : nil }  // par tranche, en dB, commun à toutes les sorties
    var retours: [Double?] = [-6, nil]                       // casque 1, casque 2
    var mac: Double? = -6                                    // sortie du Mac, si « Aussi sur le Mac » est allumé
    var surCasque = true, surMac = true

    /// Retard et écho répètent le son ; les autres programmes sont des réverbérations.
    var repete: Bool { programme >= 6 }

    private static func brut(_ d: Double?) -> Int16 {
        guard let d, d > Reglage.mini else { return coupe }
        return Int16((min(0, d) * 256).rounded())
    }
    var donnees: Data {
        var v = [Int16(programme), Int16(volume), Int16(duree), Int16(repetition)] + [Int16](repeating: coupe, count: 20)
        for t in Tranche.toutes { for s in t.sources { v[4 + s] = Self.brut(envois[t.id]) } }
        for i in 0..<4 { v[20 + i] = actif && surCasque ? Self.brut(retours[i / 2]) : coupe }
        return v.withUnsafeBytes { Data($0) }
    }
    /// Reprend ce que le pilote a gardé, le reste venant de `base`. Rend nil s'il n'a encore rien reçu.
    init?(_ d: Data, base: Effet = Effet()) {
        self = base
        guard d.count == 48 else { return nil }
        let v = d.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        guard !v.contains(Self.neutre) else { return nil }
        func db(_ x: Int16) -> Double? { x == coupe ? nil : Double(x) / 256 }
        programme = Int(v[0]); volume = Int(v[1]); duree = Int(v[2]); repetition = Int(v[3])
        envois = Tranche.toutes.map { db(v[4 + $0.sources[0]]) }
        actif = v[20] != coupe || v[22] != coupe
        if actif { retours = [db(v[20]), db(v[22])]; surCasque = true }
    }
    init() {}
}

extension Effet {
    // Les effets enregistrés avant l'arrivée de la sortie Mac se relisent aussi.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        actif = try c.decode(Bool.self, forKey: .actif); programme = try c.decode(Int.self, forKey: .programme)
        volume = try c.decode(Int.self, forKey: .volume); duree = try c.decode(Int.self, forKey: .duree)
        repetition = try c.decode(Int.self, forKey: .repetition)
        envois = try c.decode([Double?].self, forKey: .envois); retours = try c.decode([Double?].self, forKey: .retours)
        // Sans la clé `surMac`, réglage ancien : le niveau Mac garde sa valeur de départ. Avec elle, absent veut dire coupé.
        if let s = try c.decodeIfPresent(Bool.self, forKey: .surMac) { surMac = s; mac = try c.decodeIfPresent(Double.self, forKey: .mac) }
        surCasque = try c.decodeIfPresent(Bool.self, forKey: .surCasque) ?? true
    }
}
