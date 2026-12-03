import AppKit
import SwiftUI

extension Notification.Name {
    /// Posted when something else (like the Settings window) is opening, so the popup should close.
    static let quickboardClosePopover = Notification.Name("quickboardClosePopover")
}

/// Brings this menu bar app to the front so its windows can take focus.
@MainActor
func bringAppToFront() {
    if #available(macOS 14.0, *) {
        NSApp.activate()
    } else {
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// Opens (and re-opens) the Settings window.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show() {
        NotificationCenter.default.post(name: .quickboardClosePopover, object: nil)

        if window == nil {
            let newWindow = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            newWindow.title = "quickboard Settings"
            newWindow.isReleasedWhenClosed = false
            newWindow.center()
            window = newWindow
        }
        bringAppToFront()
        window?.makeKeyAndOrderFront(nil)
    }
}

/// Placeholder content. Put the real options here.
struct SettingsView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Settings")
                .font(.title2.bold())
            Text("Nothing to configure yet.")
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 360, height: 180, alignment: .topLeading)
    }
}
