import SwiftUI

struct SettingsView: View {
    @AppStorage("appearance") private var appearance = "深色"
    @AppStorage("language") private var language = "系统"
    @AppStorage("distanceUnit") private var distanceUnit = "米"
    @AppStorage("speedUnit") private var speedUnit = "km/h"
    @AppStorage("temperatureUnit") private var temperatureUnit = "摄氏度 (°C)"
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("batteryThreshold") private var batteryThreshold = 20.0
    @AppStorage("storageFreeThreshold") private var storageFreeThreshold = 10.0
    @AppStorage("cpuThreshold") private var cpuThreshold = 85.0
    @AppStorage("cpuDurationSeconds") private var cpuDurationSeconds = 30.0

    @StateObject private var notifications = NotificationManager.shared

    var body: some View {
        List {
            Section {
                settingRow("外观", "circle.lefthalf.filled", .blue) {
                    Picker("", selection: $appearance) {
                        Text("深色").tag("深色")
                        Text("浅色").tag("浅色")
                        Text("跟随系统").tag("跟随系统")
                    }.labelsHidden()
                }
                NavigationLink {
                    DetailPage(title: "App 图标", lines: ["当前图标为默认图标。备用图标需要在工程里添加图标集后才能切换。"])
                } label: {
                    ListRow(title: "App 图标", icon: "app.fill", color: .blue)
                }
                settingRow("语言", "globe", .blue) {
                    Picker("", selection: $language) {
                        Text("系统").tag("系统")
                        Text("简体中文").tag("简体中文")
                        Text("English").tag("English")
                    }.labelsHidden()
                }
                settingRow("距离单位", "ruler.fill", .blue) {
                    Picker("", selection: $distanceUnit) {
                        Text("米").tag("米")
                        Text("英尺").tag("英尺")
                    }.labelsHidden()
                }
                settingRow("速度单位", "speedometer", .blue) {
                    Picker("", selection: $speedUnit) {
                        Text("km/h").tag("km/h")
                        Text("mph").tag("mph")
                        Text("m/s").tag("m/s")
                    }.labelsHidden()
                }
                settingRow("温度单位", "thermometer.medium", .orange) {
                    Picker("", selection: $temperatureUnit) {
                        Text("摄氏度 (°C)").tag("摄氏度 (°C)")
                        Text("华氏度 (°F)").tag("华氏度 (°F)")
                    }.labelsHidden()
                }
                NavigationLink {
                    DetailPage(title: "标签菜单顺序", lines: ["当前顺序：指标 / 硬件 / 工具 / 设置"])
                } label: {
                    ListRow(title: "标签菜单顺序", icon: "list.bullet", color: .purple)
                }
            }

            Section("实时通知") {
                Toggle("指标异常通知", isOn: $notificationsEnabled)
                LabeledContent("通知权限", value: notifications.statusText)
                Button("申请通知权限") { notifications.requestAuthorization() }
                Button("发送测试通知") { notifications.sendTest() }

                VStack(alignment: .leading) {
                    Text("低电量阈值：\(Int(batteryThreshold))%")
                    Slider(value: $batteryThreshold, in: 5...50, step: 5)
                }
                VStack(alignment: .leading) {
                    Text("存储可用低于：\(Int(storageFreeThreshold))% 时通知")
                    Slider(value: $storageFreeThreshold, in: 2...30, step: 1)
                }
                VStack(alignment: .leading) {
                    Text("CPU 高于：\(Int(cpuThreshold))%")
                    Slider(value: $cpuThreshold, in: 50...99, step: 1)
                }
                VStack(alignment: .leading) {
                    Text("CPU 持续：\(Int(cpuDurationSeconds)) 秒")
                    Slider(value: $cpuDurationSeconds, in: 5...120, step: 5)
                }
                Text("iOS 限制：App 被上划关闭或被系统杀掉后不能持续监控，通知只在 App 前台或短暂后台运行时触发，不能后台常驻。同类通知 30 分钟内只发一次。")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            Section("其他") {
                NavigationLink {
                    DetailPage(title: "分享", lines: ["把 IPA 或源码仓库链接发给朋友即可。"])
                } label: {
                    ListRow(title: "分享", icon: "square.and.arrow.up.fill", color: .purple)
                }
                NavigationLink {
                    DetailPage(title: "关于", lines: [
                        "Device Status+ 仿制版，自用学习。",
                        "版本 1.2",
                        "免费 Apple ID 自签的 App 7 天过期，需重新签名安装。"
                    ])
                } label: {
                    ListRow(title: "关于", icon: "info.circle.fill", color: .gray)
                }
            }
        }
        .navigationTitle("设置")
        .onAppear { notifications.refreshStatus() }
    }

    private func settingRow<Content: View>(_ title: String, _ icon: String, _ color: Color,
                                           @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(color, in: RoundedRectangle(cornerRadius: 8))
            Text(title)
            Spacer()
            content()
        }
    }
}
