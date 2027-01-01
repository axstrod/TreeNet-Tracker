import Foundation
import UserNotifications

/// Sideloaded apps stop opening when their signature runs out: after 7 days with a free Apple ID.
enum Expiry {
    static let date: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
            let file = try? Data(contentsOf: url),
            let start = file.range(of: Data("<?xml".utf8)),
            let end = file.range(of: Data("</plist>".utf8), in: start.lowerBound..<file.endIndex),
            let plist = try? PropertyListSerialization.propertyList(
                from: file[start.lowerBound..<end.upperBound], format: nil) as? [String: Any]
        else { return nil }
        return plist["ExpirationDate"] as? Date
    }()

    /// Replaces the earlier reminder, so refreshing the app moves it.
    static func scheduleReminder() {
        guard let date, case let wait = date.addingTimeInterval(-86400).timeIntervalSinceNow, wait > 0 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Location Changer stops opening tomorrow"
        content.body = "Sideload it again over this one to keep it. Your pairing and saved places stay."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "expiry", content: content, trigger: trigger))
    }
}
