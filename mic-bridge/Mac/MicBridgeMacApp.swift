import Combine
import SwiftUI

@main
struct MicBridgeMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // All UI lives in the status bar menu; no window scene needed.
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let receiver = AudioReceiver()
    private var cancellable: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "mic.slash", accessibilityDescription: "MicBridge")

        rebuildMenu()

        cancellable = receiver.$state.sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.rebuildMenu()
            }
        }

        receiver.start()
    }

    private func rebuildMenu() {
        let menu = NSMenu()

        let statusLabel: String
        let symbolName: String
        switch receiver.state {
        case .idle:
            statusLabel = "Idle"
            symbolName = "mic.slash"
        case .waitingForPhone:
            statusLabel = "Waiting for iPhone…"
            symbolName = "mic.slash"
        case .receiving:
            statusLabel = "Receiving from iPhone"
            symbolName = "mic.fill"
        case .error(let message):
            statusLabel = "Error: \(message)"
            symbolName = "exclamationmark.triangle"
        }

        statusItem.button?.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "MicBridge")

        let statusMenuItem = NSMenuItem(title: statusLabel, action: nil, keyEquivalent: "")
        statusMenuItem.isEnabled = false
        menu.addItem(statusMenuItem)

        menu.addItem(.separator())

        let reminderItem = NSMenuItem(title: "Select \"BlackHole 2ch\" as the mic in Slack/Zoom", action: nil, keyEquivalent: "")
        reminderItem.isEnabled = false
        menu.addItem(reminderItem)

        menu.addItem(.separator())

        menu.addItem(NSMenuItem(title: "Restart Listener", action: #selector(restartListener), keyEquivalent: "r"))
        menu.addItem(NSMenuItem(title: "Quit MicBridge", action: #selector(quit), keyEquivalent: "q"))

        for item in menu.items {
            item.target = self
        }

        statusItem.menu = menu
    }

    @objc private func restartListener() {
        receiver.stop()
        receiver.start()
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }
}
