import Foundation
import UserNotifications

/// 本地通知管理。
/// 注意 iOS 限制：App 被系统杀掉/用户上划关闭后，不能持续监控指标，
/// 只有 App 在前台或短暂后台运行时才能检测异常并发通知。
/// 这不是推送服务器，也不能后台常驻。
final class NotificationManager: ObservableObject {
    static let shared = NotificationManager()

    @Published var authorized: Bool = false
    @Published var statusText: String = "未查询"

    private var lastSent: [String: Date] = [:]
    private let cooldown: TimeInterval = 30 * 60 // 同类通知 30 分钟内只发一次

    func refreshStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                switch settings.authorizationStatus {
                case .authorized, .provisional, .ephemeral:
                    self?.authorized = true
                    self?.statusText = "已授权"
                case .denied:
                    self?.authorized = false
                    self?.statusText = "已拒绝，请到系统设置里打开"
                case .notDetermined:
                    self?.authorized = false
                    self?.statusText = "未申请"
                @unknown default:
                    self?.authorized = false
                    self?.statusText = "未知状态"
                }
            }
        }
    }

    func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] _, _ in
            self?.refreshStatus()
        }
    }

    func sendTest() {
        send(identifier: "test-\(Int(Date().timeIntervalSince1970))",
             title: "Device Status+",
             body: "这是一条测试通知，实时通知功能正常。",
             ignoreCooldown: true)
    }

    func send(identifier: String, title: String, body: String, ignoreCooldown: Bool = false) {
        if !ignoreCooldown, let last = lastSent[identifier],
           Date().timeIntervalSince(last) < cooldown {
            return
        }
        lastSent[identifier] = Date()

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: identifier + "-\(Int(Date().timeIntervalSince1970))",
                                            content: content,
                                            trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }
}
