import UIKit
import SwiftUI

struct MetricsView: View {
    @ObservedObject var monitor: SystemMonitor

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Device Status+")
                        .font(.largeTitle.bold())
                    Text("实时设备监控和传感器控制")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                deviceCard

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                    NavigationLink {
                        CPUDetailView(monitor: monitor)
                    } label: {
                        MetricCard(title: "CPU",
                                   subtitle: "\(ProcessInfo.processInfo.processorCount) 核心数",
                                   icon: "cpu", iconColor: .blue) {
                            HStack(alignment: .bottom) {
                                Text(String(format: "%.1f%%", monitor.cpuPercent))
                                    .font(.title2.bold())
                                    .animatedNumeric(value: monitor.cpuPercent)
                                Sparkline(values: monitor.cpuHistory, color: .cyan, maxValue: 100)
                                    .frame(height: 36)
                            }
                            ProgressBar(percent: monitor.cpuPercent)
                        }
                    }
                    .buttonStyle(.plain)

                    MetricCard(title: "运行内存",
                               subtitle: "\(formatBytes(monitor.memoryUsed)) / \(formatBytes(monitor.memoryTotal))",
                               icon: "memorychip", iconColor: .purple) {
                        HStack(alignment: .bottom) {
                            Text(String(format: "%.1f%%", monitor.memoryPercent))
                                .font(.title2.bold())
                                .animatedNumeric(value: monitor.memoryPercent)
                            Sparkline(values: monitor.memoryHistory, color: .pink, maxValue: 100)
                                .frame(height: 36)
                        }
                        ProgressBar(percent: monitor.memoryPercent)
                    }

                    MetricCard(title: "存储空间",
                               subtitle: "\(formatBytes(monitor.storageTotal - monitor.storageFree)) / \(formatBytes(monitor.storageTotal))",
                               icon: "internaldrive", iconColor: .orange) {
                        HStack {
                            Text(String(format: "%.1f%%", monitor.storagePercent))
                                .font(.title2.bold())
                                .animatedNumeric(value: monitor.storagePercent)
                            Spacer()
                            VStack(alignment: .trailing) {
                                Text("可用").font(.caption2).foregroundStyle(.secondary)
                                Text(formatBytes(monitor.storageFree))
                                    .font(.caption.bold()).foregroundStyle(.orange)
                            }
                        }
                        ProgressBar(percent: monitor.storagePercent, color: .orange)
                    }

                    MetricCard(title: "电池",
                               subtitle: monitor.batteryStateText,
                               icon: "battery.100percent", iconColor: .green) {
                        Text(monitor.batteryLevel >= 0
                             ? "\(Int(monitor.batteryLevel * 100))%"
                             : "— mAh / — mAh")
                            .font(.title2.bold())
                            .animatedNumeric(value: Double(monitor.batteryLevel))
                        batteryDots
                        Text("iOS 不开放电池容量 mAh 读数，只能显示百分比。")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }

                MetricCard(title: "网络",
                           subtitle: "总用量 ↓\(formatBytes(monitor.totalDownloaded))  ↑\(formatBytes(monitor.totalUploaded))",
                           icon: "wifi", iconColor: .green) {
                    HStack(spacing: 20) {
                        Label(formatSpeed(monitor.downloadSpeed), systemImage: "arrow.down")
                            .foregroundStyle(.cyan)
                            .animatedNumeric(value: monitor.downloadSpeed)
                        Label(formatSpeed(monitor.uploadSpeed), systemImage: "arrow.up")
                            .foregroundStyle(.green)
                            .animatedNumeric(value: monitor.uploadSpeed)
                    }
                    .font(.headline)
                    Sparkline(values: monitor.networkHistory, color: .cyan)
                        .frame(height: 60)
                }
            }
            .padding(20)
        }
        .background(GlassBackdrop())
        .toolbar(.hidden, for: .navigationBar)
    }

    private var deviceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Color.blue.opacity(0.8), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(DeviceInfo.modelName).font(.title3.bold())
                    HStack {
                        Text(DeviceInfo.systemName)
                            .font(.caption)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.blue.opacity(0.25), in: Capsule())
                        Text(DeviceInfo.machineIdentifier)
                            .font(.caption)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }
                }
            }
            HStack {
                infoItem("芯片", DeviceInfo.chipName)
                infoItem("内存", formatBytes(Int64(ProcessInfo.processInfo.physicalMemory)))
                infoItem("推出年份", DeviceInfo.releaseYear)
                infoItem("运行时间", formatUptime(monitor.uptime))
            }
            .padding(12)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private func infoItem(_ label: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private var batteryDots: some View {
        let level = monitor.batteryLevel >= 0 ? Double(monitor.batteryLevel) : 0
        return HStack(spacing: 4) {
            ForEach(0..<20, id: \.self) { index in
                Circle()
                    .fill(Double(index) / 20 < level ? Color.green : Color.white.opacity(0.15))
                    .frame(width: 7, height: 7)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: level)
    }
}
