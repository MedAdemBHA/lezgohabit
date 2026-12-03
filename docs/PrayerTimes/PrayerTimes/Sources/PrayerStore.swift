import Foundation
import SwiftUI
import ServiceManagement
import AppKit
import CoreLocation

// MARK: - Configuration (current location, Monastir by default)

enum Config {
    /// Where prayer times are calculated for. Changing it updates every formatter's time zone.
    static var location = SavedLocation.load() {
        didSet { Fmt.apply(location.timeZone) }
    }

    static var timeZone: TimeZone { location.timeZone }

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        return c
    }

    static func fetch(for date: Date, at loc: SavedLocation) async throws -> AladhanData {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = loc.timeZone
        f.dateFormat = "dd-MM-yyyy"
        guard var comps = URLComponents(string: "https://api.aladhan.com/v1/timings/\(f.string(from: date))")
        else { throw URLError(.badURL) }
        var items = [
            URLQueryItem(name: "latitude", value: String(loc.latitude)),
            URLQueryItem(name: "longitude", value: String(loc.longitude)),
            URLQueryItem(name: "timezonestring", value: loc.timeZoneID),
        ]
        if let method = loc.method { items.append(URLQueryItem(name: "method", value: String(method))) }
        comps.queryItems = items
        guard let url = comps.url else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(AladhanResponse.self, from: data).data
    }
}

// MARK: - API models (api.aladhan.com)

struct AladhanResponse: Decodable, Sendable { let data: AladhanData }
struct AladhanData: Decodable, Sendable {
    let timings: [String: String]
    let date: AladhanDate
}
struct AladhanDate: Decodable, Sendable { let hijri: Hijri }
struct Hijri: Decodable, Sendable {
    let day: String
    let year: String
    let month: HijriMonth
}
struct HijriMonth: Decodable, Sendable {
    let en: String
    let ar: String?
}

// MARK: - Domain

struct Prayer: Identifiable, Equatable {
    let key: String
    let name: String
    let arabic: String
    let symbol: String
    let time: Date
    let isPrayer: Bool          // Sunrise is shown but isn't a prayer
    var id: String { "\(key)-\(Int(time.timeIntervalSince1970))" }
}

enum RowState { case past, next, upcoming }

enum Fmt {
    static let time: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = Config.timeZone
        f.dateFormat = "HH:mm"
        return f
    }()
    static let longDate: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = Config.timeZone
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "EEEE d MMMM yyyy"
        return f
    }()
    static let dayKey: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = Config.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func apply(_ timeZone: TimeZone) {
        time.timeZone = timeZone
        longDate.timeZone = timeZone
        dayKey.timeZone = timeZone
    }
}

// MARK: - Store

@MainActor
final class PrayerStore: ObservableObject {
    @Published var today: [Prayer] = []
    @Published var tomorrowFajr: Prayer?
    @Published var hijriText = ""
    @Published var now = Date()
    @Published var isLoading = false
    @Published var errorMessage: String?

    // UI state kept here instead of @State (works without SwiftUI macro plugins)
    @Published var hoveredID: String?
    @Published var shine = false
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled {
        didSet {
            guard launchAtLogin != oldValue else { return }
            do {
                if launchAtLogin { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
            } catch {
                let actual = SMAppService.mainApp.status == .enabled
                if actual != launchAtLogin {
                    DispatchQueue.main.async { self.launchAtLogin = actual }
                }
            }
        }
    }

    // MARK: Notification settings (saved in UserDefaults)

    @Published var notificationsEnabled = UserDefaults.standard.bool(forKey: "notificationsEnabled") {
        didSet {
            guard notificationsEnabled != oldValue else { return }
            UserDefaults.standard.set(notificationsEnabled, forKey: "notificationsEnabled")
            if notificationsEnabled {
                Task { await enableNotifications() }
            } else {
                scheduleTask?.cancel()
                Notifier.cancelAll()
            }
        }
    }
    /// 0 = only at prayer time
    @Published var reminderMinutes = UserDefaults.standard.integer(forKey: "reminderMinutes") {
        didSet {
            guard reminderMinutes != oldValue else { return }
            UserDefaults.standard.set(reminderMinutes, forKey: "reminderMinutes")
            scheduleNotifications()
        }
    }
    /// Prayers whose bell is switched off. Sunrise is off by default.
    @Published var mutedPrayers = Set(UserDefaults.standard.stringArray(forKey: "mutedPrayers") ?? ["Sunrise"]) {
        didSet {
            guard mutedPrayers != oldValue else { return }
            UserDefaults.standard.set(Array(mutedPrayers), forKey: "mutedPrayers")
            scheduleNotifications()
        }
    }
    @Published var notificationsDenied = false

    static let reminderChoices = [0, 5, 10, 15, 20, 30]

    // MARK: Location

    @Published var location = Config.location
    @Published var locationMode = LocationMode(rawValue: UserDefaults.standard.string(forKey: "locationMode") ?? "") ?? .automatic {
        didSet {
            guard locationMode != oldValue else { return }
            UserDefaults.standard.set(locationMode.rawValue, forKey: "locationMode")
            if locationMode == .automatic { updateAutomaticLocation() }
            locationMessage = nil
            searchResults = []
        }
    }
    @Published var showLocationPanel = false
    @Published var isLocating = false
    @Published var locationDenied = false
    @Published var locationMessage: String?
    @Published var citySearch = ""
    @Published var searchResults: [SavedLocation] = []
    @Published var isSearching = false

    private let locator = LocationService()
    private var lastLocate = Date.distantPast

    private var tomorrow: [Prayer] = []
    private var scheduleTask: Task<Void, Never>?
    private var loadedDay = ""
    private var lastAttempt = Date.distantPast
    private var timer: Timer?

    private static let order: [(key: String, name: String, arabic: String, symbol: String, isPrayer: Bool)] = [
        ("Fajr",    "Fajr",    "الفجر",  "sun.haze.fill",    true),
        ("Sunrise", "Sunrise", "الشروق", "sunrise.fill",     false),
        ("Dhuhr",   "Dhuhr",   "الظهر",  "sun.max.fill",     true),
        ("Asr",     "Asr",     "العصر",  "sun.min.fill",     true),
        ("Maghrib", "Maghrib", "المغرب", "sunset.fill",      true),
        ("Isha",    "Isha",    "العشاء", "moon.stars.fill",  true),
    ]

    init() {
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)   // keeps ticking while the menu is open
        timer = t
        Notifier.setUp()
        locator.onUpdate = { [weak self] loc in
            Task { @MainActor in await self?.handleLocation(loc) }
        }
        locator.onError = { [weak self] denied in
            Task { @MainActor in self?.handleLocationError(denied: denied) }
        }
        Task {
            if notificationsEnabled {
                let allowed = await Notifier.isAuthorized()
                if !allowed { notificationsDenied = true }
            }
            await refresh()
        }
    }

    private func tick() {
        now = Date()
        let needsNewDay = Fmt.dayKey.string(from: now) != loadedDay
        if needsNewDay && !isLoading && now.timeIntervalSince(lastAttempt) > 60 {
            Task { await refresh() }
        }
        // Automatic mode: check where we are at launch, then every hour
        if locationMode == .automatic && !isLocating && now.timeIntervalSince(lastLocate) > 3600 {
            updateAutomaticLocation()
        }
    }

    func refresh() async {
        isLoading = true
        lastAttempt = Date()
        defer { isLoading = false }

        let todayDate = Date()
        let tomorrowDate = Config.calendar.date(byAdding: .day, value: 1, to: todayDate)!
        do {
            let loc = Config.location
            async let t = Config.fetch(for: todayDate, at: loc)
            async let m = Config.fetch(for: tomorrowDate, at: loc)
            let (todayData, tomorrowData) = try await (t, m)
            guard loc == Config.location else { return }   // location changed while loading

            today = makePrayers(from: todayData, on: todayDate)
            tomorrow = makePrayers(from: tomorrowData, on: tomorrowDate)
            tomorrowFajr = tomorrow.first
            let h = todayData.date.hijri
            hijriText = "\(h.day) \(h.month.en) \(h.year) AH"
            if let ar = h.month.ar { hijriText += "  ·  \(h.day) \(ar)" }
            loadedDay = Fmt.dayKey.string(from: todayDate)
            errorMessage = nil
            scheduleNotifications()
        } catch {
            errorMessage = "Can't reach the prayer-time service. Check your connection and refresh."
        }
        now = Date()
    }

    private func makePrayers(from data: AladhanData, on date: Date) -> [Prayer] {
        let cal = Config.calendar
        let start = cal.startOfDay(for: date)
        return Self.order.compactMap { item in
            // Values look like "05:42" (sometimes "05:42 (CET)")
            guard let raw = data.timings[item.key] else { return nil }
            let parts = raw.prefix(5).split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2,
                  let time = cal.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: start)
            else { return nil }
            return Prayer(key: item.key, name: item.name, arabic: item.arabic,
                          symbol: item.symbol, time: time, isPrayer: item.isPrayer)
        }
    }

    // MARK: Location actions

    func updateAutomaticLocation() {
        guard locationMode == .automatic else { return }
        isLocating = true
        locationMessage = nil
        lastLocate = Date()
        locator.request()
    }

    private func handleLocation(_ loc: CLLocation) async {
        locationDenied = false
        guard locationMode == .automatic else { isLocating = false; return }
        defer { isLocating = false }

        // Moved less than 3 km: keep the current place, no need to reload
        let current = CLLocation(latitude: location.latitude, longitude: location.longitude)
        if loc.distance(from: current) < 3000 { return }

        let placemark = try? await CLGeocoder().reverseGeocodeLocation(loc).first
        let new = placemark.flatMap { SavedLocation(placemark: $0, coordinate: loc.coordinate) }
            ?? SavedLocation(name: String(format: "%.3f, %.3f", loc.coordinate.latitude, loc.coordinate.longitude),
                             latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude,
                             timeZoneID: TimeZone.current.identifier, countryCode: nil)
        setLocation(new)
    }

    private func handleLocationError(denied: Bool) {
        isLocating = false
        locationDenied = denied
        if !denied { locationMessage = "Couldn't find your location. Showing \(location.name)." }
    }

    func searchCity() {
        let query = citySearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !isSearching else { return }
        isSearching = true
        locationMessage = nil
        Task {
            defer { isSearching = false }
            let marks = (try? await CLGeocoder().geocodeAddressString(query)) ?? []
            var seen = Set<String>()
            searchResults = marks.compactMap { SavedLocation(placemark: $0) }
                .filter { seen.insert($0.name).inserted }
            if searchResults.isEmpty { locationMessage = "No city found for \u{201C}\(query)\u{201D}." }
        }
    }

    func choose(_ place: SavedLocation) {
        locationMode = .manual
        setLocation(place)
        citySearch = ""
        searchResults = []
        showLocationPanel = false
    }

    func openLocationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Switches to a new place and reloads times (notifications are rescheduled after the reload).
    private func setLocation(_ new: SavedLocation) {
        guard new != location else { return }
        Config.location = new
        new.save()
        location = new
        today = []
        tomorrow = []
        tomorrowFajr = nil
        hijriText = ""
        loadedDay = ""
        scheduleTask?.cancel()
        Notifier.cancelAll()
        Task { await refresh() }
    }

    // MARK: Notifications

    func isMuted(_ prayer: Prayer) -> Bool { mutedPrayers.contains(prayer.key) }

    func toggleMute(_ prayer: Prayer) {
        if mutedPrayers.contains(prayer.key) { mutedPrayers.remove(prayer.key) }
        else { mutedPrayers.insert(prayer.key) }
    }

    func sendTestNotification() {
        Task { await Notifier.sendTest() }
    }

    func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private func enableNotifications() async {
        let granted = await Notifier.requestPermission()
        notificationsDenied = !granted
        if granted { scheduleNotifications() }
        else { notificationsEnabled = false }
    }

    /// Schedules today's and tomorrow's times (re-run after each daily refresh).
    func scheduleNotifications() {
        guard notificationsEnabled, !today.isEmpty else { return }
        scheduleTask?.cancel()
        let prayers = today + tomorrow
        let minutes = reminderMinutes
        let muted = mutedPrayers
        scheduleTask = Task {
            guard await Notifier.isAuthorized() else {
                notificationsDenied = true
                return
            }
            notificationsDenied = false
            await Notifier.schedule(prayers: prayers, reminderMinutes: minutes, muted: muted)
        }
    }

    // MARK: Derived values

    var nextToday: Prayer? { today.first(where: { $0.isPrayer && $0.time > now }) }
    var nextPrayer: Prayer? { nextToday ?? tomorrowFajr }
    var nextIsTomorrow: Bool { nextToday == nil && tomorrowFajr != nil }
    var previousPrayer: Prayer? { today.last(where: { $0.isPrayer && $0.time <= now }) }

    var remainingSeconds: Int {
        guard let next = nextPrayer else { return 0 }
        return max(0, Int(next.time.timeIntervalSince(now).rounded(.up)))
    }

    var countdownText: String {
        let s = remainingSeconds
        return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }

    var menuBarTitle: String {
        guard let next = nextPrayer else { return isLoading ? "…" : "Prayer" }
        return "\(next.name) \(countdownText)"
    }

    var progress: Double {
        guard let next = nextPrayer else { return 0 }
        let start = previousPrayer?.time ?? Config.calendar.startOfDay(for: now)
        let total = next.time.timeIntervalSince(start)
        guard total > 0 else { return 0 }
        return min(1, max(0, now.timeIntervalSince(start) / total))
    }

    var gregorianText: String { Fmt.longDate.string(from: now) }

    func state(of prayer: Prayer) -> RowState {
        if !nextIsTomorrow, prayer.id == nextToday?.id { return .next }
        return prayer.time <= now ? .past : .upcoming
    }
}
