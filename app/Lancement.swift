import SwiftUI

final class Delegue: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { MainActor.assumeIsolated { Carte.courante?.couperEnsemble() } }
}

struct AppCarte: App {
    @NSApplicationDelegateAdaptor(Delegue.self) var delegue
    @StateObject var carte = Carte(demo: CommandLine.arguments.contains("--demo"))
    var body: some Scene {
        Window("Fast Track Ultra", id: "console") {
            Console().environmentObject(carte)
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { n in
                    if let f = n.object as? NSWindow, f.contentView != nil, !(f is NSPanel) { carte.visible(f.occlusionState.contains(.visible)) }
                }
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1200, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) {
                Button("Retirer le pilote…") {
                    let a = NSAlert(); a.messageText = "Retirer le pilote de la Fast Track Ultra ?"
                    a.informativeText = "La carte ne fonctionnera plus avec ce Mac tant que le pilote n'est pas réinstallé. Quittez d'abord vos logiciels de musique."
                    a.addButton(withTitle: "Annuler"); a.addButton(withTitle: "Retirer le pilote")
                    if a.runModal() == .alertSecondButtonReturn { carte.retirerPilote() }
                }.disabled(carte.versionInstallee == nil || carte.installation)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Annuler le réglage") { carte.annuler() }.keyboardShortcut("z").disabled(!carte.historique.peutAnnuler)
                Button("Rétablir le réglage") { carte.retablir() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!carte.historique.peutRetablir)
            }
        }
    }
}

@main struct Lancement {
    @MainActor static func main() {
        #if ESSAI
        essayerInterface()
        #else
        AppCarte.main()
        #endif
    }
}
