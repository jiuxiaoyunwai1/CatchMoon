import AppKit
import Foundation
import UserNotifications

public final class NotificationScheduler: NSObject, UNUserNotificationCenterDelegate {
    public static let shared = NotificationScheduler()

    public var onNotificationClicked: ((String) -> Void)?

    public var isAvailable: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }

    private let dailyRequestIdentifier = "catchmoon.daily.scheduled"

    public override init() {
        super.init()
    }

    public func configure() {
        guard isAvailable else { return }
        UNUserNotificationCenter.current().delegate = self
    }

    public func requestAuthorizationIfNeeded() {
        guard isAvailable else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    public func postTimerNotification(id: String, title: String, body: String, playSound: Bool = true) {
        if playSound {
            DispatchQueue.main.async {
                NSSound(named: NSSound.Name("Glass"))?.play()
            }
        }
        guard isAvailable else { return }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["page": "focus"]

        let identifier = id.isEmpty ? UUID().uuidString : id
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    public func postDailyNotification(id: String, title: String, body: String) {
        guard isAvailable else { return }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["page": "plans"]

        let identifier = id.isEmpty ? UUID().uuidString : id
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    public func syncDailySchedule(time: String) {
        guard isAvailable else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [dailyRequestIdentifier])

        guard let (hour, minute) = Self.parseHourMinute(time) else { return }

        var components = DateComponents()
        components.hour = hour
        components.minute = minute

        let content = UNMutableNotificationContent()
        content.title = "CatchMoon的自习室 · 每日学习提醒"
        content.body = "到学习时间了，看看今天的计划吧。"
        content.sound = .default
        content.userInfo = ["page": "plans"]

        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let request = UNNotificationRequest(
            identifier: dailyRequestIdentifier,
            content: content,
            trigger: trigger
        )
        center.add(request)
    }

    public static func parseHourMinute(_ time: String) -> (hour: Int, minute: Int)? {
        let chars = Array(time)
        guard chars.count == 5,
              chars[2] == ":",
              chars[0].isASCII && chars[0].isNumber,
              chars[1].isASCII && chars[1].isNumber,
              chars[3].isASCII && chars[3].isNumber,
              chars[4].isASCII && chars[4].isNumber else {
            return nil
        }

        let hourString = String(chars[0...1])
        let minuteString = String(chars[3...4])
        guard let hour = Int(hourString),
              let minute = Int(minuteString),
              (0...23).contains(hour),
              (0...59).contains(minute) else {
            return nil
        }
        return (hour, minute)
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let page = (response.notification.request.content.userInfo["page"] as? String) ?? "overview"
        DispatchQueue.main.async {
            self.onNotificationClicked?(page)
        }
        completionHandler()
    }
}
