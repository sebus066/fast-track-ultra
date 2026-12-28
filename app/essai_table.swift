// Essai de la table, sans carte ni fenêtre : ce qu'on règle est bien ce qu'on relit.
import Foundation

@main struct Essai {
    static func main() {
        var fautes = 0
        func verifier(_ q: String, _ ok: Bool) { print(ok ? "  ok     " : "  FAUTE  ", q); if !ok { fautes += 1 } }
        var pire = 0.0, voisins = true
        for paire in 0..<4 { for tr in Tranche.toutes { for db in stride(from: -40.0, through: 0, by: 2.5) { for pan in stride(from: -1.0, through: 1, by: 0.25) {
            var t = Table.depart
            let avant = t
            tr.appliquer(Reglage(db: db, pan: pan), &t, paire)
            let r = tr.reglage(t, paire)
            pire = max(pire, abs((r.db ?? -99) - db), abs(r.pan - pan))
            for s in 0..<8 where s / 2 != paire { for e in 0..<16 where t[s, e] != avant[s, e] { voisins = false } }
            if t.g.contains(where: { $0 > 0 && $0 != intact }) { voisins = false }
        } } } }
        verifier("niveau et panoramique relus a 0,01 pres (\(pire))", pire < 0.01)
        verifier("les autres sorties ne bougent pas, aucun gain interdit", voisins)
        verifier("couper coupe vraiment", { var t = Table.depart; Tranche.entrees[0].appliquer(Reglage(db: nil, pan: 0), &t, 0); return t[0, 0] == coupe && t[1, 0] == coupe }())
        verifier("aller-retour des donnees", { let t = Mixage(Table.depart).ecouteDirecte().table; return Table(t.donnees) == t }())

        var m = Mixage(Table.depart)
        verifier("les entrees d'usine restent intactes, le Mac est entierement connu",
                 (0..<8).allSatisfy { s in (0..<8).allSatisfy { m.table[s, $0] == intact } && (8..<16).allSatisfy { m.table[s, $0] != intact } })
        verifier("le son du Mac garde son chemin", (0..<8).allSatisfy { m.table[$0, 8 + $0] == 0 })
        m = m.ecouteDirecte(); m.voies[0][0].db = -12; m.voies[0][0].pan = 0.5
        let ouvert = m.table
        m.voies[0][0].coupee = true
        verifier("couper garde le curseur et rien d'autre ne bouge", m.voies[0][0].db == -12 && m.table[0, 0] == coupe && m.table[1, 0] == coupe && m.table[0, 1] == 0)
        m.voies[0][0].coupee = false
        verifier("retablir redonne exactement le meme son", m.table == ouvert)
        m.voies[0][1].solo = true
        verifier("solo : seule la voie choisie passe, sur cette sortie", m.table[0, 1] == 0 && m.table[0, 0] == coupe && m.table[0, 8] == coupe && m.table[2, 10] == ouvert[2, 10])
        m.voies[0][1].solo = false
        verifier("fin du solo : retour exact", m.table == ouvert)
        verifier("ecoute logicielle : le Mac seul", { let t = m.ecouteLogiciel().table; return t[0, 8] == 0 && t[1, 9] == 0 && (0..<8).allSatisfy { t[0, $0] == coupe && t[1, $0] == coupe } }())
        verifier("relire la table redonne le meme mixage audible", Mixage(ouvert).table == ouvert)
        verifier("un enregistrement se relit", (try? JSONDecoder().decode(Mixage.self, from: JSONEncoder().encode(m))) == m)

        var h = Historique(); let un = m; h.noter(m, geste: true); m.voies[0][0].db = -20; h.noter(m, geste: true); m.voies[0][0].db = -30; h.finir()
        let deux = m; let a = h.annuler(m)
        verifier("un geste entier s'annule et se retablit d'un coup", a == un && h.retablir(un) == deux && !h.peutRetablir)
        verifier("niveaux tapes au clavier", Decibels.lire("-6,5 dB") == .some(-6.5) && Decibels.lire("6") == .some(-6) && Decibels.lire("−3") == .some(-3)
                 && Decibels.lire("off") == .some(nil) && Decibels.lire("-90") == .some(nil) && Decibels.lire("abc") == nil && Decibels.lire("") == nil && Decibels.lire("nan") == nil)
        var c = 0.0; for db in stride(from: -59.0, through: 0, by: 0.5) { c = max(c, abs(Course.db(Course.position(db))! - db)) }
        verifier("course du curseur reversible", c < 0.001 && Course.db(0) == nil)
        var g = Mixage(ouvert); let av = g.table
        g.muettes.insert(0)
        verifier("couper une sortie la rend muette, les autres ne bougent pas", (0..<16).allSatisfy { g.table[0, $0] == coupe && g.table[1, $0] == coupe && g.table[2, $0] == av[2, $0] })
        g.muettes.remove(0)
        verifier("la retablir redonne le meme son", g.table == av)
        g.relier(0, 0); let coup = g.audible(0, 0), garde = g.voies[0][0].db; g.relier(0, 0)
        verifier("la grille coupe puis relie au meme niveau", !coup && garde == -12 && g.table == av)
        var u = Mixage(Table.depart); u.muettes.insert(1); u.fixer(); u.muettes.remove(1)
        verifier("un point d'usine coupe reste connu et muet", !u.voies[1][0].origine && u.table[2, 0] == coupe && u.table[0, 0] == intact)
        let vieux = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(m)) as! [String: Any]
        verifier("un mixage enregistre avant cette version se relit", (try? JSONDecoder().decode(Mixage.self, from: JSONSerialization.data(withJSONObject: vieux.filter { $0.key == "voies" }))) == m)

        var e = Effet(); e.programme = 7; e.envois[0] = -6; e.envois[8] = -3; e.retours = [-6, nil]
        func v(_ e: Effet) -> [Int16] { e.donnees.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) } }
        verifier("effet eteint : aucun retour, les reglages restent", v(e)[20...].allSatisfy { $0 == coupe } && v(e)[4] == -1536)
        e.actif = true
        verifier("effet allume : chaque valeur a sa place", v(e).count == 24 && v(e)[0] == 7 && v(e)[4] == -1536 && v(e)[12] == -768 && v(e)[13] == -768
                 && Array(v(e)[20...]) == [-1536, -1536, coupe, coupe] && v(e)[11] == coupe)
        verifier("l'effet garde par le pilote se relit", Effet(e.donnees, base: e) == e && Effet(e.donnees)?.retours == e.retours && Effet(Data(repeating: 0xff, count: 10)) == nil
                 && Effet([Int16](repeating: Effet.neutre, count: 24).withUnsafeBytes { Data($0) }) == nil)
        var mac = e; mac.surCasque = false; mac.mac = nil
        verifier("choisi sur le Mac seul : la carte ne joue pas l'effet, et l'app garde les reglages",
                 v(mac)[20...].allSatisfy { $0 == coupe } && Effet(mac.donnees, base: mac)?.retours == e.retours)
        verifier("ce choix se relit, un curseur coupe reste coupe", (try? JSONDecoder().decode(Effet.self, from: JSONEncoder().encode(mac))) == mac)
        var ancien = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(e)) as! [String: Any]
        for k in ["mac", "surMac", "surCasque"] { ancien[k] = nil }
        verifier("un effet garde par l'app precedente se relit", (try? JSONDecoder().decode(Effet.self, from: JSONSerialization.data(withJSONObject: ancien))) == e)
        var me = m; me.effet = e
        verifier("l'effet suit les scenes et ne touche pas a la table", (try? JSONDecoder().decode(Mixage.self, from: JSONEncoder().encode(me))) == me && me.table == m.table && me != m)

        let b = Bip(), n = 48000 * 2; var son = [Float](repeating: 0, count: n * 8)
        b.lancer(paire: 1, hz: 48000)
        son.withUnsafeMutableBufferPointer { p in for i in stride(from: 0, to: n, by: 512) { b.remplir(p.baseAddress! + i * 8, voies: 8, trames: min(512, n - i)) } }
        func crete(_ v: Int, _ a: Double, _ z: Double) -> Float { (Int(a * 48000)..<Int(z * 48000)).reduce(0) { max($0, abs(son[$1 * 8 + v])) } }
        verifier("bip : gauche, puis deux fois droite, sur la bonne paire et a faible niveau",
                 crete(2, 0, 0.6) > 0.045 && crete(3, 0, 0.75) == 0 && crete(2, 0.6, 2) == 0 && crete(3, 0.8, 1.1) > 0.045 && crete(3, 1.12, 1.19) == 0 && crete(3, 1.2, 1.5) > 0.045
                 && (son.max() ?? 1) <= 0.05 && crete(3, 1.55, 2) == 0 && [0, 1, 4, 5, 6, 7].allSatisfy { crete($0, 0, 2) == 0 })
        verifier("messages MIDI lus", LectureMidi.texte(0x2090_3C50) == "Note Do3, force 80, canal 1" && LectureMidi.texte(0x2080_3C00) == "Note Do3 relâchée, canal 1"
                 && LectureMidi.texte(0x20E1_0040) == "Molette de hauteur 0, canal 2" && LectureMidi.texte(0x10F8_0000) == nil)
        print("\(fautes) faute(s)"); if fautes > 0 { fatalError() }
    }
}
