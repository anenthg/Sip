import AppKit
import SwiftUI

@main
struct SipApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var engine = ReminderEngine()

    var body: some Scene {
        MenuBarExtra {
            MenuView(engine: engine, wifi: engine.wifi) {
                SettingsWindow.shared.show(engine: engine)
            }
        } label: {
            MenuBarLabel(engine: engine)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

struct MenuBarLabel: View {
    @ObservedObject var engine: ReminderEngine

    var body: some View {
        // No TimelineView here: inside a MenuBarExtra label it re-renders endlessly and the icon never appears.
        if engine.config.showCountdown, let mins = engine.minutesLeft {
            Text("💧\(mins)m")
        } else {
            Image(systemName: engine.status.isArmed ? "drop.fill" : "drop")
        }
    }
}

/// A plain NSWindow hosting the settings form; SwiftUI's Settings scene is awkward to open from an accessory app.
@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()
    private var window: NSWindow?

    func show(engine: ReminderEngine) {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(engine: engine, wifi: engine.wifi))
            let w = NSWindow(contentViewController: host)
            w.title = "Sip Settings"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
