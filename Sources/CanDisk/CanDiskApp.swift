import AppKit
import SwiftUI

@main
struct CanDiskApp: App {
    @NSApplicationDelegateAdaptor(CanDiskAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("CanDisk") {
            DiskMapWindow()
                .frame(minWidth: 980, minHeight: 620)
        }
        .defaultSize(width: 1160, height: 760)
        .defaultPosition(.center)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unifiedCompact)
    }
}

final class CanDiskAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
}
