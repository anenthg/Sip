import SwiftUI

struct MenuView: View {
    @ObservedObject var engine: ReminderEngine
    @ObservedObject var wifi: WiFiMonitor
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            progress
            Divider()
            actions
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 290)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: statusIcon)
                .font(.title2)
                .foregroundStyle(engine.status.isArmed ? .blue : .secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(statusTitle).font(.headline)
                Text(networkLine).font(.caption).foregroundStyle(.secondary)
                if wifi.ssidHidden {
                    Button("Allow Location to read Wi-Fi name…") { requestLocation() }
                        .buttonStyle(.link).font(.caption)
                }
            }
        }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Today").font(.subheadline.weight(.medium))
                Spacer()
                Text("\(formatML(engine.intakeML)) / \(formatML(engine.config.dailyGoalML))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: min(Double(engine.intakeML), Double(engine.config.dailyGoalML)),
                         total: Double(max(engine.config.dailyGoalML, 1)))
                .tint(engine.intakeML >= engine.config.dailyGoalML ? .green : .blue)
            Text("\(engine.remindersToday) reminder\(engine.remindersToday == 1 ? "" : "s") today")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button {
                    engine.logSip()
                } label: {
                    Label("I drank \(engine.config.sipSizeML) ml", systemImage: "drop.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Button { engine.undoSip() } label: { Image(systemName: "arrow.uturn.backward") }
                    .controlSize(.large)
                    .help("Undo last sip")
                    .disabled(engine.intakeML == 0)
            }
            HStack {
                Button("Snooze 10m") { engine.snooze(minutes: 10) }
                    .disabled(!engine.status.isArmed)
                Menu("Pause") {
                    Button("For 1 hour") { engine.pause(for: 3600) }
                    Button("For 2 hours") { engine.pause(for: 7200) }
                    Button("Until tomorrow") { engine.pause(for: nil) }
                }
                .fixedSize()
                if case .paused = engine.status {
                    Button("Resume") { engine.resume() }
                }
            }
            .controlSize(.small)
            Toggle("Reminders on", isOn: $engine.config.enabled)
                .toggleStyle(.switch).controlSize(.small)
        }
    }

    private var footer: some View {
        HStack {
            Button("Settings…", action: openSettings)
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
        }
        .buttonStyle(.borderless)
        .font(.callout)
    }

    // MARK: - Text

    private var statusIcon: String {
        switch engine.status {
        case .armed: "drop.fill"
        case .paused, .disabled: "pause.circle"
        case .outsideHours: "moon.zzz"
        case .notHome, .atHome: "house"
        case .locked: "lock"
        }
    }

    private var statusTitle: String {
        switch engine.status {
        case .disabled: return "Reminders off"
        case .paused(let until): return "Paused until \(until.formatted(date: .omitted, time: .shortened))"
        case .outsideHours: return "Outside active hours"
        case .notHome: return "Not at home — quiet"
        case .atHome: return "At home — quiet"
        case .locked: return "Screen locked — quiet"
        case .armed:
            let mins = engine.minutesLeft ?? 0
            return mins <= 0 ? "Sip now" : "Next sip in \(mins) min"
        }
    }

    private var networkLine: String {
        if !wifi.wifiPoweredOn { return "Wi-Fi off" }
        if let ssid = wifi.ssid {
            return engine.config.isHome(ssid: ssid) ? "On \(ssid) (home)" : "On \(ssid)"
        }
        return wifi.locationAuthorized ? "Not connected to Wi-Fi" : "Wi-Fi name hidden by macOS"
    }

    private func requestLocation() {
        if wifi.authorization == .notDetermined {
            NSApp.activate(ignoringOtherApps: true)
            wifi.requestPermission()
        } else {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!)
        }
    }
}

func formatML(_ ml: Int) -> String {
    ml >= 1000 ? String(format: "%.1f L", Double(ml) / 1000) : "\(ml) ml"
}
