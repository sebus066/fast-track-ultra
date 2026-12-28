// Le son d'essai d'une sortie : un bip à gauche, puis deux à droite, à faible niveau.
import Foundation

final class Bip {
    static let duree = 1.7                               // secondes
    private let place = UnsafeMutablePointer<Int>.allocate(capacity: 3)      // position (-1 : muet), paire, fréquence
    private let force = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    init() { place.initialize(repeating: 0, count: 3); place[0] = -1; place[2] = 48000; force.initialize(to: 0) }
    deinit { place.deallocate(); force.deallocate() }

    func lancer(paire: Int, hz: Double, force f: Float = 0.05) { place[1] = paire; place[2] = Int(hz); force[0] = f; place[0] = 0 }

    /// Appelé par le fil audio, sur un tampon déjà mis à zéro.
    func remplir(_ d: UnsafeMutablePointer<Float>, voies: Int, trames: Int) {
        guard place[0] >= 0, place[1] * 2 + 1 < voies else { return }
        let hz = Double(place[2])
        for i in 0..<trames {
            let t = Double(place[0] + i) / hz
            for (debut, droite) in [(0.05, 0), (0.8, 1), (1.2, 1)] where t >= debut && t < debut + 0.3 {
                let e = min(1, min(t - debut, debut + 0.3 - t) / 0.02)          // sans claquement
                d[i * voies + place[1] * 2 + droite] = force[0] * Float(e * sin(2 * .pi * 660 * (t - debut)))
            }
        }
        place[0] = Double(place[0] + trames) / hz > Bip.duree ? -1 : place[0] + trames
    }
}
