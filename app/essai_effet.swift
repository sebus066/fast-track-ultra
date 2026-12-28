// L'effet du Mac, essayé en calcul seul : ni carte ni son.
import Foundation

@main struct Essai {
    static func main() {
        var fautes = 0
        func verifier(_ q: String, _ ok: Bool, _ d: String = "") { print(ok ? "  ok     " : "  FAUTE  ", q, d); if !ok { fautes += 1 } }
        /// Passe `s` secondes dans l'effet, par blocs de 128, avec `f` comme signal de l'entrée 1.
        func passer(_ m: EffetMac, _ s: Double, _ hz: Double, _ f: (Int) -> Float, bloc: (Int) -> Void = { _ in }) -> ([Float], [Float]) {
            var g: [Float] = [], d: [Float] = []; let b = 128
            var src = [Float](repeating: 0, count: b * 8)
            for t in stride(from: 0, to: Int(s * hz), by: b) {
                bloc(t)
                for i in 0..<b { src[i * 8] = f(t + i) }
                let actif = src.withUnsafeBufferPointer { m.calculer($0.baseAddress!, pas: 8, trames: b) }
                for i in 0..<b { g.append(actif ? m.gauche[i] : 0); d.append(actif ? m.droite[i] : 0) }
            }
            return (g, d)
        }
        func force(_ x: [Float], _ a: Double, _ z: Double, _ hz: Double) -> Double {
            let s = x[Int(a * hz)..<Int(z * hz)]; return (s.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(s.count)).squareRoot()
        }
        func neuf(_ e: Effet, _ hz: Double) -> EffetMac { let m = EffetMac(); m.preparer(hz: hz); m.regler(e); return m }
        func bruit(_ i: Int) -> Float { var x = UInt32(truncatingIfNeeded: i) &* 2654435761; x ^= x >> 15; x = x &* 2246822519; x ^= x >> 13; return Float(x) / Float(UInt32.max) * 2 - 1 }
        var e = Effet(); e.actif = true; e.volume = 127; e.mac = 0

        var eteint = e; eteint.actif = false
        verifier("eteint : rien", passer(neuf(eteint, 48000), 0.3, 48000, bruit).0.allSatisfy { $0 == 0 })
        var ailleurs = e; ailleurs.surMac = false
        verifier("choisi au casque seul : rien sur le Mac", passer(neuf(ailleurs, 48000), 0.3, 48000, bruit).0.allSatisfy { $0 == 0 })

        var avant = fautes
        for hz in [44100.0, 48000, 96000] { for p in 0..<6 {
            e.programme = p
            // 0,3 s de bruit, puis le silence : mesure de la traîne, réglage court puis long.
            var t60: [Double] = []
            for duree in [0, 127] {
                e.duree = duree
                let (g, d) = passer(neuf(e, hz), 3, hz) { $0 < Int(0.3 * hz) ? bruit($0) * 0.5 : 0 }
                let a = force(g, 0.36, 0.41, hz), b = force(g, 0.56, 0.61, hz)
                t60.append(b < 1e-7 ? 0.01 : 60 * 0.2 / max(0.01, 20 * log10(a / b)))
                if g.contains(where: { !$0.isFinite }) || g == d || (g.map(abs).max() ?? 9) > 1 { verifier("\(Effet.programmes[p]) a \(Int(hz)) Hz : propre et stereo", false, "crete \(g.map(abs).max() ?? 0)") }
            }
            if t60[1] < t60[0] * 2 || force(passer(neuf(e, hz), 0.4, hz, { bruit($0) * 0.5 }).0, 0.2, 0.4, hz) < 0.01 { verifier("\(Effet.programmes[p]) a \(Int(hz)) Hz : la duree allonge", false, "\(t60)") }
            if hz == 48000 { print("         ", Effet.programmes[p], "traine de", t60.map { String(format: "%.2f s", $0) }.joined(separator: " a ")) }
        } }
        verifier("six reverberations a trois frequences", fautes == avant)
        avant = fautes

        for p in 6..<8 {
            e.programme = p; e.duree = 40; e.repetition = 64
            let hz = 48000.0, pas = EffetMac.temps(40)
            let (g, _) = passer(neuf(e, hz), 2, hz) { $0 >= 4800 && $0 < 4848 ? 0.5 : 0 }
            func pic(_ k: Double) -> (Double, Float) {
                let a = Int((0.1 + pas * (k - 0.4)) * hz), z = Int((0.1 + pas * (k + 0.4)) * hz)
                let i = (a..<z).max { abs(g[$0]) < abs(g[$1]) }!; return (Double(i) / hz - 0.1, abs(g[i]))
            }
            let un = pic(1), deux = pic(2), trois = pic(3)
            verifier("\(Effet.programmes[p]) : repetitions regulieres, de plus en plus faibles", abs(un.0 - pas) < 0.003 && abs(deux.0 - 2 * pas) < 0.003 && un.1 > deux.1 && deux.1 > trois.1 && trois.1 > 0.01,
                     String(format: "%.3f %.3f %.3f", un.1, deux.1, trois.1))
        }
        avant = fautes; e.repetition = 127
        for p in 0..<8 {
            e.programme = p; e.duree = 127
            let m = neuf(e, 48000), (g, _) = passer(m, 12, 48000) { $0 < 480000 ? sin(Float($0) * 0.0576) : 0 }
            if !g.allSatisfy({ $0.isFinite }) || force(g, 11.5, 12, 48000) > force(g, 9.5, 10, 48000) || force(g, 9, 10, 48000) > 6 { verifier("\(Effet.programmes[p]) : ne s'emballe jamais", false, "\(force(g, 9, 10, 48000))") }
        }
        verifier("reglages au maximum pendant 10 s : aucun emballement", fautes == avant)

        // Un son grave et doux : tout saut brusque serait un claquement.
        e.repetition = 38; e.duree = 64; e.programme = 0
        let m = neuf(e, 48000); var plus: Float = 0
        let (g, _) = passer(m, 6, 48000, { sin(Float($0) * 0.0288) * 0.5 }) { t in
            if t % 24064 == 0 { e.programme = (e.programme + 3) % 8; e.duree = (e.duree + 37) % 128; e.volume = 60 + t / 24064 * 5; m.regler(e) }
            if t == 24064 * 9 { e.actif = false; m.regler(e) }
            if t == 24064 * 10 { e.actif = true; m.regler(e) }
        }
        var ou = 0; for i in 1..<g.count where abs(g[i] - g[i - 1]) > plus { plus = abs(g[i] - g[i - 1]); ou = i }
        verifier("changer d'effet, de duree ou eteindre en jouant : aucun claquement", plus < 0.05, "plus grand saut \(plus), a \(Double(ou) / 48000) s, bloc \(Double(ou) / 24064)")

        e = Effet(); e.actif = true; e.programme = 4; e.duree = 127; e.mac = 0
        let mm = neuf(e, 96000), t0 = Date(); _ = passer(mm, 10, 96000, bruit)
        let charge = Date().timeIntervalSince(t0) / 10 * 100
        verifier("charge a 96 kHz sous 8 % d'un coeur", charge < 8, String(format: "%.1f %%", charge))
        print("\(fautes) faute(s)"); exit(fautes == 0 ? 0 : 1)
    }
}
