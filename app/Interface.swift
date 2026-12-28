// La console : barre du haut, choix de la sortie, tranches, scènes et état de la carte.
import SwiftUI

enum Teinte {
    static let fond = Color(red: 0.075, green: 0.08, blue: 0.09), panneau = Color(red: 0.108, green: 0.115, blue: 0.128)
    static let tranche = Color(red: 0.138, green: 0.146, blue: 0.162), touche = Color(red: 0.21, green: 0.22, blue: 0.243)
    static let creux = Color(red: 0.04, green: 0.043, blue: 0.05), bord = Color.white.opacity(0.085)
    static let texte = Color(white: 0.93), discret = Color(red: 0.6, green: 0.62, blue: 0.66)
    static let ambre = Color(red: 1, green: 0.69, blue: 0.18), bleu = Color(red: 0.4, green: 0.69, blue: 1)
    static let vert = Color(red: 0.25, green: 0.82, blue: 0.5), rouge = Color(red: 1, green: 0.36, blue: 0.3)
    static let ivoire = Color(red: 0.93, green: 0.92, blue: 0.88)
}

struct Console: View {
    @EnvironmentObject var carte: Carte
    @State private var paire = 0
    @State private var page = 0
    var body: some View {
        VStack(spacing: 0) {
            Barre(page: $page)
            if carte.situation == .prete && !carte.aInstaller {
                HStack(spacing: 0) {
                    switch page {
                    case 0: Pupitre(paire: $paire)
                    case 1: Prises(paire: $paire) { page = 0 }
                    default: Effets()
                    }
                    Lateral(paire: $paire)
                }
            } else { Accueil() }
        }
        .frame(minWidth: 1200, maxWidth: 1200, minHeight: 690, maxHeight: 1000)
        .background(Teinte.fond).foregroundColor(Teinte.texte)
        .preferredColorScheme(.dark).tint(Teinte.ambre)
        .ignoresSafeArea()
        .alert("Fast Track Ultra", isPresented: Binding(get: { carte.message != nil }, set: { if !$0 { carte.message = nil } })) {
            Button("OK") {}
        } message: { Text(carte.message ?? "") }
    }
}

// MARK: Barre du haut

struct Barre: View {
    @EnvironmentObject var carte: Carte
    @Binding var page: Int
    var body: some View {
        HStack(spacing: 12) {
            Text("Fast Track Ultra").font(.system(size: 14, weight: .bold))
            if !carte.aInstaller { HStack(spacing: 6) {
                Circle().fill(carte.situation == .prete ? Teinte.vert : Teinte.rouge).frame(width: 7, height: 7)
                Text(situation).font(.system(size: 11.5, weight: .medium)).foregroundColor(Teinte.discret)
            } }
            if carte.situation == .prete && !carte.aInstaller {
                Choix(valeurs: [0, 1, 2], actif: page, nom: { ["Mixage", "Prises", "Effets"][$0] }, largeur: 66) { page = $0 }.padding(.leading, 14)
            }
            Spacer()
            if carte.situation == .prete && !carte.aInstaller {
                HStack(spacing: 2) {
                    icone("arrow.uturn.backward", "Annuler (Cmd Z)", carte.historique.peutAnnuler) { carte.annuler() }
                    icone("arrow.uturn.forward", "Rétablir (Maj Cmd Z)", carte.historique.peutRetablir) { carte.retablir() }
                }
                Rectangle().fill(Teinte.bord).frame(width: 1, height: 22).padding(.horizontal, 4)
                Text("Fréquence").font(.system(size: 11.5)).foregroundColor(Teinte.discret)
                Choix(valeurs: [44100.0, 48000, 88200, 96000], actif: carte.frequence, nom: Self.khz, largeur: 46) { carte.changerFrequence($0) }
                    .help("En kHz. Si un logiciel de musique est ouvert, réglez-y la même fréquence.")
                Text("kHz").font(.system(size: 11.5)).foregroundColor(Teinte.discret)
                Rectangle().fill(Teinte.bord).frame(width: 1, height: 22).padding(.horizontal, 4)
                Text("Son du Mac").font(.system(size: 11.5)).foregroundColor(Teinte.discret)
                Bascule("Sortie", carte.sortieMac) { carte.choisir(sortie: true) }
                    .help("Le Mac joue par la carte. Pour changer : Réglages Système > Son.")
                Bascule("Entrée", carte.entreeMac) { carte.choisir(sortie: false) }
                    .help("Le Mac enregistre par la carte. Pour changer : Réglages Système > Son.")
            }
        }
        .padding(.leading, 86).padding(.trailing, 16).frame(height: 52)
        .background(Teinte.panneau)
        .overlay(alignment: .bottom) { Rectangle().fill(Teinte.bord).frame(height: 1) }
    }
    static func khz(_ h: Double) -> String { String(format: "%g", h / 1000).replacingOccurrences(of: ".", with: ",") }
    private var situation: String {
        switch carte.situation {
        case .prete: return "Connectée"
        case .debranchee: return "Débranchée"
        case .piloteAbsent: return "Pilote non installé"
        case .piloteAncien: return "Pilote à mettre à jour"
        }
    }
    private func icone(_ n: String, _ aide: String, _ actif: Bool, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Image(systemName: n).font(.system(size: 12.5, weight: .semibold)).frame(width: 30, height: 26).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(!actif).opacity(actif ? 1 : 0.3).help(aide).accessibilityLabel(aide)
    }
}

struct Choix<V: Hashable>: View {
    let valeurs: [V], actif: V, nom: (V) -> String, largeur: CGFloat, choisir: (V) -> Void
    var body: some View {
        HStack(spacing: 2) {
            ForEach(valeurs, id: \.self) { v in
                Button { choisir(v) } label: {
                    Text(nom(v)).font(.system(size: 11.5, weight: .semibold)).monospacedDigit().frame(width: largeur, height: 22)
                        .foregroundColor(v == actif ? .black : Teinte.texte)
                        .background(RoundedRectangle(cornerRadius: 5).fill(v == actif ? Teinte.ivoire : .clear)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(v == actif ? .isSelected : [])
            }
        }
        .padding(2).background(RoundedRectangle(cornerRadius: 7).fill(Teinte.creux))
    }
}

struct Bascule: View {
    let titre: String, active: Bool, action: () -> Void
    init(_ t: String, _ a: Bool, _ f: @escaping () -> Void) { titre = t; active = a; action = f }
    var body: some View {
        Button(action: action) {
            Text(titre).font(.system(size: 11.5, weight: .semibold)).padding(.horizontal, 11).frame(height: 26)
                .foregroundColor(active ? .black : Teinte.texte)
                .background(RoundedRectangle(cornerRadius: 6).fill(active ? Teinte.bleu : Teinte.touche)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }
}

// MARK: Pupitre

struct Pupitre: View {
    @EnvironmentObject var carte: Carte
    @Binding var paire: Int
    static let sorties = [("Casque 1", "Sorties 1-2"), ("Casque 2", "Sorties 3-4"), ("Ligne", "Sorties 5-6"), ("S/PDIF", "Numérique")]
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 4) {
                ForEach(0..<4) { i in
                    let actif = paire == i
                    Button { paire = i } label: {
                        HStack(spacing: 7) {
                            Text(Self.sorties[i].0).font(.system(size: 13, weight: .semibold))
                            Text(Self.sorties[i].1).font(.system(size: 11)).foregroundColor(actif ? .black.opacity(0.6) : Teinte.discret)
                            if carte.mixage.muettes.contains(i) { Image(systemName: "speaker.slash.fill").font(.system(size: 10)).foregroundColor(actif ? .black : Teinte.rouge) }
                            if carte.mixage.soloActif(i) { Circle().fill(actif ? .black : Teinte.ambre).frame(width: 6, height: 6) }
                        }
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 14).frame(height: 32).foregroundColor(actif ? .black : Teinte.texte)
                        .background(RoundedRectangle(cornerRadius: 7).fill(actif ? Teinte.ambre : .clear)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(actif ? .isSelected : [])
                    .help(i == 1 || i == 2 ? "Cette sortie a besoin du bloc secteur 5 V de la carte." : "")
                }
                Spacer()
                if carte.mixage.soloActif(paire) {
                    Button { carte.changer { m in for i in m.voies[paire].indices { m.voies[paire][i].solo = false } } } label: {
                        Text("Arrêter le solo").font(.system(size: 11.5, weight: .semibold)).padding(.horizontal, 11).frame(height: 26)
                            .foregroundColor(.black).background(RoundedRectangle(cornerRadius: 6).fill(Teinte.ambre))
                    }.buttonStyle(.plain)
                }
            }
            HStack(alignment: .bottom, spacing: 14) {
                groupe("Entrées de la carte", Tranche.entrees, Teinte.ambre)
                groupe("Son du Mac", Tranche.mac, Teinte.bleu)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
    }
    private func groupe(_ titre: String, _ t: [Tranche], _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(titre).font(.system(size: 11.5, weight: .semibold)).foregroundColor(c).fixedSize().frame(height: 15)
            HStack(spacing: 5) { ForEach(t) { VueTranche(tranche: $0, paire: paire, couleur: c).id("\(paire)-\($0.id)") } }
        }
    }
}

struct VueTranche: View {
    @EnvironmentObject var carte: Carte
    let tranche: Tranche, paire: Int, couleur: Color
    private var voie: Voie { carte.mixage.voies[paire][tranche.id] }
    private func changer(geste: Bool = false, _ f: (inout Voie) -> Void) {
        carte.changer(geste: geste) { f(&$0.voies[paire][tranche.id]) }
    }
    private func niveau(_ d: Double?, geste: Bool = false) { changer(geste: geste) { $0.db = d; $0.origine = false } }

    var body: some View {
        let v = voie, audible = carte.mixage.audible(paire, tranche.id), nom = carte.nom(tranche)
        VStack(spacing: 8) {
            VStack(spacing: 2) {
                Champ(texte: nom, clics: 2, police: .system(size: 11.5, weight: .bold)) { carte.renommer(tranche, $0) }
                    .help("Double-cliquez pour renommer.")
                Text(noms(nom)).font(.system(size: 9.5)).foregroundColor(Teinte.discret).lineLimit(1)
            }
            .frame(height: 32)
            Molette(pan: v.pan, active: v.db != nil, couleur: couleur) { p in changer(geste: true) { $0.pan = p } } fin: { carte.finGeste() }
            Pic(voies: tranche.sources).frame(height: 17)
            HStack(spacing: 3) {
                Curseur(db: v.db, audible: audible, couleur: couleur) { niveau($0, geste: true) } fin: { carte.finGeste() }
                    .accessibilityLabel("Niveau \(nom)")
                Echelle()
                Jauge(voies: tranche.sources)
            }
            .frame(maxHeight: .infinity)
            Champ(texte: v.origine ? "Usine" : Decibels.texte(v.db), clics: 1, police: .system(size: 11.5, weight: .semibold).monospacedDigit()) {
                if let d = Decibels.lire($0) { niveau(d) }
            }
            .frame(height: 21).background(RoundedRectangle(cornerRadius: 4).fill(Teinte.creux))
            .help(v.origine ? "Réglage d'usine, que la carte ne permet pas de lire. Bougez le curseur pour le fixer." : "Niveau en dB. Cliquez pour le taper.")
            HStack(spacing: 4) {
                touche("M", v.coupee, Teinte.rouge, v.coupee ? "Rétablir \(nom)" : "Couper \(nom)") { changer { $0.coupee.toggle() } }
                touche("S", v.solo, Teinte.ambre, v.solo ? "Arrêter le solo de \(nom)" : "Écouter \(nom) seul") { changer { $0.solo.toggle() } }
            }
        }
        .padding(.horizontal, 6).padding(.top, 11).padding(.bottom, 8).frame(width: 72)
        .background(RoundedRectangle(cornerRadius: 7).fill(Teinte.tranche))
        .overlay(alignment: .top) { Rectangle().fill(couleur.opacity(audible ? 1 : 0.28)).frame(height: 3) }
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Teinte.bord))
    }
    /// Sous un nom choisi, rappelle la prise ; sinon, dit à quoi elle sert.
    private func noms(_ n: String) -> String { n == tranche.nom ? tranche.detail : tranche.nom }
    private func touche(_ t: String, _ on: Bool, _ c: Color, _ aide: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            Text(t).font(.system(size: 11.5, weight: .bold)).frame(maxWidth: .infinity).frame(height: 23)
                .foregroundColor(on ? .black : Teinte.discret)
                .background(RoundedRectangle(cornerRadius: 4).fill(on ? c : Teinte.touche)).contentShape(Rectangle())
        }.buttonStyle(.plain).help(aide).accessibilityLabel(aide)
    }
}

/// Texte qui devient un champ au clic. Entrée valide, Échap abandonne.
struct Champ: View {
    let texte: String, clics: Int, police: Font
    var cote = Alignment.center
    let valider: (String) -> Void
    @State private var saisie: String?
    @FocusState private var actif: Bool
    @State private var guet: Any?
    var body: some View {
        if saisie != nil {
            TextField("", text: Binding(get: { saisie ?? "" }, set: { saisie = $0 }))
                .textFieldStyle(.plain).multilineTextAlignment(cote == .center ? .center : .leading).font(police).focused($actif)
                .onAppear { actif = true; guetter() }
                .onDisappear { if let g = guet { NSEvent.removeMonitor(g); guet = nil } }
                .onSubmit { finir() }.onExitCommand { saisie = nil }
                .onChange(of: actif) { if !$0 { finir() } }
                .onChange(of: texte) { _ in saisie = nil }      // réglé autrement pendant la saisie : on abandonne
        } else {
            Text(texte).font(police).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: cote).contentShape(Rectangle())
                .onTapGesture(count: clics) { saisie = texte }
                .accessibilityAddTraits(.isButton)
        }
    }
    /// Cliquer ailleurs valide la saisie : sans cela, la case garde la main et les curseurs ne répondent plus.
    private func guetter() {
        guet = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { e in
            if let f = e.window, let t = f.firstResponder as? NSTextView, !t.bounds.contains(t.convert(e.locationInWindow, from: nil)) {
                guard f.makeFirstResponder(nil), !(f.firstResponder is NSTextView) else { return e }
                NSApp.postEvent(e, atStart: true)      // le clic repart une fois la case refermée
                return nil
            }
            return e
        }
    }
    private func finir() { if let s = saisie { saisie = nil; if s != texte { valider(s) } } }
}

/// Panoramique : glisser pour tourner, double-clic pour recentrer.
struct Molette: View {
    let pan: Double, active: Bool, couleur: Color, changer: (Double) -> Void, fin: () -> Void
    @State private var depart: Double?
    var body: some View {
        VStack(spacing: 1) {
            ZStack {
                Circle().trim(from: 0, to: 0.75).stroke(Teinte.creux, style: StrokeStyle(lineWidth: 3.5, lineCap: .round)).rotationEffect(.degrees(135))
                Circle().trim(from: 0, to: abs(pan) * 0.375).stroke(couleur, style: StrokeStyle(lineWidth: 3.5, lineCap: .butt))
                    .rotationEffect(.degrees(-90)).scaleEffect(x: pan < 0 ? -1 : 1)
                Circle().fill(LinearGradient(colors: [Color(white: 0.36), Color(white: 0.17)], startPoint: .top, endPoint: .bottom))
                    .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 0.5)).padding(5)
                Capsule().fill(Teinte.ivoire).frame(width: 2, height: 9).offset(y: -7).rotationEffect(.degrees(pan * 135))
            }
            .frame(width: 36, height: 36).contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 1).onChanged { g in
                let d = depart ?? pan; depart = d
                let v = max(-1, min(1, d + Double(g.translation.width - g.translation.height) / 110))
                changer(abs(v) < 0.05 ? 0 : v)
            }.onEnded { _ in depart = nil; fin() })
            .onTapGesture(count: 2) { changer(0); fin() }
            Text(abs(pan) < 0.01 ? "C" : "\(pan < 0 ? "G" : "D") \(Int((abs(pan) * 100).rounded()))")
                .font(.system(size: 9.5, weight: .medium)).monospacedDigit().foregroundColor(Teinte.discret)
        }
        .opacity(active ? 1 : 0.4).disabled(!active)
        .help("Gauche et droite. Glissez pour tourner, double-cliquez pour recentrer.")
        .accessibilityElement().accessibilityLabel("Panoramique").accessibilityValue("\(Int(pan * 100))")
        .accessibilityAdjustableAction { d in changer(max(-1, min(1, pan + (d == .increment ? 0.1 : -0.1)))); fin() }
    }
}

enum Bouton { static let haut = 34.0 }     // hauteur du bouton : le curseur, l'échelle et la jauge partagent la même course

/// Curseur de niveau : glisser (Option pour affiner), double-clic pour 0 dB.
struct Curseur: View {
    let db: Double?, audible: Bool, couleur: Color, changer: (Double?) -> Void, fin: () -> Void
    @State private var position: Double?
    @State private var dernier = 0.0
    var body: some View {
        GeometryReader { g in
            let course = Double(g.size.height) - Bouton.haut, x = Course.position(db)
            ZStack(alignment: .bottom) {
                Capsule().fill(Teinte.creux).frame(width: 4).padding(.vertical, Bouton.haut / 2 - 3)
                Capsule().fill(couleur.opacity(audible ? 0.9 : 0.25)).frame(width: 4, height: CGFloat(course * x + 3))
                    .padding(.bottom, Bouton.haut / 2 - 3).opacity(db == nil ? 0 : 1)
                RoundedRectangle(cornerRadius: 3.5)
                    .fill(LinearGradient(stops: [.init(color: Color(white: 0.52), location: 0), .init(color: Color(white: 0.3), location: 0.16),
                                                 .init(color: Color(white: 0.22), location: 0.5), .init(color: Color(white: 0.34), location: 0.84),
                                                 .init(color: Color(white: 0.16), location: 1)], startPoint: .top, endPoint: .bottom))
                    .overlay(Rectangle().fill(audible ? couleur : Teinte.ivoire.opacity(0.55)).frame(height: 2))
                    .overlay(RoundedRectangle(cornerRadius: 3.5).stroke(Color.black.opacity(0.55), lineWidth: 0.5))
                    .frame(width: 24, height: Bouton.haut).shadow(color: .black.opacity(0.55), radius: 3, y: 2)
                    .offset(y: CGFloat(-course * x))
            }
            .frame(maxWidth: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2).onChanged { e in
                let y = Double(e.translation.height), fine = NSEvent.modifierFlags.contains(.option)
                let p = (position ?? x) - (y - (position == nil ? 0 : dernier)) / course * (fine ? 0.2 : 1)
                position = p; dernier = y
                changer(Course.db(max(0, min(1, p))))
            }.onEnded { _ in position = nil; fin() })
            .onTapGesture(count: 2) { changer(0); fin() }
        }
        .frame(width: 26)
        .help("Glissez pour régler, avec Option pour affiner. Double-cliquez pour 0 dB.")
        .accessibilityElement().accessibilityValue(db.map { "\(Int($0)) décibels" } ?? "Au minimum")
        .accessibilityAdjustableAction { d in changer(Course.db(max(0, min(1, Course.position(db) + (d == .increment ? 0.05 : -0.05))))); fin() }
    }
}

struct Echelle: View {
    var body: some View {
        GeometryReader { g in
            let course = Double(g.size.height) - Bouton.haut
            ForEach([0.0, -3, -6, -10, -15, -20, -30, -40, -60], id: \.self) { d in
                Text(d == -60 ? "∞" : "\(Int(-d))").font(.system(size: 9)).monospacedDigit().foregroundColor(Teinte.discret)
                    .position(x: 7, y: CGFloat(Bouton.haut / 2 + course * (1 - Course.position(d))))
            }
        }
        .frame(width: 14).accessibilityHidden(true)
    }
}

/// Niveau d'une ou deux voies avec repère de crête. Dessiné par AppKit : SwiftUI referait la mise en page
/// à chaque battement et chargerait trop le processeur.
struct Jauge: NSViewRepresentable {
    @EnvironmentObject var carte: Carte
    let voies: [Int]
    func makeNSView(context: Context) -> VueJauge { VueJauge(voies, carte.niveaux) }
    func updateNSView(_ v: VueJauge, context: Context) {}
    func sizeThatFits(_ p: ProposedViewSize, nsView: VueJauge, context: Context) -> CGSize? { CGSize(width: 11, height: p.height ?? 262) }
}

/// Niveau le plus haut atteint, en chiffres. Rouge si le son a saturé ; un clic remet à zéro.
struct Pic: NSViewRepresentable {
    @EnvironmentObject var carte: Carte
    let voies: [Int]
    func makeNSView(context: Context) -> VuePic { VuePic(voies, carte.niveaux) }
    func updateNSView(_ v: VuePic, context: Context) {}
}

class VueNiveau: NSView {
    static let couleurs = [Teinte.vert, Teinte.ambre, Teinte.rouge].map { NSColor($0) }
    let voies: [Int], niveaux: Niveaux
    fileprivate var montre: [Int] = []
    init(_ v: [Int], _ n: Niveaux) {
        voies = v; niveaux = n
        super.init(frame: .zero)
        wantsLayer = true; n.jauges.add(self); actualiser()
    }
    required init?(coder: NSCoder) { nil }
    override var mouseDownCanMoveWindow: Bool { false }
    fileprivate func lire() -> [Int] { [] }
    /// Ne redessine que si l'affichage change.
    final func actualiser() { let n = lire(); if n != montre { montre = n; needsDisplay = true } }
}

final class VuePic: VueNiveau {
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) { niveaux.oublierPics(voies) }
    override fileprivate func lire() -> [Int] {
        let p = voies.map { niveaux.pics[$0] }.max() ?? 0
        return [p <= 0.00001 ? -999 : Int((200 * log10(Double(p))).rounded()), voies.contains { niveaux.satures[$0] } ? 1 : 0]
    }
    override func draw(_ r: NSRect) {
        if toolTip == nil { toolTip = "Niveau le plus haut atteint, en dB. Rouge si le son a saturé. Cliquez pour remettre à zéro." }
        let sature = montre[1] == 1
        (sature ? Self.couleurs[2] : NSColor(Teinte.creux)).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill()
        let t = montre[0] == -999 ? "–" : Decibels.texte(Double(montre[0]) / 10)
        let s = NSAttributedString(string: t, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
                                                           .foregroundColor: sature ? NSColor.black : NSColor(Teinte.discret)])
        let d = s.size(); s.draw(at: NSPoint(x: (bounds.width - d.width) / 2, y: (bounds.height - d.height) / 2))
    }
}

final class VueVoyant: VueNiveau {
    var sources: [(Int, Float)]
    init(_ s: [(Int, Float)], _ n: Niveaux) { sources = s; super.init([], n) }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }          // le clic va à la prise
    override fileprivate func lire() -> [Int] {
        let v = sources.reduce(Float(0)) { $0 + niveaux.tenues[$1.0] * $1.1 }
        return [v > 0.98 ? 2 : v > 0.002 ? 1 : 0]                   // vert à partir de -54 dB
    }
    override func draw(_ r: NSRect) {
        (montre[0] == 0 ? NSColor(white: 0.32, alpha: 1) : Self.couleurs[montre[0] == 1 ? 0 : 2]).setFill()
        NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5)).fill()
    }
}

final class VueJauge: VueNiveau {
    private static let total = 70
    private static func crans(_ v: Float) -> Int { Int((Course.position(lineaire: v) * Double(total)).rounded()) }
    private static let ambre = Int(Course.position(-12) * Double(total)), rouge = Int(Course.position(-3) * Double(total))
    private static let vives = couleurs.map(\.cgColor), eteintes = vives.map { $0.copy(alpha: 0.11)! }
    override fileprivate func lire() -> [Int] { voies.flatMap { [Self.crans(niveaux.valeurs[$0]), Self.crans(niveaux.tenues[$0])] } }
    override func draw(_ r: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let l = voies.count == 2 ? 5.0 : 9.0, x0 = voies.count == 2 ? 0.0 : 1.0
        let pas = (bounds.height - Bouton.haut) / Double(Self.total)
        for k in voies.indices {
            let haut = montre[k * 2], crete = montre[k * 2 + 1]
            for i in 0..<Self.total {
                let zone = i >= Self.rouge ? 2 : i >= Self.ambre ? 1 : 0
                c.setFillColor(i < haut || (crete > 1 && i == crete - 1) ? Self.vives[zone] : Self.eteintes[zone])
                c.fill(CGRect(x: x0 + Double(k) * 6, y: Bouton.haut / 2 + Double(i) * pas, width: l, height: pas - 1))
            }
        }
    }
}

// MARK: Colonne de droite

struct Lateral: View {
    @EnvironmentObject var carte: Carte
    @Binding var paire: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 7) {
                titre("Écoute au casque 1")
                rapide("Écoute directe", "Entrées 1 à 4, sans retard", "headphones") { $0 = $0.ecouteDirecte() }
                rapide("Avec un logiciel", "Pour Live : le son du Mac seul", "desktopcomputer") { $0 = $0.ecouteLogiciel() }
            }
            aussiSurLeMac
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    titre("Scènes")
                    Spacer()
                    Button {
                        carte.scenes.append(SceneGardee(nom: "Scène \(carte.scenes.count + 1)", mixage: carte.mixage))
                    } label: { Image(systemName: "plus").font(.system(size: 11, weight: .bold)).frame(width: 24, height: 20).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help("Enregistrer le mixage actuel").accessibilityLabel("Enregistrer une scène")
                }
                if carte.scenes.isEmpty {
                    Text("Cliquez sur + pour garder le mixage actuel et le retrouver d'un clic.")
                        .font(.system(size: 11)).foregroundColor(Teinte.discret).fixedSize(horizontal: false, vertical: true)
                } else {
                    ScrollView { VStack(spacing: 3) { ForEach(carte.scenes) { ligne($0) } } }.frame(maxHeight: 190).fixedSize(horizontal: false, vertical: carte.scenes.count < 7)
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 7) {
                titre("État")
                info("Fréquence mesurée", carte.etat.actif ? "\(Int(carte.etat.frequenceReelle.rounded())) Hz" : "Au repos")
                info("Paquets perdus", "\(carte.etat.perdus)", alerte: carte.etat.perdus > 0)
                info("Reprises", "\(carte.etat.reprises)", alerte: carte.etat.reprises > 0)
                if carte.etat.refuses > 0 { info("Réglages refusés", "\(carte.etat.refuses)", alerte: true) }
                info("Pilote", carte.versionInstallee ?? "Absent")
                if carte.miseAJour { Button("Mettre à jour le pilote") { carte.installerPilote() }.controlSize(.small).disabled(carte.installation) }
            }
        }
        .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Teinte.panneau)
        .overlay(alignment: .leading) { Rectangle().fill(Teinte.bord).frame(width: 1) }
    }
    private var aussiSurLeMac: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { carte.ensembleActif }, set: { _ in carte.basculerEnsemble() })) {
                HStack { Text("Aussi sur le Mac").font(.system(size: 12, weight: .semibold)); Spacer() }
            }
            .toggleStyle(.switch).controlSize(.small).tint(Teinte.bleu)
            .help("Envoie le son au casque de la carte et au Mac en même temps. L'app doit rester ouverte.")
            if carte.sorties.count > 1 {
                Picker("Sortie", selection: Binding(get: { carte.sortieRetenue?.uid ?? "" }, set: { carte.sortieVoulue = $0 })) {
                    ForEach(carte.sorties) { Text($0.nom).tag($0.uid) }
                }.labelsHidden().controlSize(.small)
            } else {
                Text(carte.sortieRetenue?.nom ?? "Aucune sortie").font(.system(size: 10.5)).foregroundColor(Teinte.discret).lineLimit(1)
            }
            if let v = carte.volumeMac {
                HStack(spacing: 7) {
                    Image(systemName: "speaker.wave.1.fill").font(.system(size: 10)).foregroundColor(Teinte.discret)
                    Slider(value: Binding(get: { Double(v) }, set: { carte.reglerVolume(Float($0)) }), in: 0...1).controlSize(.small).tint(Teinte.bleu)
                        .accessibilityLabel("Volume du Mac")
                    Text("\(Int((v * 100).rounded())) %").font(.system(size: 10)).monospacedDigit().foregroundColor(Teinte.discret).frame(width: 32, alignment: .trailing)
                }
            }
            if carte.ensembleActif {
                Text("Avec un micro, baissez ce volume : le son peut siffler.").font(.system(size: 10)).foregroundColor(Teinte.discret).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10).background(RoundedRectangle(cornerRadius: 7).fill(Teinte.tranche)).overlay(RoundedRectangle(cornerRadius: 7).stroke(Teinte.bord))
    }
    private func titre(_ t: String) -> some View { Text(t).font(.system(size: 11.5, weight: .semibold)).foregroundColor(Teinte.discret) }
    private func rapide(_ t: String, _ d: String, _ i: String, _ f: @escaping (inout Mixage) -> Void) -> some View {
        var vise = carte.mixage; f(&vise)
        let actif = vise == carte.mixage
        return Button { paire = 0; carte.changer(f) } label: {
            HStack(spacing: 9) {
                Image(systemName: i).font(.system(size: 14)).frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(t).font(.system(size: 12, weight: .semibold))
                    Text(d).font(.system(size: 10)).foregroundColor(actif ? .black.opacity(0.65) : Teinte.discret)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9).frame(height: 42).foregroundColor(actif ? .black : Teinte.texte)
            .background(RoundedRectangle(cornerRadius: 7).fill(actif ? Teinte.ambre : Teinte.touche)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(actif ? .isSelected : [])
    }
    private func ligne(_ s: SceneGardee) -> some View {
        let actif = s.mixage == carte.mixage
        return HStack(spacing: 4) {
            Button { carte.changer { $0 = s.mixage } } label: {
                Image(systemName: actif ? "checkmark.circle.fill" : "play.circle").font(.system(size: 14)).foregroundColor(actif ? Teinte.ambre : Teinte.texte)
                    .frame(width: 24, height: 28).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Rappeler cette scène").accessibilityLabel("Rappeler \(s.nom)")
            Champ(texte: s.nom, clics: 2, police: .system(size: 12, weight: .medium), cote: .leading) { n in
                if let i = carte.scenes.firstIndex(where: { $0.id == s.id }), !n.trimmingCharacters(in: .whitespaces).isEmpty { carte.scenes[i].nom = String(n.prefix(24)) }
            }.help("Double-cliquez pour renommer.")
            Menu {
                Button("Remplacer par le mixage actuel") { if let i = carte.scenes.firstIndex(where: { $0.id == s.id }) { carte.scenes[i].mixage = carte.mixage } }
                Button("Supprimer", role: .destructive) { carte.scenes.removeAll { $0.id == s.id } }
            } label: { Image(systemName: "ellipsis") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(Teinte.discret).frame(width: 24).accessibilityLabel("Options de \(s.nom)")
        }
        .frame(height: 28).background(RoundedRectangle(cornerRadius: 6).fill(Teinte.tranche))
    }
    private func info(_ t: String, _ v: String, alerte: Bool = false) -> some View {
        HStack { Text(t).foregroundColor(Teinte.discret); Spacer(); Text(v).monospacedDigit().foregroundColor(alerte ? Teinte.ambre : Teinte.texte) }
            .font(.system(size: 11.5))
    }
}

struct Accueil: View {
    @EnvironmentObject var carte: Carte
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: carte.situation == .debranchee && !carte.aInstaller ? "cable.connector" : "arrow.down.circle")
                .font(.system(size: 46, weight: .light)).foregroundColor(Teinte.ambre)
            Text(titre).font(.system(size: 21, weight: .semibold))
            Text(texte).font(.system(size: 13.5)).foregroundColor(Teinte.discret).multilineTextAlignment(.center).frame(width: 440)
            if carte.situation != .debranchee || carte.miseAJour || carte.aInstaller {
                Button { carte.installerPilote() } label: {
                    HStack(spacing: 8) {
                        if carte.installation { ProgressView().controlSize(.small) }
                        Text(carte.installation ? "Installation…" : carte.aInstaller ? "Installer" : "Installer le pilote \(carte.versionFournie ?? "")").font(.system(size: 14, weight: .semibold))
                    }
                    .padding(.horizontal, 20).frame(height: 38).foregroundColor(.black)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Teinte.ambre))
                }
                .buttonStyle(.plain).disabled(carte.installation).padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var titre: String {
        if carte.aInstaller { return "Installer Fast Track Ultra" }
        switch carte.situation {
        case .debranchee: return "Branchez la carte au Mac"
        case .piloteAbsent: return "Installez le pilote pour commencer"
        default: return "Une mise à jour du pilote est nécessaire"
        }
    }
    private var texte: String {
        carte.aInstaller ? "Le pilote de la carte et cette app vont être installés sur votre Mac. Enregistrez vos projets et quittez vos logiciels de musique : macOS demande votre mot de passe, puis le son peut se couper une seconde."
            : carte.situation == .debranchee ? "Son voyant bleu doit s'allumer. Le réglage s'affiche dès que le Mac la voit."
            : "Enregistrez vos projets et quittez vos logiciels de musique. Le Mac demande votre mot de passe, puis le son se coupe une seconde."
    }
}
