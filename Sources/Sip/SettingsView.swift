import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var engine: ReminderEngine
    @ObservedObject var wifi: WiFiMonitor
    @State private var newSSID = ""
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    private var config: Binding<Config> { $engine.config }

    var body: some View {
        Form {
            Section("Schedule") {
                Stepper(value: config.intervalMinutes, in: 5...180, step: 5) {
                    LabeledContent("Remind every", value: "\(engine.config.intervalMinutes) min")
                }
                HStack {
                    DatePicker("Active from", selection: minutesBinding(\.activeStart), displayedComponents: .hourAndMinute)
                    DatePicker("to", selection: minutesBinding(\.activeEnd), displayedComponents: .hourAndMinute)
                }
                LabeledContent("Days") { dayPicker }
                Toggle("Stay quiet while the screen is locked", isOn: config.skipWhenLocked)
            }

            Section {
                Picker("Remind me", selection: config.locationMode) {
                    ForEach(LocationMode.allCases) { Text($0.label).tag($0) }
                }
                ForEach(engine.config.homeSSIDs, id: \.self) { ssid in
                    HStack {
                        Image(systemName: "house.fill").foregroundStyle(.secondary)
                        Text(ssid)
                        if ssid.caseInsensitiveCompare(wifi.ssid ?? "") == .orderedSame {
                            Text("connected").font(.caption).foregroundStyle(.green)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            engine.config.homeSSIDs.removeAll { $0 == ssid }
                        } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
                HStack {
                    TextField("Add network name", text: $newSSID)
                        .onSubmit(addSSID)
                    Button("Add", action: addSSID).disabled(newSSID.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let current = wifi.ssid, !engine.config.isHome(ssid: current) {
                    Button("Use current network “\(current)” as home") { engine.addCurrentNetworkAsHome() }
                }
                if wifi.ssidHidden {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text("macOS hides the Wi-Fi name until Sip has Location access.")
                            .font(.caption)
                        Spacer()
                        Button("Grant…") { grantLocation() }
                    }
                }
            } header: {
                Text("Home network")
            } footer: {
                Text("Sip only uses Location permission to read the Wi-Fi name. It never reads or stores where you are.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Sound") {
                Picker("Sound", selection: config.sound) {
                    ForEach(SoundChoice.allCases) { Text($0.label).tag($0.rawValue) }
                }
                if engine.config.sound == SoundChoice.custom.rawValue {
                    HStack {
                        Text(engine.config.customSoundPath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "No file chosen")
                            .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Choose…", action: chooseSound)
                    }
                }
                HStack {
                    Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                    Slider(value: config.volume, in: 0...1)
                    Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                    Button("Test") { engine.testSound() }
                }
                Toggle("Also show a notification banner", isOn: config.showNotification)
            }

            Section("Hydration goal") {
                Stepper(value: config.sipSizeML, in: 50...1000, step: 25) {
                    LabeledContent("One sip / glass", value: "\(engine.config.sipSizeML) ml")
                }
                Stepper(value: config.dailyGoalML, in: 1000...6000, step: 250) {
                    LabeledContent("Daily goal", value: formatML(engine.config.dailyGoalML))
                }
                Text(goalHint).font(.caption).foregroundStyle(.secondary)
            }

            Section("General") {
                Toggle("Show countdown in menu bar", isOn: config.showCountdown)
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in setLaunchAtLogin(on) }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .frame(minHeight: 560)
    }

    // MARK: - Pieces

    private var dayPicker: some View {
        let symbols = Calendar.current.veryShortWeekdaySymbols
        let first = Calendar.current.firstWeekday
        let order = (0..<7).map { (first - 1 + $0) % 7 + 1 }
        return HStack(spacing: 4) {
            ForEach(order, id: \.self) { day in
                let on = engine.config.activeDays.contains(day)
                Button(symbols[day - 1]) {
                    if on { engine.config.activeDays.remove(day) } else { engine.config.activeDays.insert(day) }
                }
                .buttonStyle(.borderless)
                .frame(width: 24, height: 24)
                .background(on ? Color.accentColor : Color.secondary.opacity(0.15), in: Circle())
                .foregroundStyle(on ? .white : .primary)
            }
        }
    }

    private var goalHint: String {
        let windowMinutes: Int = {
            let s = engine.config.activeStart, e = engine.config.activeEnd
            return e > s ? e - s : 24 * 60 - s + e
        }()
        let reminders = max(windowMinutes / max(engine.config.intervalMinutes, 1), 1)
        let perReminder = engine.config.dailyGoalML / reminders
        return "About \(reminders) reminders a day, so roughly \(perReminder) ml each time hits your goal. With creatine, 3–4 L a day is a common target."
    }

    private func minutesBinding(_ key: WritableKeyPath<Config, Int>) -> Binding<Date> {
        Binding {
            Calendar.current.startOfDay(for: Date()).addingTimeInterval(TimeInterval(engine.config[keyPath: key] * 60))
        } set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            engine.config[keyPath: key] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
    }

    private func addSSID() {
        let s = newSSID.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, !engine.config.isHome(ssid: s) else { return }
        engine.config.homeSSIDs.append(s)
        newSSID = ""
    }

    private func chooseSound() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            engine.config.customSoundPath = url.path
            engine.testSound()
        }
    }

    private func grantLocation() {
        if wifi.authorization == .notDetermined {
            wifi.requestPermission()
        } else {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!)
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Couldn't change login item: \(error.localizedDescription). Move Sip to /Applications and try again."
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
