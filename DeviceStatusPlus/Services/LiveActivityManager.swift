import ActivityKit
import Foundation

/// Live Activity（灵动岛 / 锁屏实时活动）的启动、更新、结束。
///
/// 说明：
/// - 带灵动岛的 iPhone 上显示在灵动岛；没有灵动岛的设备（包括所有 iPad）
///   显示在锁屏和通知中心，这是系统行为，不是 App 能改的。
/// - 更新做了节流：最快约 6 秒推一次。iOS 对 Live Activity 的刷新频率
///   本来就有限制，推太勤会被系统合并/丢弃。
/// - App 在前台时靠定时器更新；切到后台后如果 PiP 悬浮窗开着，
///   靠静音音频保活继续更新；App 被上划关闭后更新停止，
///   锁屏上的数字会停在最后一次（staleDate 过后系统会标记过期）。
final class LiveActivityManager: ObservableObject {
    static let shared = LiveActivityManager()

    @Published private(set) var isActive: Bool = false
    @Published private(set) var statusText: String = "未开启"

    weak var monitor: SystemMonitor?

    private var activity: Activity<DeviceStatusActivityAttributes>?
    private var updateTimer: Timer?
    private var lastUpdate: Date = .distantPast
    private let updateInterval: TimeInterval = 6

    private init() {
        // App 重启后如果还有没结束的 Activity，接回来继续更新。
        if let existing = Activity<DeviceStatusActivityAttributes>.activities.first {
            activity = existing
            isActive = true
            statusText = "运行中"
        }
    }

    var areActivitiesEnabled: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    func toggle() {
        if isActive {
            stop()
        } else {
            start()
        }
    }

    func start() {
        guard areActivitiesEnabled else {
            statusText = "系统未允许实时活动，请到设置里打开"
            return
        }
        // 先清掉可能残留的旧 Activity，避免叠多个。
        for old in Activity<DeviceStatusActivityAttributes>.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }

        let attributes = DeviceStatusActivityAttributes(deviceName: DeviceInfo.modelName)
        let content = ActivityContent(state: currentState(),
                                      staleDate: Date().addingTimeInterval(120))
        do {
            activity = try Activity.request(attributes: attributes,
                                            content: content,
                                            pushType: nil)
            isActive = true
            statusText = "运行中"
            lastUpdate = Date()
            startUpdateTimer()
        } catch {
            isActive = false
            statusText = "启动失败：\(error.localizedDescription)"
        }
    }

    func stop() {
        updateTimer?.invalidate()
        updateTimer = nil
        let ending = activity
        activity = nil
        isActive = false
        statusText = "未开启"
        if let ending {
            Task { await ending.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// 外部（比如 PiP 每秒帧循环）也可以顺手调这个，内部有节流。
    func updateIfNeeded() {
        guard isActive, let activity else { return }
        let now = Date()
        guard now.timeIntervalSince(lastUpdate) >= updateInterval else { return }
        lastUpdate = now
        let content = ActivityContent(state: currentState(),
                                      staleDate: now.addingTimeInterval(120))
        Task { await activity.update(content) }
    }

    private func startUpdateTimer() {
        updateTimer?.invalidate()
        // 定时器 2 秒醒一次，真正推送由 updateIfNeeded 的节流控制（约 6 秒）。
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            self?.updateIfNeeded()
        }
        RunLoop.main.add(timer, forMode: .common)
        updateTimer = timer
    }

    private func currentState() -> DeviceStatusActivityAttributes.ContentState {
        let monitor = self.monitor
        let battery = monitor?.batteryLevel ?? -1
        return DeviceStatusActivityAttributes.ContentState(
            cpuPercent: monitor?.cpuPercent ?? 0,
            memoryPercent: monitor?.memoryPercent ?? 0,
            batteryPercent: battery >= 0 ? Int((battery * 100).rounded()) : -1,
            isCharging: monitor?.batteryState == .charging || monitor?.batteryState == .full,
            downloadText: formatSpeed(monitor?.downloadSpeed ?? 0),
            uploadText: formatSpeed(monitor?.uploadSpeed ?? 0),
            updatedAt: Date()
        )
    }
}
