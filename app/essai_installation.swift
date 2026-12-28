// Essaie l'installation dans un dossier à part : le vrai Mac n'est pas touché.
import Foundation

@main struct Essai {
    static func main() {
        var fautes = 0
        func verifier(_ q: String, _ ok: Bool) { print(ok ? "  ok     " : "  FAUTE  ", q); if !ok { fautes += 1 } }
        func lancer(_ c: String) -> Int32 {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", c]
            p.standardError = Pipe(); try! p.run(); p.waitUntilExit(); return p.terminationStatus
        }
        let f = FileManager.default, racine = NSTemporaryDirectory() + "essai d'installation \(getpid())"
        defer { try? f.removeItem(atPath: racine) }
        for d in ["/Applications", "/Library/Audio/Plug-Ins/HAL"] { try! f.createDirectory(atPath: racine + d, withIntermediateDirectories: true) }
        let app = CommandLine.arguments[1], i = Installation(app: app, racine: racine)
        func changer(_ chemin: String, _ cle: String, _ v: String) {
            let p = chemin + "/Contents/Info.plist", d = NSMutableDictionary(contentsOfFile: p)!; d[cle] = v; d.write(toFile: p, atomically: true)
        }
        func signe(_ c: String) -> Bool { lancer("/usr/bin/codesign --verify --strict --deep " + Installation.cite(c)) == 0 }

        verifier("Mac vierge : l'app et le pilote sont a poser", i.poserPilote && i.poserApp)
        verifier("l'installation reussit, meme avec une apostrophe dans le chemin", lancer(i.commande(pilote: true, app: true)) == 0)
        verifier("l'app et le pilote sont la, signatures intactes", signe(i.destination) && signe(i.pilote))
        verifier("rien de provisoire ne traine", !f.fileExists(atPath: i.pilote + ".nouveau") && !f.fileExists(atPath: i.destination + ".nouveau"))
        verifier("pilote deja a jour : il n'est pas repose", !i.poserPilote && i.poserApp)
        changer(i.pilote, "CFBundleShortVersionString", "0.1.3")
        verifier("ancien pilote : mise a jour demandee", i.poserPilote && lancer(i.commande(pilote: true, app: false)) == 0 && !i.poserPilote && signe(i.pilote))
        changer(i.pilote, "CFBundleShortVersionString", "9.0"); changer(i.destination, "CFBundleShortVersionString", "9.0")
        verifier("version plus recente : rien n'est remplace", !i.poserPilote && !i.poserApp)
        changer(i.destination, "CFBundleIdentifier", "autre.app")
        verifier("une autre app du meme nom est respectee", !i.placeLibre && !i.poserApp)

        let casse = racine + "/abimee.app"
        _ = lancer("/usr/bin/ditto " + Installation.cite(app) + " " + Installation.cite(casse)); changer(casse, "CFBundleShortVersionString", "9.9")
        let j = Installation(app: casse, racine: racine)
        verifier("une app abimee est refusee et l'installee reste", lancer(j.commande(pilote: false, app: true)) != 0 && Installation.info(i.destination, "CFBundleIdentifier") == "autre.app")
        verifier("le retrait enleve le pilote", lancer(i.retrait) == 0 && !f.fileExists(atPath: i.pilote))
        verifier("image disque reconnue, dossier normal non", Installation.provisoire("/Volumes/Fast Track Ultra/Fast Track Ultra.app") && !Installation.provisoire("/Applications/Fast Track Ultra.app"))
        verifier("texte pour macOS bien protege", Installation.avecMotDePasse("a \"b\" \\c", "d").contains("\"a \\\"b\\\" \\\\c\""))
        print("\(fautes) faute(s)"); exit(fautes == 0 ? 0 : 1)
    }
}
