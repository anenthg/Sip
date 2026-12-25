import Foundation

enum LocationMode: String, Codable, CaseIterable, Identifiable {
    case homeOnly, everywhere, awayOnly
    var id: String { rawValue }
    var label: String {
        switch self {
        case .homeOnly: "Only at home"
        case .everywhere: "Everywhere"
        case .awayOnly: "Only away from home"
        }
    }
}

/// All user-configurable settings. Persisted as JSON in UserDefaults.
struct Config: Codable, Equatable {
    var enabled = true
    var intervalMinutes = 30
    /// Minutes since midnight. If start > end the window wraps past midnight.
    var activeStart = 8 * 60
    var activeEnd = 22 * 60
    /// Calendar weekdays: 1 = Sunday … 7 = Saturday.
    var activeDays: Set<Int> = [1, 2, 3, 4, 5, 6, 7]

    var locationMode: LocationMode = .homeOnly
    var homeSSIDs: [String] = []

    var sound = SoundChoice.gulp.rawValue
    var customSoundPath: String?
    var volume = 0.6
    var showNotification = false

    var skipWhenLocked = true
    var showCountdown = true

    var sipSizeML = 150
    var dailyGoalML = 3500

    init() {}

    // Decode leniently so new fields added later don't wipe saved settings.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        intervalMinutes = try c.decodeIfPresent(Int.self, forKey: .intervalMinutes) ?? d.intervalMinutes
        activeStart = try c.decodeIfPresent(Int.self, forKey: .activeStart) ?? d.activeStart
        activeEnd = try c.decodeIfPresent(Int.self, forKey: .activeEnd) ?? d.activeEnd
        activeDays = try c.decodeIfPresent(Set<Int>.self, forKey: .activeDays) ?? d.activeDays
        locationMode = try c.decodeIfPresent(LocationMode.self, forKey: .locationMode) ?? d.locationMode
        homeSSIDs = try c.decodeIfPresent([String].self, forKey: .homeSSIDs) ?? d.homeSSIDs
        sound = try c.decodeIfPresent(String.self, forKey: .sound) ?? d.sound
        customSoundPath = try c.decodeIfPresent(String.self, forKey: .customSoundPath)
        volume = try c.decodeIfPresent(Double.self, forKey: .volume) ?? d.volume
        showNotification = try c.decodeIfPresent(Bool.self, forKey: .showNotification) ?? d.showNotification
        skipWhenLocked = try c.decodeIfPresent(Bool.self, forKey: .skipWhenLocked) ?? d.skipWhenLocked
        showCountdown = try c.decodeIfPresent(Bool.self, forKey: .showCountdown) ?? d.showCountdown
        sipSizeML = try c.decodeIfPresent(Int.self, forKey: .sipSizeML) ?? d.sipSizeML
        dailyGoalML = try c.decodeIfPresent(Int.self, forKey: .dailyGoalML) ?? d.dailyGoalML
    }

    func isWithinActiveHours(_ date: Date, calendar: Calendar = .current) -> Bool {
        let weekday = calendar.component(.weekday, from: date)
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        if activeStart == activeEnd { return activeDays.contains(weekday) }
        if activeStart < activeEnd {
            return activeDays.contains(weekday) && minute >= activeStart && minute < activeEnd
        }
        // Overnight window: the part after midnight belongs to the previous day.
        if minute >= activeStart { return activeDays.contains(weekday) }
        if minute < activeEnd {
            let yesterday = weekday == 1 ? 7 : weekday - 1
            return activeDays.contains(yesterday)
        }
        return false
    }

    func isHome(ssid: String?) -> Bool {
        guard let ssid else { return false }
        return homeSSIDs.contains { $0.caseInsensitiveCompare(ssid) == .orderedSame }
    }
}

final class ConfigStore {
    private static let key = "config.v1"

    static func load() -> Config {
        guard let data = UserDefaults.standard.data(forKey: key),
              let config = try? JSONDecoder().decode(Config.self, from: data) else { return Config() }
        return config
    }

    static func save(_ config: Config) {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
