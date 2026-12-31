import SwiftUI
import UIKit
import Photos

struct ToolsView: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var sensors: SensorManager
    @State private var searchText = ""
    @State private var photoCountText = "点开后统计"
    @StateObject private var notifications = NotificationManager.shared
    @ObservedObject private var pip = PiPManager.shared

    var body: some View {
        List {
            Section("实时通知") {
                NavigationLink {
                    notificationPage
                } label: {
                    ListRow(title: "实时通知", icon: "bell.badge.fill", color: .red,
                            value: notifications.statusText)
                }
            }

            Section("画中画悬浮窗") {
                pipToolRow("CPU 使用率", "cpu", .green, mode: .full)
                pipToolRow("每核使用率", "chart.bar.fill", .green, mode: .perCore)
                pipToolRow("CPU 图表", "chart.line.uptrend.xyaxis", .blue, mode: .chart)
                pipToolRow("CPU 竖条", "rectangle.portrait.fill", .purple, mode: .compactCPU)
                pipToolRow("网速", "arrow.up.arrow.down", .indigo, mode: .network)
                pipToolRow("时钟", "clock.fill", .blue, mode: .clock)
                pipToolRow("温度", "thermometer.medium", .indigo, mode: .temperature)
                pipToolRow("速度计", "speedometer", .cyan, mode: .speed)
                Text("悬浮窗：\(pip.statusText)")
                    .font(.caption)
                    .foregroundStyle(pip.statusText.contains("失败")
                                     ? .orange
                                     : (pip.isActive ? .green : .secondary))
                Text("点按开启后小窗会浮到其他 App 上面，每秒刷新；再点一次或点小窗的关闭按钮结束。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("存储空间") {
                NavigationLink {
                    VStack(spacing: 16) {
                        Text(photoCountText)
                        Button("统计照片数量") { countPhotos() }
                            .buttonStyle(.borderedProminent)
                        Text("只统计数量，不删除任何照片。清理请到系统相册操作。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding()
                    .navigationTitle("照片清理")
                } label: {
                    ListRow(title: "照片清理", icon: "photo.stack.fill", color: .pink)
                }
            }

            Section("设备信息") {
                toolLink("诊断日志分析器", "stethoscope", .blue, diagnosticLines)
                toolLink("电池日志分析器", "battery.75percent", .green,
                         ["电量：\(monitor.batteryLevel >= 0 ? "\(Int(monitor.batteryLevel * 100))%" : "—")",
                          "状态：\(monitor.batteryStateText)",
                          "iOS 不开放电池循环次数和容量 mAh，日志分析需导入系统诊断日志，本页只显示实时状态。"])
                toolLink("充电功率", "bolt.fill", .green,
                         ["状态：\(monitor.batteryStateText)",
                          "iOS 不开放实时充电功率（瓦数）读数，无法直接测量。"])
                toolLink("语言与地区", "globe", .blue,
                         ["语言：\(Locale.current.language.languageCode?.identifier ?? "—")",
                          "地区：\(Locale.current.region?.identifier ?? "—")",
                          "时区：\(TimeZone.current.identifier)"])
                toolLink("WebView 指纹", "safari.fill", .orange,
                         ["机型标识：\(DeviceInfo.machineIdentifier)",
                          "系统：\(DeviceInfo.systemName)",
                          "屏幕：\(Int(UIScreen.main.bounds.width))×\(Int(UIScreen.main.bounds.height)) @\(UIScreen.main.scale)x",
                          "语言：\(Locale.current.identifier)",
                          "时区：\(TimeZone.current.identifier)"])
            }
        }
        .searchable(text: $searchText, prompt: "搜索工具或问题")
        .navigationTitle("工具")
        .onAppear { notifications.refreshStatus() }
    }

    private var notificationPage: some View {
        List {
            Section {
                LabeledContent("通知权限", value: notifications.statusText)
                Button("申请通知权限") { notifications.requestAuthorization() }
                Button("发送测试通知") { notifications.sendTest() }
            }
            Section("说明") {
                Text("指标异常（低电量、存储不足、CPU 持续高负载、充电完成）时发本地通知，阈值在「设置」页调整。")
                Text("iOS 限制：App 被上划关闭或被系统杀掉后不能持续监控，通知只在 App 前台或短暂后台运行时触发，不能后台常驻。")
                    .foregroundStyle(.orange)
            }
        }
        .navigationTitle("实时通知")
        .onAppear { notifications.refreshStatus() }
    }

    private func pipToolRow(_ title: String, _ icon: String, _ color: Color,
                            mode: PiPManager.Mode) -> some View {
        let running = (pip.isActive || pip.isStarting) && pip.activeMode == mode
        return Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            pip.monitor = monitor
            pip.speedProvider = { [weak sensors] in sensors?.speed ?? -1 }
            pip.toggle(mode)
        } label: {
            ListRow(title: title, icon: icon, color: color,
                    value: running
                        ? (pip.isStarting && !pip.isActive ? "启动中… · 取消" : "运行中 · 关闭")
                        : "开启悬浮窗")
        }
        .buttonStyle(.plain)
    }

    private func toolLink(_ title: String, _ icon: String, _ color: Color, _ lines: [String]) -> some View {
        NavigationLink {
            DetailPage(title: title, lines: lines)
        } label: {
            ListRow(title: title, icon: icon, color: color)
        }
    }

    private var diagnosticLines: [String] {
        [
            "机型：\(DeviceInfo.modelName)",
            "标识：\(DeviceInfo.machineIdentifier)",
            "系统：\(DeviceInfo.systemName)",
            "芯片：\(DeviceInfo.chipName)",
            "内存：\(formatBytes(Int64(ProcessInfo.processInfo.physicalMemory)))",
            "运行时间：\(formatUptime(monitor.uptime))",
            "热状态：\(thermalText)"
        ]
    }

    private var thermalText: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "正常"
        case .fair: return "轻微发热"
        case .serious: return "明显发热"
        case .critical: return "过热"
        @unknown default: return "未知"
        }
    }

    private func countPhotos() {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
            DispatchQueue.main.async {
                if status == .authorized || status == .limited {
                    let count = PHAsset.fetchAssets(with: .image, options: nil).count
                    photoCountText = "相册里有 \(count) 张照片"
                } else {
                    photoCountText = "相册权限被拒绝，请到系统设置打开"
                }
            }
        }
    }
}
