// Réverbération et écho intégrés à la carte. Même ordre et mêmes valeurs que `Effets` dans moteur.h.
import Foundation

struct Effet: Codable, Equatable {
    static let programmes = ["Pièce 1", "Pièce 2", "Pièce 3", "Salle 1", "Salle 2", "Plaque", "Retard", "Écho"]
    static let neutre = Int16.max
    var actif = false
    var programme = 3
    var volume = 100, duree = 64, repetition = 38            // 0 à 127
    var envois: [Double?] = (0..<12).map { $0 < 4 ? 0 : nil }  // par tranche, en dB, commun à toutes les sorties
    var retours: [Double?] = [-6, nil]                       // casque 1, casque 2

    /// Retard et écho répètent le son ; les autres programmes sont des réverbérations.
    var repete: Bool { programme >= 6 }

    private static func brut(_ d: Double?) -> Int16 {
        guard let d, d > Reglage.mini else { return coupe }
        return Int16((min(0, d) * 256).rounded())
    }
    var donnees: Data {
        var v = [Int16(programme), Int16(volume), Int16(duree), Int16(repetition)] + [Int16](repeating: coupe, count: 20)
        for t in Tranche.toutes { for s in t.sources { v[4 + s] = Self.brut(envois[t.id]) } }
        for i in 0..<4 { v[20 + i] = actif ? Self.brut(retours[i / 2]) : coupe }
        return v.withUnsafeBytes { Data($0) }
    }
    /// Reprend ce que le pilote a gardé. Rend nil s'il n'a encore rien reçu.
    init?(_ d: Data) {
        guard d.count == 48 else { return nil }
        let v = d.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        guard !v.contains(Self.neutre) else { return nil }
        func db(_ x: Int16) -> Double? { x == coupe ? nil : Double(x) / 256 }
        programme = Int(v[0]); volume = Int(v[1]); duree = Int(v[2]); repetition = Int(v[3])
        envois = Tranche.toutes.map { db(v[4 + $0.sources[0]]) }
        actif = v[20] != coupe || v[22] != coupe
        if actif { retours = [db(v[20]), db(v[22])] }
    }
    init() {}
}
