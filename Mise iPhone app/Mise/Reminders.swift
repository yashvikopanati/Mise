import UserNotifications

/// Timed reminders, set on this iPhone only. The screens decide what to remind about; this hands it to iOS.
final class Reminders: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Reminders()
    private let center = UNUserNotificationCenter.current()
    private var latest = 0
    private var tapped: String?
    /// Set once the screens are ready. A tap that opened the app waits for this.
    var open: ((String) -> Void)? { didSet { if let go = tapped { tapped = nil; open?(go) } } }

    /// Replaces every waiting reminder. Asks for permission the first time there is something to set.
    func set(_ list: [[String: Any]], _ reply: @escaping (String) -> Void) {
        latest += 1
        let mine = latest
        if list.isEmpty { center.removeAllPendingNotificationRequests(); return reply("ok") }
        center.requestAuthorization(options: [.alert, .sound]) { allowed, _ in
            DispatchQueue.main.async {
                guard mine == self.latest else { return reply(allowed ? "ok" : "denied") }
                self.center.removeAllPendingNotificationRequests()
                guard allowed else { return reply("denied") }
                for (i, item) in list.prefix(64).enumerated() {
                    func n(_ key: String) -> Int { (item[key] as? NSNumber)?.intValue ?? 0 }
                    let content = UNMutableNotificationContent()
                    content.title = item["title"] as? String ?? "Mise"
                    content.body = item["body"] as? String ?? ""
                    content.sound = .default
                    let go = item["go"] as? String ?? "log"
                    content.userInfo = ["go": go]
                    content.threadIdentifier = go
                    let when = DateComponents(year: n("y"), month: n("mo"), day: n("d"), hour: n("h"), minute: n("mi"))
                    // "in" is a number of seconds from now, for the test notification
                    let trigger: UNNotificationTrigger = n("in") > 0
                        ? UNTimeIntervalNotificationTrigger(timeInterval: Double(n("in")), repeats: false)
                        : UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
                    self.center.add(UNNotificationRequest(identifier: "mise-\(i)", content: content, trigger: trigger))
                }
                reply("ok")
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        let go = response.notification.request.content.userInfo["go"] as? String ?? "log"
        DispatchQueue.main.async {
            if let open = self.open { open(go) } else { self.tapped = go }
            done()
        }
    }
}
