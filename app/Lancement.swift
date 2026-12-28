import SwiftUI

final class Delegue: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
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
        .commands { CommandGroup(replacing: .newItem) {} }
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
