// Essaie l'interface sans carte : vrais événements de souris, puis une image de chaque écran.
import SwiftUI

final class FenetreActive: NSWindow { override var isKeyWindow: Bool { true }; override var isMainWindow: Bool { true } }

@MainActor func essayerInterface() {
    setvbuf(stdout, nil, _IOLBF, 0)
    _ = NSApplication.shared
    var fautes = 0
    func verifier(_ q: String, _ ok: Bool, _ d: String = "") { print(ok ? "  ok     " : "  FAUTE  ", q, d); if !ok { fautes += 1 } }
    func attendre(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    let c = Carte(demo: true)
    let v = NSHostingView(rootView: Console().environmentObject(c))
    v.frame = NSRect(x: 0, y: 0, width: 1200, height: 760)
    let f = FenetreActive(contentRect: v.frame, styleMask: .borderless, backing: .buffered, defer: false)
    f.appearance = NSAppearance(named: .darkAqua); f.contentView = v
    NSApp.setActivationPolicy(.accessory); f.setFrameOrigin(NSPoint(x: -4000, y: -4000)); f.orderFrontRegardless()
    attendre(0.8)

    func evenement(_ t: NSEvent.EventType, _ x: Double, _ y: Double) -> NSEvent {
        NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: v.bounds.height - y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: f.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    // Remis directement à l'app : la file d'événements de macOS ne livre rien quand l'écran est verrouillé.
    func souris(_ t: NSEvent.EventType, _ x: Double, _ y: Double) { NSApp.sendEvent(evenement(t, x, y)); traiter() }
    func traiter() {
        while let e = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.02), inMode: .default, dequeue: true) { NSApp.sendEvent(e) }
    }
    func glisser(_ x: Double, _ y: Double, _ x2: Double, _ y2: Double) {
        souris(.leftMouseDown, x, y)
        for i in 1...10 { let k = Double(i) / 10; souris(.leftMouseDragged, x + (x2 - x) * k, y + (y2 - y) * k) }
        souris(.leftMouseUp, x2, y2); attendre(0.1)
    }
    // Un interrupteur de macOS attend le relâchement dans la file d'événements : on l'actionne par sa propre commande.
    func clic(_ x: Double, _ y: Double) {
        if let b = f.contentView?.superview?.hitTest(NSPoint(x: x, y: v.bounds.height - y)) as? NSSwitch { b.performClick(nil) }
        else { souris(.leftMouseDown, x, y); souris(.leftMouseUp, x, y) }
        attendre(0.1)
    }
    func image(_ nom: String) {
        attendre(0.3); v.layoutSubtreeIfNeeded()
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width) * 2, pixelsHigh: Int(v.bounds.height) * 2, bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        r.size = v.bounds.size; v.cacheDisplay(in: v.bounds, to: r)
        try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/ecran-\(nom).png"))
    }
    func voie(_ p: Int, _ t: Int) -> Voie { c.mixage.voies[p][t] }
    func taper(_ s: String) {
        guard let t = f.firstResponder as? NSTextView else { verifier("la case s'ouvre a la saisie", false); return }
        t.insertText(s, replacementRange: t.selectedRange()); attendre(0.05)
        t.doCommand(by: #selector(NSResponder.insertNewline(_:))); attendre(0.3)
    }
    image("console")
    let depart = c.mixage
    glisser(39, 283, 39, 383)
    let g = voie(0, 0)
    verifier("glisser le curseur baisse le niveau", (g.db ?? 0) < -5 && (g.db ?? 0) > -15 && g.pan == 0, "\(g.db ?? 0)")
    c.annuler()
    verifier("un seul Annuler defait tout le geste", c.mixage == depart && !c.historique.peutAnnuler)
    c.retablir()
    verifier("Retablir le refait", voie(0, 0) == g)
    glisser(54, 202, 94, 202)
    verifier("la molette tourne a droite, niveau garde", voie(0, 0).pan > 0.25 && voie(0, 0).pan < 0.5 && voie(0, 0).db == g.db, "\(voie(0, 0).pan)")
    let avant = voie(0, 0)
    clic(38, 727)
    verifier("M coupe sans bouger le curseur", voie(0, 0).coupee && voie(0, 0).db == avant.db && c.mixage.table[0, 0] == coupe)
    clic(38, 727)
    verifier("M retablit a l'identique", voie(0, 0) == avant)
    clic(69, 727)
    verifier("S isole la voie", c.mixage.audible(0, 0) && !c.mixage.audible(0, 1) && !c.mixage.audible(0, 8))
    image("solo")
    clic(69, 727)
    verifier("S une seconde fois rend tout", c.mixage.audible(0, 1) && c.mixage.audible(0, 8))
    clic(54, 697); taper("-6,5")
    verifier("taper -6,5 dans la case regle le niveau", voie(0, 0).db == -6.5, "\(voie(0, 0).db ?? 0)")
    clic(54, 697); glisser(39, 345, 39, 760)
    // Ici l'app remet elle-même le clic dans la file de macOS, fermée quand l'écran est verrouillé.
    let verrouille = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    if verrouille { print("  NON ESSAYE  une case ouverte ne bloque pas le curseur (ecran verrouille)"); glisser(39, 345, 39, 760) }
    else { verifier("une case ouverte ne bloque pas le curseur, tout en bas : minimum", voie(0, 0).db == nil) }
    glisser(39, 661, 39, 200)
    verifier("tout en haut : 0 dB", voie(0, 0).db == 0)
    c.niveaux.recevoir([1] + Array(repeating: 0, count: 15))
    let sature = c.niveaux.satures[0]
    image("sature")
    clic(54, 249)
    verifier("la saturation s'allume, un clic l'eteint", sature && !c.niveaux.satures[0] && c.niveaux.pics[0] < 0.9)
    let casque1 = c.mixage.voies[0]
    clic(215, 82)
    glisser(735, 283, 735, 383)
    verifier("casque 2 : son curseur bouge, le casque 1 non", c.mixage.voies[0] == casque1 && c.mixage.voies[1] != depart.voies[1])
    image("casque2")
    clic(1080, 110)
    verifier("Ecoute directe : entrees 1 a 4 au centre", (0..<4).allSatisfy { voie(0, $0) == Voie(db: 0) } && voie(0, 4).db == nil && voie(0, 8).db == 0)
    clic(1171, 313)
    verifier("+ garde une scene", c.scenes.count == 3 && c.scenes[2].mixage == c.mixage)
    clic(992, 375)
    verifier("rappeler une scene", c.mixage == c.scenes[1].mixage)
    clic(1160, 220)
    verifier("Aussi sur le Mac s'allume", c.ensembleActif)
    clic(1160, 220)
    clic(400, 26); attendre(0.3); image("prises")
    let m0 = c.mixage
    clic(199, 321)
    verifier("grille : un clic relie ou coupe la guitare au casque 1", c.mixage.audible(0, 0) != m0.audible(0, 0) && c.mixage.voies[1] == m0.voies[1])
    clic(199, 321)
    verifier("grille : un second clic la remet", c.mixage.audible(0, 0) == m0.audible(0, 0))
    clic(136, 360)
    verifier("couper le casque 2 d'un clic", c.mixage.muettes == [1])
    clic(136, 360)
    clic(505, 160); image("prises-midi")
    clic(760, 135); image("prises-entree")
    let fx = c.mixage.effet
    clic(468, 26); attendre(0.3)
    clic(36, 86)
    verifier("l'effet s'allume", c.mixage.effet.actif && !fx.actif)
    clic(840, 86)
    verifier("choisir le Mac seul", c.mixage.effet.surMac && !c.mixage.effet.surCasque)
    image("effets-mac")
    clic(764, 86)
    verifier("choisir le casque seul", !c.mixage.effet.surMac && c.mixage.effet.surCasque)
    clic(914, 86)
    verifier("choisir les deux", c.mixage.effet.surMac && c.mixage.effet.surCasque)
    clic(1160, 220); image("effets"); clic(1160, 220)
    c.annuler(); c.annuler(); c.annuler(); c.annuler()
    verifier("Annuler l'eteint", c.mixage.effet == fx)
    c.aInstaller = true; image("installer"); c.aInstaller = false
    c.situation = .piloteAbsent; image("pilote-absent")
    c.situation = .debranchee; image("debranchee")
    print("\(fautes) faute(s)"); exit(fautes == 0 ? 0 : 1)
}
