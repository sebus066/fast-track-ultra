// Essai de la table, sans carte ni fenêtre : ce qu'on règle est bien ce qu'on relit.
@main struct Essai {
    static func main() {
        var fautes = 0
        func verifier(_ q: String, _ ok: Bool) { print(ok ? "  ok     " : "  FAUTE  ", q); if !ok { fautes += 1 } }
        var pire = 0.0, voisins = true
        for paire in 0..<4 { for tr in Tranche.toutes { for db in stride(from: -40.0, through: 0, by: 2.5) { for pan in stride(from: -1.0, through: 1, by: 0.25) {
            var t = Table.depart.avecEntrees(centrees: false)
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
        verifier("aller-retour des donnees", Table(Table.exemple.donnees) == Table.exemple)
        var c = 0.0; for db in stride(from: -59.0, through: 0, by: 0.5) { c = max(c, abs(Course.db(Course.position(db))! - db)) }
        verifier("course du curseur reversible", c < 0.001 && Course.db(0) == nil)
        print("\(fautes) faute(s)"); if fautes > 0 { fatalError() }
    }
}
