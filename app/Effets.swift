// Page Effets : réverbération et écho, au casque de la carte, sur le Mac ou les deux.
import SwiftUI

struct Effets: View {
    @EnvironmentObject var carte: Carte
    private var e: Effet { carte.mixage.effet }
    private func changer(geste: Bool = false, _ f: (inout Effet) -> Void) { carte.changer(geste: geste) { f(&$0.effet) } }

    var body: some View {
        if carte.effetsPossibles { page } else { ancien }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Toggle("", isOn: Binding(get: { e.actif }, set: { v in changer { $0.actif = v } })).labelsHidden().toggleStyle(.switch).tint(Teinte.ambre)
                    .accessibilityLabel("Effet")
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.actif ? "Effet allumé" : "Effet éteint").font(.system(size: 15, weight: .semibold))
                    Text(e.surMac && !carte.ensembleActif ? "Pour l'entendre sur le Mac, allumez « Aussi sur le Mac », à droite." : "Pour s'écouter : l'effet n'est pas enregistré dans les logiciels.")
                        .font(.system(size: 12)).foregroundColor(e.surMac && !carte.ensembleActif ? Teinte.ambre : Teinte.discret)
                }
                Spacer()
                Text("Entendre l'effet sur").font(.system(size: 12)).foregroundColor(Teinte.discret)
                Choix(valeurs: [0, 1, 2], actif: e.surCasque && e.surMac ? 2 : e.surMac ? 1 : 0, nom: { ["Casque", "Mac", "Les deux"][$0] }, largeur: 74) { v in
                    changer { $0.surCasque = v != 1; $0.surMac = v != 0 }
                }
            }
            HStack(alignment: .top, spacing: 14) {
                famille("Réverbération", 0..<6, "Prolonge le son, comme dans une pièce.")
                famille("Écho", 6..<8, "Répète le son.")
            }
            HStack(spacing: 14) {
                reglage("Volume", "Force de l'effet", \.volume)
                reglage("Durée", e.repete ? "Temps entre deux répétitions" : "Longueur de la réverbération", \.duree)
                reglage("Répétitions", "Pour le retard et l'écho", \.repetition).disabled(!e.repete).opacity(e.repete ? 1 : 0.4)
            }
            HStack(alignment: .top, spacing: 14) {
                bloc("Ce qui passe dans l'effet", "Une voie coupée dans Mixage passe encore ici. Mac 1-2 à 7-8 : casque seulement.", Teinte.ambre) {
                    HStack(spacing: 4) { ForEach(Tranche.toutes) { t in
                        VoieEffet(nom: carte.nom(t), db: e.envois[t.id], couleur: t.stereo ? Teinte.bleu : Teinte.ambre, sources: t.sources) { v, g in changer(geste: g) { $0.envois[t.id] = v } }
                    } }
                }
                bloc("Où on l'entend", "Dosage par sortie.", Teinte.vert) {
                    HStack(spacing: 4) {
                        ForEach(0..<2) { i in
                            VoieEffet(nom: "Casque \(i + 1)", db: e.retours[i], couleur: Teinte.vert, sources: nil, entendue: e.surCasque) { v, g in changer(geste: g) { $0.retours[i] = v } }
                        }
                        VoieEffet(nom: "Mac", db: e.mac, couleur: Teinte.vert, sources: nil, entendue: e.surMac) { v, g in changer(geste: g) { $0.mac = v } }
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 18).padding(.vertical, 14).frame(width: 964)
    }

    private func famille(_ titre: String, _ p: Range<Int>, _ aide: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(titre).font(.system(size: 12, weight: .semibold))
                Text(aide).font(.system(size: 11)).foregroundColor(Teinte.discret)
            }.lineLimit(1).fixedSize()
            HStack(spacing: 5) { ForEach(Array(p), id: \.self) { i in
                let on = e.programme == i
                Button { changer { $0.programme = i } } label: {
                    Text(Effet.programmes[i]).font(.system(size: 12.5, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 34)
                        .foregroundColor(on ? .black : Teinte.texte)
                        .background(RoundedRectangle(cornerRadius: 7).fill(on ? Teinte.ambre.opacity(e.actif ? 1 : 0.55) : Teinte.touche)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            } }
        }
        .frame(width: CGFloat(p.count) * 114 - 6)
    }

    private func reglage(_ titre: String, _ aide: String, _ c: WritableKeyPath<Effet, Int>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(titre).font(.system(size: 12, weight: .semibold))
                Text(aide).font(.system(size: 11)).foregroundColor(Teinte.discret).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(Int((Double(e[keyPath: c]) / 1.27).rounded())) %").font(.system(size: 12, weight: .semibold)).monospacedDigit()
            }
            Slider(value: Binding(get: { Double(e[keyPath: c]) }, set: { v in changer(geste: true) { $0[keyPath: c] = Int(v.rounded()) } }), in: 0...127) { if !$0 { carte.finGeste() } }
                .controlSize(.small).tint(Teinte.ambre).accessibilityLabel(titre)
        }
        .padding(11).background(RoundedRectangle(cornerRadius: 7).fill(Teinte.tranche)).overlay(RoundedRectangle(cornerRadius: 7).stroke(Teinte.bord))
    }

    private func bloc<C: View>(_ titre: String, _ aide: String, _ couleur: Color, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            VStack(alignment: .leading, spacing: 2) {
                Text(titre).font(.system(size: 12, weight: .semibold)).foregroundColor(couleur)
                Text(aide).font(.system(size: 11)).foregroundColor(Teinte.discret).lineLimit(1)
            }
            c()
        }
    }

    private var ancien: some View {
        VStack(spacing: 12) {
            Image(systemName: "waveform.path").font(.system(size: 40, weight: .light)).foregroundColor(Teinte.ambre)
            Text("Mettez à jour le pilote pour régler l'effet").font(.system(size: 18, weight: .semibold))
            Text("Enregistrez vos projets et quittez vos logiciels de musique, puis cliquez sur « Mettre à jour le pilote », en bas à droite.")
                .font(.system(size: 13)).foregroundColor(Teinte.discret).multilineTextAlignment(.center).frame(width: 420)
        }
        .frame(width: 964).frame(maxHeight: .infinity)
    }
}

/// Un curseur vertical avec son nom et sa valeur.
struct VoieEffet: View {
    @EnvironmentObject var carte: Carte
    let nom: String, db: Double?, couleur: Color, sources: [Int]?
    var entendue = true
    let changer: (Double?, Bool) -> Void
    var body: some View {
        VStack(spacing: 7) {
            Text(nom).font(.system(size: 10.5, weight: .semibold)).lineLimit(1).frame(height: 14)
            HStack(spacing: 3) {
                Curseur(db: db, audible: carte.mixage.effet.actif && entendue, couleur: couleur) { changer($0, true) } fin: { carte.finGeste() }
                    .accessibilityLabel("Effet, \(nom)")
                if let sources { Jauge(voies: sources) }
            }
            .frame(maxHeight: .infinity)
            Champ(texte: Decibels.texte(db), clics: 1, police: .system(size: 11, weight: .semibold).monospacedDigit()) {
                if let d = Decibels.lire($0) { changer(d, false) }
            }
            .frame(height: 20).background(RoundedRectangle(cornerRadius: 4).fill(Teinte.creux))
        }
        .padding(.horizontal, 3).padding(.vertical, 8).frame(width: 56)
        .background(RoundedRectangle(cornerRadius: 7).fill(Teinte.tranche)).overlay(RoundedRectangle(cornerRadius: 7).stroke(Teinte.bord))
        .opacity(entendue ? 1 : 0.45)
    }
}
