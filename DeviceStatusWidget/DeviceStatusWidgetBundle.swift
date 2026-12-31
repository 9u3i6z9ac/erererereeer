import ActivityKit
import SwiftUI
import WidgetKit

@main
struct DeviceStatusWidgetBundle: WidgetBundle {
    var body: some Widget {
        DeviceStatusLiveActivity()
    }
}

/// Live Activity 界面：锁屏横幅 + 灵动岛（compact / minimal / expanded）。
/// iPad 没有灵动岛硬件，只会显示锁屏那部分；iPhone 带岛机型自动上岛。
struct DeviceStatusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DeviceStatusActivityAttributes.self) { context in
            // 锁屏 / 通知中心
            LockScreenView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                // 展开态
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("CPU", systemImage: "cpu")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(percentText(context.state.cpuPercent))
                            .font(.title3.bold())
                            .foregroundStyle(cpuColor(context.state.cpuPercent))
                            .monospacedDigit()
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Label("内存", systemImage: "memorychip")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(percentText(context.state.memoryPercent))
                            .font(.title3.bold())
                            .foregroundStyle(.cyan)
                            .monospacedDigit()
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 14) {
                        Label(batteryText(context.state),
                              systemImage: context.state.isCharging
                                  ? "battery.100percent.bolt" : "battery.75percent")
                        Label("↓ \(context.state.downloadText)",
                              systemImage: "arrow.down")
                        Label("↑ \(context.state.uploadText)",
                              systemImage: "arrow.up")
                        Spacer()
                        Text(context.attributes.deviceName)
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: "cpu")
                    .foregroundStyle(cpuColor(context.state.cpuPercent))
            } compactTrailing: {
                Text(percentText(context.state.cpuPercent))
                    .font(.caption.bold())
                    .foregroundStyle(cpuColor(context.state.cpuPercent))
                    .monospacedDigit()
            } minimal: {
                Text(percentText(context.state.cpuPercent))
                    .font(.caption2.bold())
                    .foregroundStyle(cpuColor(context.state.cpuPercent))
                    .monospacedDigit()
            }
            .keylineTint(cpuColor(context.state.cpuPercent))
        }
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<DeviceStatusActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "cpu")
                    .foregroundStyle(cpuColor(context.state.cpuPercent))
                Text("Device Status+")
                    .font(.subheadline.bold())
                Spacer()
                Text(context.attributes.deviceName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(alignment: .firstTextBaseline, spacing: 18) {
                metric(title: "CPU",
                       value: percentText(context.state.cpuPercent),
                       color: cpuColor(context.state.cpuPercent))
                metric(title: "内存",
                       value: percentText(context.state.memoryPercent),
                       color: .cyan)
                metric(title: "电量",
                       value: batteryText(context.state),
                       color: .green)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("↓ \(context.state.downloadText)")
                    Text("↑ \(context.state.uploadText)")
                }
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }

            // CPU 占用条
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.15))
                    Capsule()
                        .fill(cpuColor(context.state.cpuPercent))
                        .frame(width: geometry.size.width
                               * CGFloat(min(100, max(0, context.state.cpuPercent)) / 100))
                }
            }
            .frame(height: 6)
        }
        .padding(16)
        .foregroundStyle(.white)
    }

    private func metric(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.bold())
                .foregroundStyle(color)
                .monospacedDigit()
        }
    }
}

private func percentText(_ value: Double) -> String {
    String(format: "%.0f%%", value)
}

private func batteryText(_ state: DeviceStatusActivityAttributes.ContentState) -> String {
    guard state.batteryPercent >= 0 else { return "—" }
    return state.isCharging ? "\(state.batteryPercent)%⚡" : "\(state.batteryPercent)%"
}

private func cpuColor(_ percent: Double) -> Color {
    if percent >= 80 { return .red }
    if percent >= 50 { return .orange }
    return .green
}
