import ActivityKit
import Foundation

/// Live Activity / 灵动岛的数据结构。
/// 这个文件同时编进主 App 和 Widget Extension 两个 target，
/// 两边必须用同一份定义，ActivityKit 才能对上。
struct DeviceStatusActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// CPU 总使用率（%）
        var cpuPercent: Double
        /// 内存使用率（%）
        var memoryPercent: Double
        /// 电量（0-100），-1 表示读不到
        var batteryPercent: Int
        /// 是否正在充电
        var isCharging: Bool
        /// 下行网速文案，如 "1.2 MB/s"
        var downloadText: String
        /// 上行网速文案
        var uploadText: String
        /// 本次数据更新时间
        var updatedAt: Date
    }

    /// 设备名，如 "iPad (A16) Wi-Fi"
    var deviceName: String
}
