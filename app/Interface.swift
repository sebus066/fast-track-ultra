// La console : en-tête, choix de la sortie, tranches, pied de page.
import SwiftUI

enum Teinte {
    static let fond = Color(white: 0.085), panneau = Color(white: 0.125), tranche = Color(white: 0.155), creux = Color(white: 0.05)
    static let bord = Color(white: 0.24), texte = Color(white: 0.93), discret = Color(white: 0.62)
    static let ambre = Color(red: 1, green: 0.69, blue: 0.18), vert = Color(red: 0.25, green: 0.82, blue: 0.5)
    static let rouge = Color(red: 1, green: 0.36, blue: 0.3), ivoire = Color(red: 0.93, green: 0.91, blue: 0.85)
}

struct Console: View {
    @EnvironmentObject var carte: Carte
    @State private var paire = 0
    var body: some View {
        VStack(spacing: 0) {
            Entete()
            if carte.situation == .prete { Mixage(paire: $paire) } else { Accueil() }
            Pied()
        }
        .frame(width: 1080, height: 690)
        .background(Teinte.fond).foregroundColor(Teinte.texte)
        .preferredColorScheme(.dark).tint(Teinte.ambre)
        .alert("Fast Track Ultra", isPresented: Binding(get: { carte.message != nil }, set: { if !$0 { carte.message = nil } })) {
            Button("OK") {}
        } message: { Text(carte.message ?? "") }
    }
}

struct Entete: View {
    @EnvironmentObject var carte: Carte
    private var prete: Bool { carte.situation == .prete }
    var body: some View {
        HStack(spacing: 22) {
            VStack(alignment: .leading, spacing: 5) {
                Text("FAST TRACK ULTRA").font(.system(size: 19, weight: .heavy)).tracking(1.5)
                HStack(spacing: 7) {
                    Circle().fill(prete ? Teinte.vert : Teinte.rouge).frame(width: 8, height: 8)
                    Text(titre).font(.system(size: 12)).foregroundColor(Teinte.discret)
                }
            }
            Spacer()
            if prete {
                Bloc("Fréquence") {
                    Picker("Fréquence", selection: Binding(get: { carte.frequence }, set: { carte.changerFrequence($0) })) {
                        ForEach([44100.0, 48000, 88200, 96000], id: \.self) { Text(Self.khz($0)).tag($0) }
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(width: 250)
                }
                .help("Fermez d'abord vos logiciels de musique, ou réglez-y la même fréquence.")
                Bloc("Son du Mac") {
                    HStack(spacing: 6) {
                        Bascule("Sortie", carte.sortieMac) { carte.choisir(sortie: true) }
                            .help("Le Mac joue par la carte. Pour revenir en arrière : Réglages Système > Son.")
                        Bascule("Entrée", carte.entreeMac) { carte.choisir(sortie: false) }
                            .help("Le Mac enregistre par la carte.")
                    }
                }
            }
        }
        .padding(.horizontal, 26).padding(.top, 30).padding(.bottom, 16)
        .background(Teinte.panneau)
        .overlay(alignment: .bottom) { Rectangle().fill(Teinte.bord).frame(height: 1) }
    }
    static func khz(_ h: Double) -> String { h == 44100 ? "44,1" : h == 88200 ? "88,2" : "\(Int(h / 1000)) kHz" }
    private var titre: String {
        switch carte.situation {
        case .prete: return "Carte connectée"
        case .debranchee: return "Carte débranchée"
        case .piloteAbsent: return "Pilote non installé"
        case .piloteAncien: return "Pilote à mettre à jour"
        }
    }
}

struct Bloc<C: View>: View {
    let titre: String, contenu: C
    init(_ t: String, @ViewBuilder _ c: () -> C) { titre = t; contenu = c() }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(titre).font(.system(size: 11, weight: .medium)).foregroundColor(Teinte.discret)
            contenu
        }
    }
}

struct Bascule: View {
    let titre: String, active: Bool, action: () -> Void
    init(_ t: String, _ a: Bool, _ f: @escaping () -> Void) { titre = t; active = a; action = f }
    var body: some View {
        Button(action: action) {
            Text(titre).font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12).frame(height: 24)
                .foregroundColor(active ? .black : Teinte.texte)
                .background(RoundedRectangle(cornerRadius: 6).fill(active ? Teinte.ambre : Color(white: 0.22)))
        }
        .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct Mixage: View {
    @EnvironmentObject var carte: Carte
    @Binding var paire: Int
    private let sorties = [("Casque 1", "Sorties 1-2"), ("Casque 2", "Sorties 3-4"), ("Sorties 5-6", "Ligne"), ("S/PDIF", "Sortie numérique")]
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                ForEach(0..<4) { i in
                    Button { paire = i } label: {
                        VStack(spacing: 1) {
                            Text(sorties[i].0).font(.system(size: 13, weight: .semibold))
                            Text(sorties[i].1).font(.system(size: 10.5)).foregroundColor(paire == i ? .black.opacity(0.65) : Teinte.discret)
                        }
                        .frame(width: 118, height: 42)
                        .foregroundColor(paire == i ? .black : Teinte.texte)
                        .background(RoundedRectangle(cornerRadius: 8).fill(paire == i ? Teinte.ambre : Teinte.panneau))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(paire == i ? .clear : Teinte.bord))
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(paire == i ? .isSelected : [])
                }
                Spacer()
                Bloc("Écoute directe au casque 1") {
                    HStack(spacing: 6) {
                        Bascule("Deux écouteurs", ecoute == 0) { carte.regler(carte.table.avecEntrees(centrees: true)); paire = 0 }
                            .help("Entrées 1 à 4 au centre du casque 1, sans retard. Remplace le réglage des entrées sur toutes les sorties.")
                        Bascule("Coupée", ecoute == 1) { carte.regler(carte.table.avecEntrees(centrees: false)) }
                            .help("Aucune entrée vers les sorties : à choisir pour s'entendre à travers Ableton Live.")
                    }
                }
            }
            HStack(alignment: .top, spacing: 18) {
                groupe("Entrées de la carte", Tranche.entrees)
                groupe("Son du Mac", Tranche.mac)
            }
        }
        .padding(.horizontal, 26).padding(.vertical, 16).frame(maxHeight: .infinity, alignment: .top)
    }
    private var ecoute: Int? {
        carte.table == carte.table.avecEntrees(centrees: true) ? 0 : carte.table == carte.table.avecEntrees(centrees: false) ? 1 : nil
    }
    private func groupe(_ titre: String, _ t: [Tranche]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titre).font(.system(size: 12, weight: .semibold)).foregroundColor(Teinte.discret)
            HStack(spacing: 6) { ForEach(t) { VueTranche(tranche: $0, paire: paire).id("\(paire)-\($0.id)") } }
        }
    }
}

struct VueTranche: View {
    @EnvironmentObject var carte: Carte
    let tranche: Tranche, paire: Int
    @State private var avantCoupure = Reglage(db: 0, pan: 0)    // la carte ne garde rien d'une voie coupée
    @State private var geste: Reglage?          // pendant un geste : la position exacte du curseur

    private var reglage: Reglage { geste ?? tranche.reglage(carte.table, paire) }
    private var inconnu: Bool { tranche.inconnu(carte.table, paire) }
    private func poser(_ r: Reglage) {
        geste = r
        var t = carte.table; tranche.appliquer(r, &t, paire); carte.regler(t)
    }

    var body: some View {
        let r = reglage
        VStack(spacing: 9) {
            VStack(spacing: 1) {
                Text(tranche.nom).font(.system(size: tranche.nom.count > 4 ? 11.5 : 16, weight: .bold)).frame(height: 20)
                Text(tranche.detail).font(.system(size: 9.5)).foregroundColor(Teinte.discret).lineLimit(1).fixedSize()
            }
            Molette(pan: r.pan, active: r.db != nil) { poser(Reglage(db: r.db, pan: $0)) } fin: { geste = nil }
            HStack(spacing: 7) {
                Curseur(db: r.db) { poser(Reglage(db: $0, pan: r.pan)) } fin: { geste = nil }
                    .accessibilityLabel("Niveau \(tranche.nom)")
                Jauge(voies: tranche.sources)
            }
            .frame(height: 262)
            Text(inconnu ? "?" : r.db.map { $0 > -0.05 ? "0 dB" : String(format: "%.1f dB", $0).replacingOccurrences(of: ".", with: ",") } ?? "Coupé")
                .font(.system(size: 11, weight: .medium)).monospacedDigit().frame(height: 15)
                .foregroundColor(r.db == nil ? Teinte.discret : Teinte.texte)
                .help(inconnu ? "La carte ne permet pas de lire son réglage d'origine. Bougez le curseur pour le fixer." : "")
            Button {
                if r.db != nil { avantCoupure = r; poser(Reglage(db: nil, pan: 0)) } else { poser(avantCoupure) }
                geste = nil
            } label: {
                Image(systemName: r.db == nil ? "speaker.slash.fill" : "speaker.wave.2.fill").font(.system(size: 12))
                    .frame(width: 46, height: 24)
                    .foregroundColor(r.db == nil && !inconnu ? .white : Teinte.texte)
                    .background(RoundedRectangle(cornerRadius: 6).fill(r.db == nil && !inconnu ? Teinte.rouge.opacity(0.75) : Color(white: 0.24)))
            }
            .buttonStyle(.plain).help(r.db == nil ? "Rétablir le son" : "Couper le son")
            .accessibilityLabel((r.db == nil ? "Rétablir " : "Couper ") + tranche.nom)
        }
        .padding(.vertical, 11).frame(width: 79)
        .background(RoundedRectangle(cornerRadius: 9).fill(Teinte.tranche))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Teinte.bord.opacity(0.7)))
    }
}

/// Panoramique : glisser vers le haut ou le bas, double-clic pour recentrer.
struct Molette: View {
    let pan: Double, active: Bool, changer: (Double) -> Void, fin: () -> Void
    @State private var depart: Double?
    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                Circle().stroke(Teinte.creux, lineWidth: 4)
                Circle().trim(from: 0, to: abs(pan) * 0.375).stroke(Teinte.ambre, style: StrokeStyle(lineWidth: 4, lineCap: .butt))
                    .rotationEffect(.degrees(-90)).scaleEffect(x: pan < 0 ? -1 : 1)
                Circle().fill(LinearGradient(colors: [Color(white: 0.42), Color(white: 0.2)], startPoint: .top, endPoint: .bottom)).padding(4)
                Capsule().fill(Teinte.ivoire).frame(width: 2.5, height: 10).offset(y: -8).rotationEffect(.degrees(pan * 135))
            }
            .frame(width: 36, height: 36).contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 1).onChanged { g in
                let d = depart ?? pan; depart = d
                let v = max(-1, min(1, d + Double(g.translation.width - g.translation.height) / 110))
                changer(abs(v) < 0.05 ? 0 : v)
            }.onEnded { _ in depart = nil; fin() })
            .onTapGesture(count: 2) { changer(0); fin() }
            .disabled(!active)
            Text(abs(pan) < 0.01 ? "Centre" : "\(Int((abs(pan) * 100).rounded())) \(pan < 0 ? "G" : "D")")
                .font(.system(size: 10)).monospacedDigit().foregroundColor(Teinte.discret)
        }
        .opacity(active ? 1 : 0.4)
        .help("Gauche et droite. Glissez pour tourner, double-cliquez pour recentrer.")
        .accessibilityElement().accessibilityLabel("Panoramique").accessibilityValue("\(Int(pan * 100))")
        .accessibilityAdjustableAction { d in changer(max(-1, min(1, pan + (d == .increment ? 0.1 : -0.1)))); fin() }
    }
}

/// Curseur de niveau : glisser le bouton, double-clic pour revenir à 0 dB.
struct Curseur: View {
    let db: Double?, changer: (Double?) -> Void, fin: () -> Void
    @State private var depart: Double?
    private let bouton = 30.0
    var body: some View {
        GeometryReader { g in
            let course = Double(g.size.height) - bouton, x = Course.position(db)
            ZStack(alignment: .bottom) {
                ForEach([0.0, -6, -12, -24, -40], id: \.self) { d in
                    Rectangle().fill(Color(white: d == 0 ? 0.55 : 0.32)).frame(width: 24, height: 1)
                        .offset(y: CGFloat(-bouton / 2 - course * Course.position(d)))
                }
                Capsule().fill(Teinte.creux).frame(width: 5)
                Capsule().fill(Teinte.ambre.opacity(0.85)).frame(width: 5, height: CGFloat(bouton / 2 + course * x)).opacity(db == nil ? 0 : 1)
                RoundedRectangle(cornerRadius: 4)
                    .fill(LinearGradient(colors: [Color(white: 0.98), Teinte.ivoire, Color(white: 0.6)], startPoint: .top, endPoint: .bottom))
                    .overlay(Rectangle().fill(Color(white: 0.15)).frame(height: 2))
                    .frame(width: 30, height: bouton).shadow(color: .black.opacity(0.6), radius: 3, y: 2)
                    .opacity(db == nil ? 0.55 : 1)
                    .offset(y: CGFloat(-course * x))
            }
            .frame(maxWidth: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2).onChanged { e in
                let d = depart ?? x; depart = d
                changer(Course.db(max(0, min(1, d - Double(e.translation.height) / course))))
            }.onEnded { _ in depart = nil; fin() })
            .onTapGesture(count: 2) { changer(0); fin() }
        }
        .frame(width: 32)
        .help("Glissez pour régler, double-cliquez pour 0 dB.")
        .accessibilityElement().accessibilityValue(db.map { "\(Int($0)) décibels" } ?? "Coupé")
        .accessibilityAdjustableAction { d in changer(Course.db(max(0, min(1, Course.position(db) + (d == .increment ? 0.05 : -0.05))))); fin() }
    }
}

/// Niveau d'une ou deux voies, avec repère de crête et témoin de saturation (cliquer pour l'éteindre).
/// Dessiné par AppKit : SwiftUI refait la mise en page à chaque battement et charge trop le processeur.
struct Jauge: NSViewRepresentable {
    @EnvironmentObject var carte: Carte
    let voies: [Int]
    func makeNSView(context: Context) -> VueJauge { VueJauge(voies, carte.niveaux) }
    func updateNSView(_ v: VueJauge, context: Context) {}
    func sizeThatFits(_ p: ProposedViewSize, nsView: VueJauge, context: Context) -> CGSize? { CGSize(width: 14, height: p.height ?? 262) }
}

final class VueJauge: NSView {
    private static let total = 62
    private static func crans(_ v: Float) -> Int { Int((Course.position(lineaire: v) * Double(total)).rounded()) }
    private static let ambre = Int(Course.position(-12) * Double(total)), rouge = Int(Course.position(-3) * Double(total))
    private static let teintes = [Teinte.vert, Teinte.ambre, Teinte.rouge].map { NSColor($0).cgColor }
    private static let eteintes = teintes.map { $0.copy(alpha: 0.1)! }
    private static let creux = NSColor(Teinte.creux).cgColor
    private let voies: [Int], niveaux: Niveaux
    private var montre: [Int] = []

    init(_ v: [Int], _ n: Niveaux) {
        voies = v; niveaux = n
        super.init(frame: .zero)
        wantsLayer = true; toolTip = "Le témoin du haut s'allume quand le son sature. Cliquez pour l'éteindre."
        n.jauges.add(self); actualiser()
    }
    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) { niveaux.oublierSaturation(voies) }
    override var mouseDownCanMoveWindow: Bool { false }

    /// Ne redessine que si un cran change.
    func actualiser() {
        let n = voies.flatMap { [Self.crans(niveaux.valeurs[$0]), Self.crans(niveaux.tenues[$0]), niveaux.satures[$0] ? 1 : 0] }
        if n != montre { montre = n; needsDisplay = true }
    }
    override func draw(_ r: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let l = voies.count == 2 ? 6.0 : 10.0, x0 = voies.count == 2 ? 0.0 : 2.0
        let sature = voies.indices.contains { montre[$0 * 3 + 2] == 1 }
        c.setFillColor(sature ? Self.teintes[2] : Self.creux)
        c.addPath(CGPath(roundedRect: CGRect(x: 0, y: bounds.height - 8, width: 14, height: 8), cornerWidth: 2, cornerHeight: 2, transform: nil)); c.fillPath()
        let pas = (bounds.height - 11) / Double(Self.total)
        for k in voies.indices {
            let haut = montre[k * 3], crete = montre[k * 3 + 1]
            for i in 0..<Self.total {
                let zone = i >= Self.rouge ? 2 : i >= Self.ambre ? 1 : 0
                c.setFillColor(i < haut || (crete > 1 && i == crete - 1) ? Self.teintes[zone] : Self.eteintes[zone])
                c.fill(CGRect(x: x0 + Double(k) * 8, y: Double(i) * pas, width: l, height: pas - 1.2))
            }
        }
    }
}

struct Accueil: View {
    @EnvironmentObject var carte: Carte
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: carte.situation == .debranchee ? "cable.connector" : "arrow.down.circle")
                .font(.system(size: 46, weight: .light)).foregroundColor(Teinte.ambre)
            Text(titre).font(.system(size: 21, weight: .semibold))
            Text(texte).font(.system(size: 13.5)).foregroundColor(Teinte.discret).multilineTextAlignment(.center).frame(width: 440)
            if carte.situation != .debranchee || carte.miseAJour {
                Button { carte.installerPilote() } label: {
                    HStack(spacing: 8) {
                        if carte.installation { ProgressView().controlSize(.small) }
                        Text(carte.installation ? "Installation…" : "Installer le pilote \(carte.versionFournie ?? "")").font(.system(size: 14, weight: .semibold))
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
        switch carte.situation {
        case .debranchee: return "Branchez la carte au Mac"
        case .piloteAbsent: return "Installez le pilote pour commencer"
        default: return "Une mise à jour du pilote est nécessaire"
        }
    }
    private var texte: String {
        carte.situation == .debranchee ? "Son voyant bleu doit s'allumer. Le réglage s'affiche dès que le Mac la voit."
            : "Enregistrez vos projets et quittez vos logiciels de musique. Le Mac demande votre mot de passe, puis le son se coupe une seconde."
    }
}

struct Pied: View {
    @EnvironmentObject var carte: Carte
    var body: some View {
        HStack(spacing: 24) {
            if carte.situation == .prete {
                info("Fréquence mesurée", carte.etat.actif ? "\(Int(carte.etat.frequenceReelle.rounded())) Hz" : "au repos")
                info("Paquets perdus", "\(carte.etat.perdus)", alerte: carte.etat.perdus > 0)
                info("Reprises", "\(carte.etat.reprises)", alerte: carte.etat.reprises > 0)
                if carte.etat.refuses > 0 { info("Réglages refusés", "\(carte.etat.refuses)", alerte: true) }
            }
            Spacer()
            if carte.situation == .prete && carte.miseAJour {
                Button("Mettre à jour le pilote") { carte.installerPilote() }.controlSize(.small)
            }
            info("Pilote", carte.versionInstallee ?? "absent")
        }
        .padding(.horizontal, 26).frame(height: 36)
        .background(Teinte.panneau)
        .overlay(alignment: .top) { Rectangle().fill(Teinte.bord).frame(height: 1) }
    }
    private func info(_ t: String, _ v: String, alerte: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(t).foregroundColor(Teinte.discret)
            Text(v).monospacedDigit().foregroundColor(alerte ? Teinte.ambre : Teinte.texte)
        }.font(.system(size: 11.5))
    }
}
