// Ce que l'app exécute, avec le mot de passe demandé par macOS, pour s'installer ou retirer le pilote.
import Foundation

struct Installation {
    static let identifiant = "fr.sebus.fasttrackultra.app"
    var app: String                         // l'app ouverte, qui contient le pilote
    var racine = ""                         // un dossier d'essai ; vide pour le vrai Mac
    var uid = getuid()

    var pilote: String { racine + "/Library/Audio/Plug-Ins/HAL/FastTrackUltra.driver" }
    var destination: String { racine + "/Applications/Fast Track Ultra.app" }

    static func info(_ chemin: String, _ cle: String) -> String? {
        NSDictionary(contentsOfFile: chemin + "/Contents/Info.plist")?[cle] as? String
    }
    static func version(_ chemin: String) -> String? { info(chemin, "CFBundleShortVersionString") }
    /// Vrai si `a` est absent ou plus ancien que `b`.
    static func depasse(_ a: String?, par b: String?) -> Bool {
        guard let b else { return false }
        return a.map { $0.compare(b, options: .numeric) == .orderedAscending } ?? true
    }

    /// L'app est ouverte depuis l'image disque, ou déplacée par macOS dans un dossier provisoire.
    static func provisoire(_ chemin: String) -> Bool { chemin.hasPrefix("/Volumes/") || chemin.contains("/AppTranslocation/") }

    var poserPilote: Bool { Self.depasse(Self.version(pilote), par: Self.version(app + "/Contents/Resources/FastTrackUltra.driver")) }
    /// Une autre app du même nom n'est jamais remplacée, ni une version plus récente de celle-ci.
    var placeLibre: Bool { !FileManager.default.fileExists(atPath: destination) || Self.info(destination, "CFBundleIdentifier") == Self.identifiant }
    var poserApp: Bool { placeLibre && !Self.depasse(Self.version(app), par: Self.version(destination)) }

    static func cite(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Copie à côté, contrôle la signature de la copie, puis remplace : une copie ratée laisse l'ancienne version en place.
    private func poser(_ source: String, _ cible: String, _ proprietaire: String) -> [String] {
        let neuf = Self.cite(cible + ".nouveau"), c = Self.cite(cible)
        return ["/bin/rm -rf \(neuf)", "/usr/bin/ditto --noqtn \(Self.cite(source)) \(neuf)", "/usr/bin/codesign --verify --strict \(neuf)"]
            + (racine.isEmpty ? ["/usr/sbin/chown -R \(proprietaire) \(neuf)"] : [])
            + ["/bin/rm -rf \(c)", "/bin/mv \(neuf) \(c)"]
    }
    func commande(pilote avecPilote: Bool, app avecApp: Bool) -> String {
        var c: [String] = []
        if avecApp { c += poser(app, destination, "\(uid):admin") }
        if avecPilote {
            c += poser(app + "/Contents/Resources/FastTrackUltra.driver", pilote, "root:wheel")
            if racine.isEmpty { c.append("/usr/bin/killall coreaudiod") }
        }
        return c.joined(separator: " && ")
    }
    var retrait: String { "/bin/rm -rf \(Self.cite(pilote))" + (racine.isEmpty ? " && /usr/bin/killall coreaudiod" : "") }

    static func avecMotDePasse(_ c: String, _ invite: String) -> String {
        func texte(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        return "do shell script \(texte(c)) with administrator privileges with prompt \(texte(invite))"
    }
}
