// Essaie l'interface sans carte : vrais événements de souris, puis une image de chaque écran.
import SwiftUI

final class FenetreActive: NSWindow { override var isKeyWindow: Bool { true }; override var isMainWindow: Bool { true } }

@MainActor func essayerInterface() {
    _ = NSApplication.shared
    var fautes = 0
    func verifier(_ q: String, _ ok: Bool, _ d: String = "") { print(ok ? "  ok     " : "  FAUTE  ", q, d); if !ok { fautes += 1 } }
    func attendre(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    let c = Carte(demo: true)
    let v = NSHostingView(rootView: Console().environmentObject(c))
    v.frame = NSRect(origin: .zero, size: v.fittingSize)
    let f = FenetreActive(contentRect: v.frame, styleMask: .borderless, backing: .buffered, defer: false)
    f.appearance = NSAppearance(named: .darkAqua); f.contentView = v
    NSApp.setActivationPolicy(.accessory); f.setFrameOrigin(NSPoint(x: -4000, y: -4000)); f.orderFrontRegardless()
    attendre(0.8)

    func souris(_ t: NSEvent.EventType, _ x: Double, _ y: Double, _ clics: Int = 1) {
        NSApp.postEvent(NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: v.bounds.height - y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: f.windowNumber, context: nil,
            eventNumber: 0, clickCount: clics, pressure: 1)!, atStart: false)
        while let e = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.02), inMode: .default, dequeue: true) { NSApp.sendEvent(e) }
    }
    func glisser(_ x: Double, _ y: Double, _ x2: Double, _ y2: Double) {
        souris(.leftMouseDown, x, y)
        for i in 1...10 { let k = Double(i) / 10; souris(.leftMouseDragged, x + (x2 - x) * k, y + (y2 - y) * k) }
        souris(.leftMouseUp, x2, y2); attendre(0.1)
    }
    func clic(_ x: Double, _ y: Double) { souris(.leftMouseDown, x, y); souris(.leftMouseUp, x, y); attendre(0.1) }
    func image(_ nom: String) {
        attendre(0.3); v.layoutSubtreeIfNeeded()
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width) * 2, pixelsHigh: Int(v.bounds.height) * 2, bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        r.size = v.bounds.size; v.cacheDisplay(in: v.bounds, to: r)
        try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/ecran-\(nom).png"))
    }
    let un = Tranche.entrees[0], deux = Tranche.entrees[1]
    image("console")
    let avant = c.table
    glisser(55, 313, 55, 393)
    let r = un.reglage(c.table, 0)
    verifier("glisser le curseur baisse le niveau", (r.db ?? 0) < -5 && (r.db ?? 0) > -20 && r.pan == 0, "\(r)")
    verifier("les autres tranches ne bougent pas", deux.reglage(c.table, 0) == deux.reglage(avant, 0))
    glisser(66, 256, 106, 256)
    let p = un.reglage(c.table, 0)
    verifier("tourner la molette passe a droite, niveau garde", p.pan > 0.25 && p.pan < 0.5 && abs((p.db ?? 0) - (r.db ?? 0)) < 0.01, "\(p)")
    clic(151, 605)
    verifier("couper l'entree 2", deux.reglage(c.table, 0).db == nil)
    clic(151, 605)
    verifier("la retablir, niveau et panoramique", deux.reglage(c.table, 0) == deux.reglage(avant, 0), "\(deux.reglage(c.table, 0))")
    glisser(55, 393, 55, 660)
    verifier("tout en bas, l'entree est coupee", un.reglage(c.table, 0).db == nil)
    glisser(55, 545, 55, 200)
    verifier("tout en haut, 0 dB", un.reglage(c.table, 0).db == 0, "\(un.reglage(c.table, 0))")
    c.niveaux.recevoir([1] + Array(repeating: 0, count: 15))
    let allume = c.niveaux.satures[0]
    clic(85, 302)
    verifier("le temoin de saturation s'allume, un clic l'eteint", allume && !c.niveaux.satures[0])
    clic(211, 127)
    let casque1 = c.table
    glisser(829, 313, 829, 393)
    verifier("le casque 2 se regle sans toucher au casque 1", (0..<32).allSatisfy { c.table.g[$0] == casque1.g[$0] } && c.table != casque1)
    image("reglee")
    c.situation = .piloteAbsent; image("pilote-absent")
    c.situation = .debranchee; image("debranchee")
    print("\(fautes) faute(s)"); exit(fautes == 0 ? 0 : 1)
}
