// L'arrière de la carte, prise par prise, et la grille qui relie les sources aux sorties.
import SwiftUI

enum Prise: Hashable { case sortie(Int), entree(Int), spdif, midi, usb, alimentation, insert }

struct Prises: View {
    @EnvironmentObject var carte: Carte
    @Binding var paire: Int
    let regler: () -> Void
    @State private var choisie = Prise.sortie(0)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 7) {
                titre("Arrière de la carte")
                arriere
            }
            VStack(alignment: .leading, spacing: 7) {
                HStack { titre("Liaisons"); Spacer(); Text("Un clic relie ou coupe. Le niveau se règle dans Mixage.").font(.system(size: 11)).foregroundColor(Teinte.discret) }
                grille
            }
            Detail(prise: $choisie, paire: $paire, midi: carte.midi, regler: regler)
        }
        .padding(.horizontal, 18).padding(.vertical, 14).frame(width: 964, alignment: .leading)
    }
    private func titre(_ t: String) -> some View { Text(t).font(.system(size: 11.5, weight: .semibold)).foregroundColor(Teinte.discret) }

    // MARK: Le dessin, dans l'ordre réel des prises

    private var arriere: some View {
        HStack(spacing: 0) {
            bloc(120, "48V  Power  5V DC") {
                HStack(spacing: 13) {
                    RoundedRectangle(cornerRadius: 2).fill(Teinte.creux).frame(width: 22, height: 12).overlay(alignment: .leading) { Rectangle().fill(Color(white: 0.32)).frame(width: 9, height: 8).padding(2) }
                    Circle().fill(Teinte.ivoire).frame(width: 22, height: 22)
                    RoundedRectangle(cornerRadius: 2).fill(Teinte.creux).frame(width: 16, height: 20).overlay(Circle().fill(Color(white: 0.45)).frame(width: 5, height: 5))
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle()).modifier(Touche(.alimentation, $choisie, "Alimentation"))
            }
            filet
            bloc(222, "Outputs") {
                HStack(spacing: 8) { ForEach([2, 1, 0], id: \.self) { p in
                    VStack(spacing: 9) { jack("\(p * 2 + 1)", sortie(p, 0)); jack("\(p * 2 + 2)", sortie(p, 1)) }
                        .padding(5).modifier(Touche(.sortie(p), $choisie, "Sorties \(p * 2 + 1) et \(p * 2 + 2)"))
                } }
            }
            filet
            bloc(64, "USB") {
                RoundedRectangle(cornerRadius: 3).fill(Teinte.ivoire).frame(width: 26, height: 46)
                    .overlay(RoundedRectangle(cornerRadius: 1).stroke(Color(white: 0.55)).padding(7))
                    .padding(8).modifier(Touche(.usb, $choisie, "USB"))
            }
            filet
            bloc(158, "MIDI Out  In") {
                HStack(spacing: 14) { din; din }.padding(8).modifier(Touche(.midi, $choisie, "MIDI"))
            }
            filet
            bloc(72, "S/PDIF") {
                VStack(spacing: 13) { cinch; cinch }.padding(7)
                    .overlay(alignment: .topTrailing) { Voyant(sources: [(6, 1), (7, 1)]).frame(width: 7, height: 7).padding(4) }
                    .modifier(Touche(.spdif, $choisie, "S/PDIF"))
            }
            filet
            bloc(210, "Inputs") {
                VStack(spacing: 0) { ForEach([1, 0], id: \.self) { h in
                    HStack(spacing: 5) { ForEach([5, 3, 1], id: \.self) { k in
                        let e = k - h
                        jack("\(e + 1)", [(e, 1)]).padding(4).modifier(Touche(.entree(e), $choisie, carte.nom(Tranche.entrees[e])))
                    } }
                } }
            }
            filet
            bloc(76, "Inserts") {
                VStack(spacing: 9) { jack("1", nil); jack("2", nil) }.padding(5).modifier(Touche(.insert, $choisie, "Inserts"))
            }
        }
        .frame(width: 928, height: 160)
        .background(RoundedRectangle(cornerRadius: 12).fill(LinearGradient(colors: [Color(red: 0.2, green: 0.195, blue: 0.19), Color(red: 0.155, green: 0.15, blue: 0.147)], startPoint: .top, endPoint: .bottom)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.black, lineWidth: 5)).overlay(RoundedRectangle(cornerRadius: 12).stroke(Teinte.bord))
    }
    private var filet: some View { Rectangle().fill(Teinte.ivoire.opacity(0.45)).frame(width: 1, height: 120) }
    private func bloc<C: View>(_ l: CGFloat, _ nom: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(spacing: 2) { c().frame(maxHeight: .infinity); Text(nom).font(.system(size: 9.5, weight: .medium)).foregroundColor(Teinte.ivoire.opacity(0.75)) }
            .padding(.vertical, 9).frame(width: l)
    }
    /// Ce qui sort par une voie : chaque source, avec son gain.
    private func sortie(_ p: Int, _ cote: Int) -> [(Int, Float)] {
        let t = carte.mixage.table
        return (0..<16).compactMap { let g = Recopie.gain(t[p * 2 + cote, $0]); return g > 0 ? ($0, g) : nil }
    }
    private func jack(_ n: String, _ s: [(Int, Float)]?) -> some View {
        Circle().fill(RadialGradient(colors: [.black, .black, Color(white: 0.13), Color(white: 0.3)], center: .center, startRadius: 0, endRadius: 20))
            .overlay(Circle().stroke(Color.black.opacity(0.7), lineWidth: 1)).frame(width: 37, height: 37)
            .overlay(alignment: .topLeading) {
                Text(n).font(.system(size: 9, weight: .bold)).foregroundColor(.black).frame(width: 13, height: 13).background(Circle().fill(Teinte.ivoire)).offset(x: -5, y: -3)
            }
            .overlay(alignment: .topTrailing) { if let s { Voyant(sources: s).frame(width: 7, height: 7).offset(x: 3) } }
            .frame(width: 48)
    }
    private var din: some View {
        Circle().fill(Color(white: 0.06)).frame(width: 50, height: 50).overlay(Circle().stroke(Color(white: 0.3), lineWidth: 1.5))
            .overlay { ForEach(0..<5) { i in Circle().fill(Color(white: 0.42)).frame(width: 4, height: 4).offset(y: -14).rotationEffect(.degrees(Double(i) * 45 - 90)) } }
    }
    private var cinch: some View {
        Circle().fill(Color(red: 0.93, green: 0.47, blue: 0.16)).frame(width: 24, height: 24).overlay(Circle().fill(.black).frame(width: 7, height: 7))
            .overlay(Circle().stroke(Color(red: 0.86, green: 0.74, blue: 0.45), lineWidth: 3.5)).frame(width: 30, height: 30)
    }

    // MARK: La grille

    private var grille: some View {
        VStack(spacing: 3) {
            HStack(spacing: 3) {
                Color.clear.frame(width: 148, height: 16)
                ForEach(Tranche.toutes) { Text(carte.nom($0)).font(.system(size: 10, weight: .semibold)).lineLimit(1).foregroundColor($0.stereo ? Teinte.bleu : Teinte.ambre).frame(width: 62) }
            }
            ForEach(0..<4) { p in
                HStack(spacing: 3) {
                    let muette = carte.mixage.muettes.contains(p)
                    HStack(spacing: 6) {
                        Button { choisie = p == 3 ? .spdif : .sortie(p) } label: {
                            Text(Pupitre.sorties[p].0).font(.system(size: 12, weight: .semibold)).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Button { carte.changer { if muette { $0.muettes.remove(p) } else { $0.muettes.insert(p) } } } label: {
                            Text(muette ? "Coupée" : "Couper").font(.system(size: 10, weight: .semibold)).frame(width: 52, height: 20)
                                .foregroundColor(muette ? .black : Teinte.discret).background(RoundedRectangle(cornerRadius: 4).fill(muette ? Teinte.rouge : Teinte.touche)).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(muette ? "Rétablir \(Pupitre.sorties[p].0)" : "Couper \(Pupitre.sorties[p].0)")
                    }.frame(width: 148)
                    ForEach(Tranche.toutes) { t in case_(p, t) }
                }
            }
        }
    }
    private func case_(_ p: Int, _ t: Tranche) -> some View {
        let v = carte.mixage.voies[p][t.id], on = carte.mixage.audible(p, t.id), c = t.stereo ? Teinte.bleu : Teinte.ambre
        return Button { carte.changer { $0.relier(p, t.id) } } label: {
            Text(v.origine ? "Usine" : on ? Decibels.texte(v.db) : "").font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                .foregroundColor(on ? .black : Teinte.discret).frame(width: 62, height: 36)
                .background(RoundedRectangle(cornerRadius: 4).fill(on && !v.origine ? c : Teinte.tranche)).overlay(RoundedRectangle(cornerRadius: 4).stroke(Teinte.bord)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("\(carte.nom(t)) vers \(Pupitre.sorties[p].0)").accessibilityValue(on ? "Reliée" : "Coupée")
    }
}

/// Rend une zone du dessin cliquable et l'entoure quand elle est choisie.
struct Touche: ViewModifier {
    let prise: Prise, nom: String
    @Binding var choisie: Prise
    @State private var survol = false
    init(_ p: Prise, _ c: Binding<Prise>, _ n: String) { prise = p; _choisie = c; nom = n }
    func body(content: Content) -> some View {
        let on = choisie == prise
        Button { choisie = prise } label: {
            content.contentShape(Rectangle()).background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(on ? 0.1 : survol ? 0.05 : 0)))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(on ? Teinte.ambre : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain).onHover { survol = $0 }.help(nom).accessibilityLabel(nom).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Voyant d'une prise : éteint, vert si un son passe, rouge s'il sature.
struct Voyant: NSViewRepresentable {
    @EnvironmentObject var carte: Carte
    let sources: [(Int, Float)]
    func makeNSView(context: Context) -> VueVoyant { VueVoyant(sources, carte.niveaux) }
    func updateNSView(_ v: VueVoyant, context: Context) { v.sources = sources; v.actualiser() }
}

// MARK: La prise choisie

struct Detail: View {
    @EnvironmentObject var carte: Carte
    @Binding var prise: Prise
    @Binding var paire: Int
    @ObservedObject var midi: Midi
    let regler: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            switch prise {
            case .sortie(let p): sortie(p)
            case .entree(let e): entree(e)
            case .spdif: sortie(3)
            case .midi: prisesMidi
            case .usb:
                tete("USB", "Relie la carte au Mac. Évitez les hubs sans alimentation.")
                ligne("Fréquence mesurée", carte.etat.actif ? "\(Int(carte.etat.frequenceReelle.rounded())) Hz" : "Au repos")
                ligne("Paquets perdus", "\(carte.etat.perdus)")
                ligne("Reprises après une coupure", "\(carte.etat.reprises)")
            case .alimentation:
                tete("Alimentation", "Ces réglages sont des boutons de la carte. Elle ne dit pas au Mac s'ils sont actifs.")
                note("bolt.fill", "Bloc secteur 5 V, 2 A", "Selon la notice M-Audio, il en faut un pour les entrées 3 à 6, les sorties 3 à 6 et la prise casque 2.")
                note("mic.fill", "Interrupteur 48 V", "Pour les micros statiques, sur les prises XLR. À laisser éteint avec un micro à ruban.")
            case .insert:
                tete("Inserts 1 et 2", "Pour brancher un effet externe après le préampli des entrées 1 et 2.")
                note("cable.connector", "Câble en Y", "Jack stéréo : la pointe envoie le son vers l'effet, l'anneau le ramène. Rien à régler sur le Mac.")
            }
            Spacer(minLength: 0)
        }
        .padding(14).frame(width: 928, alignment: .topLeading).frame(maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 9).fill(Teinte.panneau)).overlay(RoundedRectangle(cornerRadius: 9).stroke(Teinte.bord))
    }

    @ViewBuilder private func sortie(_ p: Int) -> some View {
        let muette = carte.mixage.muettes.contains(p)
        tete(p == 3 ? "S/PDIF" : "Sorties \(p * 2 + 1) et \(p * 2 + 2)", [
            "Pour des enceintes amplifiées. La prise casque 1 joue le même son. Le bouton Main de la façade règle ces deux sorties, pas le casque.",
            "La prise casque 2 joue le même son. Bloc secteur 5 V nécessaire.",
            "Pour un ampli ou un enregistreur. Bloc secteur 5 V nécessaire.",
            "Son numérique stéréo, en entrée et en sortie. L'entrée demande une synchronisation que le pilote ne gère pas encore : ne comptez pas dessus."][p])
        HStack(spacing: 8) {
            bouton("Régler le mélange", "slider.vertical.3") { paire = p; regler() }
            bouton(carte.essaiSortie == p ? "Bips en cours…" : "Essayer la sortie", "speaker.wave.2.fill") { carte.essayer(p) }
                .disabled(carte.essaiSortie != nil || muette).opacity(muette ? 0.4 : 1).help("Un bip à gauche, puis deux à droite, à faible niveau.")
            Menu {
                ForEach((0..<4).filter { $0 != p }, id: \.self) { q in Button(Pupitre.sorties[q].0) { carte.changer { $0.voies[p] = $0.voies[q] } } }
            } label: { Text("Copier le mélange de…") }.menuStyle(.borderlessButton).tint(Teinte.texte).fixedSize().padding(.horizontal, 12).frame(height: 28).background(RoundedRectangle(cornerRadius: 6).fill(Teinte.touche))
        }
        if muette { Text("Cette sortie est coupée dans la grille.").font(.system(size: 11.5)).foregroundColor(Teinte.rouge) }
    }

    @ViewBuilder private func entree(_ e: Int) -> some View {
        let t = Tranche.entrees[e]
        tete(carte.nom(t) == t.nom ? "Entrée ligne \(e + 1)" : "\(carte.nom(t)), entrée ligne \(e + 1)", "Pour un clavier, une table de mixage ou tout appareil à niveau ligne.")
        if e < 4 {
            note("switch.2", "Bouton Front / Rear de la voie \(e + 1)", "Sur Rear pour cette prise, sur Front pour la prise de façade. Baissez d'abord le gain Ch\(e + 1).")
        }
        if e > 1 { note("bolt.fill", "Bloc secteur 5 V nécessaire", "Sans lui, cette entrée reste muette.") }
        HStack(spacing: 8) {
            Text("Écouter dans").font(.system(size: 12)).foregroundColor(Teinte.discret)
            ForEach(0..<4) { p in Bascule(Pupitre.sorties[p].0, carte.mixage.audible(p, e)) { carte.changer { $0.relier(p, e) } } }
        }
    }

    @ViewBuilder private var prisesMidi: some View {
        tete("MIDI Out et In", "Le OUT d'un appareil va dans le IN de l'autre. Dans Live, choisissez « Fast Track Ultra ».")
        ligne("État", midi.presente ? "Prêtes" : "Non vues par macOS", alerte: !midi.presente)
        ligne("Dernier message reçu", midi.dernier ?? "Aucun pour l'instant")
        HStack(spacing: 8) {
            Text("Envoyer vers MIDI Out").font(.system(size: 12)).foregroundColor(Teinte.discret)
            Picker("Envoyer vers MIDI Out", selection: Binding(get: { midi.relie ?? 0 }, set: { midi.relier($0 == 0 ? nil : $0) })) {
                Text("Rien").tag(Int32(0))
                ForEach(midi.claviers) { Text($0.nom).tag($0.id) }
            }.labelsHidden().frame(width: 220).help("Ce que joue cet appareil part aussi par la prise ronde, tant que l'app est ouverte.")
            bouton("Note d'essai", "music.note") { midi.noteEssai() }
            bouton("Relâcher les notes", "stop.fill") { midi.silence() }
        }.disabled(!midi.presente)
    }

    private func tete(_ t: String, _ d: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(t).font(.system(size: 15, weight: .semibold))
            Text(d).font(.system(size: 12)).foregroundColor(Teinte.discret).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func ligne(_ t: String, _ v: String, alerte: Bool = false) -> some View {
        HStack { Text(t).foregroundColor(Teinte.discret).frame(width: 190, alignment: .leading); Text(v).monospacedDigit().foregroundColor(alerte ? Teinte.ambre : Teinte.texte) }.font(.system(size: 12))
    }
    private func note(_ i: String, _ t: String, _ d: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: i).font(.system(size: 12)).foregroundColor(Teinte.ambre).frame(width: 18)
            Text(t).font(.system(size: 12, weight: .semibold)) + Text("  \(d)").font(.system(size: 12)).foregroundColor(Teinte.discret)
        }.fixedSize(horizontal: false, vertical: true)
    }
    private func bouton(_ t: String, _ i: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            HStack(spacing: 6) { Image(systemName: i).font(.system(size: 11)); Text(t).font(.system(size: 12, weight: .semibold)) }
                .padding(.horizontal, 12).frame(height: 28).background(RoundedRectangle(cornerRadius: 6).fill(Teinte.touche)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
