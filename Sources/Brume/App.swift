import AppKit
import SwiftUI

struct BrumeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene {
        WindowGroup("Brume") { ContentView(store: .shared).frame(minWidth: 1240, minHeight: 860) }.windowStyle(.hiddenTitleBar)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.regular); if ProcessInfo.processInfo.environment["BRUME_MUTE"] == nil { NSApp.activate(ignoringOtherApps: true) }   // un essai muet reste derrière
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { Store.shared.key($0) ? nil : $0 }
        // Le champ de recherche ne doit pas prendre le clavier au lancement.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.keyWindow?.makeFirstResponder(nil) }
    }
    func applicationWillTerminate(_ n: Notification) { Store.shared.quit() }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
}
