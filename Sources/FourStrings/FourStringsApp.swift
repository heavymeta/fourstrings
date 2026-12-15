import SwiftUI
import AppKit

@main
struct FourStringsApp: App {
    @StateObject private var model = AppModel()

    init() {
        // Launched from a bare binary or a hand-made bundle: make sure we behave like a regular app.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("Four Strings: Phase 0 lab") {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 1100, minHeight: 720)
                .onAppear {
                    NSApplication.shared.activate(ignoringOtherApps: true)
                    model.start()
                }
        }
    }
}
