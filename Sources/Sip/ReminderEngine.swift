import AppKit
import Combine
import Foundation
import UserNotifications

/// Why a reminder is (or isn't) armed right now. Shown in the menu.
enum Status: Equatable {
    case disabled
    case paused(until: Date)
    case outsideHours
    case notHome(ssid: String?)
    case atHome // for "away only" mode
    case locked
    case armed(next: Date)

    var isArmed: Bool { if case .armed = self { return true } else { return false } }
}

@MainActor
final class ReminderEngine: ObservableObject {
    @Published var config: Config { didSet { if config != oldValue { ConfigStore.save(config); tick() } } }
    @Published private(set) var status: Status = .disabled
    @Published private(set) var intakeML = 0
    @Published private(set) var lastSip: Date?
    @Published private(set) var remindersToday = 0
    /// Whole minutes until the next reminder, refreshed by tick(). Nil when not armed.
    @Published private(set) var minutesLeft: Int?

    let wifi = WiFiMonitor()
    private let player = SoundPlayer()
    private var timer: Timer?
    private var screenLocked = false
    private var pausedUntil: Date?
    /// When the conditions last became true; the interval counts from here or from the last reminder.
    private var eligibleSince: Date?
    private var lastReminder: Date?
    private var bag = Set<AnyCancellable>()

    private let defaults = UserDefaults.standard

    init() {
        config = ConfigStore.load()
        loadIntake()
        observeSystem()
        wifi.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.tick() }
        }.store(in: &bag)

        let t = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()

        if !wifi.locationAuthorized && wifi.authorization == .notDetermined {
            wifi.requestPermission()
        }
    }

    // MARK: - Core loop

    func tick(now: Date = Date()) {
        wifi.refresh()
        rollDayIfNeeded(now)

        defer { updateMinutesLeft(now) }
        let blocker = currentBlocker(now)
        if let blocker {
            eligibleSince = nil
            if status != blocker { status = blocker }
            return
        }

        if eligibleSince == nil { eligibleSince = now }
        let anchor = max(lastReminder ?? .distantPast, eligibleSince!)
        let due = anchor.addingTimeInterval(TimeInterval(config.intervalMinutes * 60))
        if now >= due {
            fire(now)
            status = .armed(next: now.addingTimeInterval(TimeInterval(config.intervalMinutes * 60)))
        } else if status != .armed(next: due) {
            status = .armed(next: due)
        }
    }

    private func updateMinutesLeft(_ now: Date) {
        var mins: Int?
        if case .armed(let next) = status { mins = max(0, Int(ceil(next.timeIntervalSince(now) / 60))) }
        if mins != minutesLeft { minutesLeft = mins }
    }

    private func currentBlocker(_ now: Date) -> Status? {
        if !config.enabled { return .disabled }
        if let p = pausedUntil {
            if now < p { return .paused(until: p) }
            pausedUntil = nil
        }
        if config.skipWhenLocked && screenLocked { return .locked }
        if !config.isWithinActiveHours(now) { return .outsideHours }
        let home = config.isHome(ssid: wifi.ssid)
        switch config.locationMode {
        case .everywhere: break
        case .homeOnly: if !home { return .notHome(ssid: wifi.ssid) }
        case .awayOnly: if home { return .atHome }
        }
        return nil
    }

    private func fire(_ now: Date) {
        lastReminder = now
        remindersToday += 1
        saveIntake()
        player.play(config)
        if config.showNotification { postNotification() }
    }

    // MARK: - User actions

    func logSip(_ ml: Int? = nil) {
        intakeML += ml ?? config.sipSizeML
        lastSip = Date()
        lastReminder = Date() // drinking resets the countdown
        saveIntake()
        tick()
    }

    func undoSip() {
        intakeML = max(0, intakeML - config.sipSizeML)
        saveIntake()
    }

    func snooze(minutes: Int) {
        // Next reminder in `minutes`, regardless of the normal interval.
        let now = Date()
        lastReminder = now.addingTimeInterval(TimeInterval(minutes * 60 - config.intervalMinutes * 60))
        eligibleSince = min(eligibleSince ?? now, lastReminder!)
        tick()
    }

    func pause(for interval: TimeInterval?) {
        if let interval {
            pausedUntil = Date().addingTimeInterval(interval)
        } else {
            // Until the start of tomorrow's active window.
            let cal = Calendar.current
            let tomorrow = cal.startOfDay(for: cal.date(byAdding: .day, value: 1, to: Date())!)
            pausedUntil = tomorrow.addingTimeInterval(TimeInterval(config.activeStart * 60))
        }
        tick()
    }

    func resume() {
        pausedUntil = nil
        tick()
    }

    func testSound() { player.play(config) }

    func addCurrentNetworkAsHome() {
        guard let ssid = wifi.ssid, !config.isHome(ssid: ssid) else { return }
        config.homeSSIDs.append(ssid)
    }

    // MARK: - System events

    private func observeSystem() {
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenLocked = true; self?.tick() }
        }
        dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenLocked = false; self?.tick() }
        }
        let wnc = NSWorkspace.shared.notificationCenter
        wnc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.eligibleSince = nil }
        }
        wnc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func postNotification() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Time for a sip 💧"
            content.body = "Staying hydrated keeps creatine working for you."
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    // MARK: - Daily intake persistence

    private var todayKey: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private func loadIntake() {
        guard defaults.string(forKey: "intake.day") == todayKey else { return }
        intakeML = defaults.integer(forKey: "intake.ml")
        remindersToday = defaults.integer(forKey: "intake.reminders")
    }

    private func saveIntake() {
        defaults.set(todayKey, forKey: "intake.day")
        defaults.set(intakeML, forKey: "intake.ml")
        defaults.set(remindersToday, forKey: "intake.reminders")
    }

    private func rollDayIfNeeded(_ now: Date) {
        guard defaults.string(forKey: "intake.day") != todayKey else { return }
        intakeML = 0
        remindersToday = 0
        lastSip = nil
        saveIntake()
    }
}
