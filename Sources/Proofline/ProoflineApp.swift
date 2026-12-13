import AppKit
import SwiftUI

@main
struct ProoflineApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = ProofModel()

    var body: some Scene {
        Window("Proofline", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 880, minHeight: 520)
        }
        .defaultSize(width: 1100, height: 700)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Lets `swift run` and Xcode show a normal window with a Dock icon.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
