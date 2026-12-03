import Foundation
import UserNotifications

// MARK: - Shows banners even while the menu bar popup is open

final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}

// MARK: - Scheduling

enum Notifier {
    /// The center keeps only a weak reference to its delegate, so we hold it here.
    static let delegate = NotificationDelegate()
    static var center: UNUserNotificationCenter { .current() }

    static func setUp() { center.delegate = delegate }

    static func requestPermission() async -> Bool {
        do { return try await center.requestAuthorization(options: [.alert, .sound]) }
        catch { return false }
    }

    static func isAuthorized() async -> Bool {
        let status = await center.notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional
    }

    static func cancelAll() {
        center.removeAllPendingNotificationRequests()
    }

    /// Replaces every pending notification with fresh ones for the given times.
    static func schedule(prayers: [Prayer], reminderMinutes: Int, muted: Set<String>) async {
        cancelAll()
        let now = Date()
        for p in prayers where !muted.contains(p.key) {
            if Task.isCancelled { return }
            let at = Fmt.time.string(from: p.time)

            if p.time > now {
                let body = p.isPrayer
                    ? "It's time for \(p.name) prayer · \(at)"
                    : "The sun has risen, Fajr time has ended · \(at)"
                await add(id: "\(p.id)-now", title: "\(p.name) · \(p.arabic)",
                          body: body, at: p.time, sound: adhanSound)
            }

            if reminderMinutes > 0 {
                let when = p.time.addingTimeInterval(TimeInterval(-reminderMinutes * 60))
                if when > now {
                    await add(id: "\(p.id)-before", title: "\(p.name) in \(reminderMinutes) min",
                              body: "\(p.name) · \(p.arabic) is at \(at)", at: when, sound: .default)
                }
            }
        }
    }

    static func sendTest() async {
        let content = UNMutableNotificationContent()
        content.title = "Prayer Times"
        content.body = "Notifications are working ✅"
        content.sound = adhanSound
        content.threadIdentifier = "prayer-times"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: "test-\(UUID().uuidString)",
                                                    content: content, trigger: trigger))
    }

    private static func add(id: String, title: String, body: String,
                            at date: Date, sound: UNNotificationSound) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = sound
        content.threadIdentifier = "prayer-times"

        // Calendar trigger = wall-clock time in Tunis, survives sleep better than a countdown
        var comps = Config.calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        comps.timeZone = Config.timeZone
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    /// Uses Sounds/adhan.caf|aiff|wav if you add one (macOS plays at most 30 s), otherwise the system sound.
    private static var adhanSound: UNNotificationSound {
        for ext in ["caf", "aiff", "wav"] where Bundle.main.url(forResource: "adhan", withExtension: ext) != nil {
            return UNNotificationSound(named: UNNotificationSoundName("adhan.\(ext)"))
        }
        return .default
    }
}
