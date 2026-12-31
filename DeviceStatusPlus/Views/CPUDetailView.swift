import SwiftUI
import UIKit

/// CPU 信息详情页，仿 Device Status+ 截图：
/// 上方浮动窗口/灵动岛入口列表，中部每核使用率两列卡片。
/// 每核使用率由 SystemMonitor 用 host_processor_info 真读、每秒刷新；
/// E/P 标注是按机型规格映射的推测（iOS 不提供每核类型接口），未知机型不标。
struct CPUDetailView: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject private var pip = PiPManager.shared
    @ObservedObject private var liveActivity = LiveActivityManager.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                displayEntriesCard
                // 悬浮窗状态常显：启动中/运行中/失败原因都看得见，
                // 点了绝不无反应（1.1 版失败时只有小字，用户以为点不动）。
                Text("悬浮窗：\(pip.statusText)")
                    .font(.caption)
                    .foregroundStyle(pip.statusText.contains("失败")
                                     ? .orange
                                     : (pip.isActive ? .green : .secondary))
                if liveActivity.statusText.contains("失败") || liveActivity.statusText.contains("未允许") {
                    Text("灵动岛：\(liveActivity.statusText)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                perCoreCard
                footnote
            }
            .padding(20)
        }
        .background(GlassBackdrop())
        .navigationTitle("CPU 信息")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - 上方列表：浮动窗口 / 简洁浮动窗口 / 灵动岛

    private var displayEntriesCard: some View {
        VStack(spacing: 0) {
            pipRow(title: "在浮动窗口中显示", mode: .full,
                   subtitle: "CPU 使用率卡：大号百分比 + 用户/系统 + 进度条") {
                entryIcon(systemName: "rectangle.on.rectangle")
            }
            rowDivider
            pipRow(title: "在每核浮动窗口中显示", mode: .perCore,
                   subtitle: "每核使用率卡：竖向柱 + 平均值") {
                entryIcon(systemName: "chart.bar.fill")
            }
            rowDivider
            pipRow(title: "在图表浮动窗口中显示", mode: .chart,
                   subtitle: "宽横幅：CPU 历史曲线 + 每核横条") {
                entryIcon(systemName: "chart.line.uptrend.xyaxis")
            }
            rowDivider
            pipRow(title: "在简洁浮动窗口中显示", mode: .compactCPU,
                   subtitle: "左侧竖条：只显示大号 CPU 百分比") {
                Text("123")
                    .font(.caption.bold())
                    .foregroundStyle(.cyan)
                    .frame(width: 32, height: 32)
                    .background(Color.white.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 8))
            }
            rowDivider
            liveActivityRow
        }
        .glassCard(cornerRadius: 18)
    }

    private func entryIcon(systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.subheadline)
            .foregroundStyle(.cyan)
            .frame(width: 32, height: 32)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private var rowDivider: some View {
        Divider()
            .overlay(Color.white.opacity(0.10))
            .padding(.leading, 60)
    }

    private func pipRow<Icon: View>(title: String,
                                    mode: PiPManager.Mode,
                                    subtitle: String,
                                    @ViewBuilder icon: () -> Icon) -> some View {
        let running = (pip.isActive || pip.isStarting) && pip.activeMode == mode
        return Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            pip.monitor = monitor
            pip.toggle(mode)
        } label: {
            HStack(spacing: 12) {
                icon()
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.white)
                    Text(running
                         ? (pip.isStarting && !pip.isActive
                            ? "启动中…点按取消" : "运行中，点按关闭")
                         : subtitle)
                        .font(.caption)
                        .foregroundStyle(running ? .green : .secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Text(running ? (pip.isStarting && !pip.isActive ? "启动中" : "关闭") : "开启")
                    .font(.subheadline.bold())
                    .foregroundStyle(running ? .red : .blue)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var liveActivityRow: some View {
        Button {
            liveActivity.monitor = monitor
            liveActivity.toggle()
        } label: {
            HStack(spacing: 12) {
                entryIcon(systemName: "capsule")
                VStack(alignment: .leading, spacing: 2) {
                    Text("在灵动岛中显示").foregroundStyle(.white)
                    Text(liveActivity.isActive
                         ? "运行中，点按结束（约每 6 秒更新一次）"
                         : "带灵动岛的 iPhone 上岛显示；iPad 没有灵动岛，显示在锁屏")
                        .font(.caption)
                        .foregroundStyle(liveActivity.isActive ? .green : .secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Text(liveActivity.isActive ? "结束" : "开启")
                    .font(.subheadline.bold())
                    .foregroundStyle(liveActivity.isActive ? .red : .blue)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 中部：每核使用率

    private var perCoreCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "cpu")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("每核使用率")
                    .font(.subheadline.bold())
                Spacer()
                NavigationLink {
                    CPUHistoryView(monitor: monitor)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chart.bar.fill")
                        Text("历史")
                    }
                    .font(.subheadline)
                    .foregroundStyle(.blue)
                }
            }

            if monitor.cpuCorePercents.isEmpty {
                Text("正在读取每核数据…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                let kinds = DeviceInfo.coreKinds(totalCores: monitor.cpuCorePercents.count)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(monitor.cpuCorePercents.indices, id: \.self) { core in
                        coreCell(index: core,
                                 percent: monitor.cpuCorePercents[core],
                                 kind: kinds?[core])
                    }
                }
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 18)
    }

    private func coreCell(index: Int, percent: Double, kind: DeviceInfo.CoreKind?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("C\(index)")
                    .font(.subheadline.bold())
                if let kind {
                    Text(kind == .efficiency ? "E" : "P")
                        .font(.caption2.bold())
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(kind == .efficiency ? Color.green : Color.orange,
                                    in: Circle())
                }
                Spacer()
                Text(String(format: "%.1f%%", percent))
                    .font(.subheadline.bold())
                    .foregroundStyle(.green)
                    .monospacedDigit()
                    .animatedNumeric(value: percent)
            }
            TickProgressBar(percent: percent)
        }
        .padding(12)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }

    private var footnote: some View {
        let kindsKnown = DeviceInfo.coreKinds(totalCores: monitor.cpuCorePercents.count) != nil
        return Text(kindsKnown
            ? "E 为能效核、P 为性能核。iOS 不提供每核类型接口，E/P 是按本机型公开规格映射的推测标注；每核使用率本身由系统接口真读，每秒刷新。"
            : "每核使用率由系统接口真读，每秒刷新。本机型不在 E/P 映射表里（或核数对不上），所以不标注能效核/性能核。")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

/// 带刻度的进度条：上方一条绿色进度线，下方一排刻度格，亮起的格数随使用率走。
struct TickProgressBar: View {
    var percent: Double
    var color: Color = .green
    private let tickCount = 40

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geometry in
                Capsule()
                    .fill(color)
                    .frame(width: geometry.size.width * CGFloat(min(100, max(0, percent)) / 100),
                           height: 3)
                    .animation(.easeInOut(duration: 0.5), value: percent)
            }
            .frame(height: 3)

            HStack(spacing: 2) {
                ForEach(0..<tickCount, id: \.self) { tick in
                    Capsule()
                        .fill(Double(tick) / Double(tickCount) * 100 < percent
                              ? color
                              : Color.white.opacity(0.14))
                        .frame(height: 8)
                        .animation(.easeInOut(duration: 0.4), value: percent)
                }
            }
        }
    }
}

// MARK: - 历史（每核最近 60 秒）

struct CPUHistoryView: View {
    @ObservedObject var monitor: SystemMonitor

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                historyCard(title: "CPU 总使用率",
                            percent: monitor.cpuPercent,
                            values: monitor.cpuHistory,
                            color: .cyan)

                let kinds = DeviceInfo.coreKinds(totalCores: monitor.cpuCorePercents.count)
                ForEach(monitor.cpuCorePercents.indices, id: \.self) { core in
                    historyCard(title: coreTitle(index: core, kind: kinds?[core]),
                                percent: monitor.cpuCorePercents[core],
                                values: core < monitor.cpuCoreHistory.count
                                    ? monitor.cpuCoreHistory[core] : [],
                                color: kinds?[core] == .performance ? .orange : .green)
                }

                Text("每条曲线是最近 60 秒的使用率，每秒一个点，数据为系统接口真读。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .background(GlassBackdrop())
        .navigationTitle("CPU 历史")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func coreTitle(index: Int, kind: DeviceInfo.CoreKind?) -> String {
        guard let kind else { return "C\(index)" }
        return "C\(index)（\(kind == .efficiency ? "E 能效核" : "P 性能核")）"
    }

    private func historyCard(title: String, percent: Double,
                             values: [Double], color: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text(String(format: "%.1f%%", percent))
                    .font(.headline)
                    .foregroundStyle(.green)
                    .monospacedDigit()
                    .animatedNumeric(value: percent)
            }
            Sparkline(values: values, color: color, maxValue: 100)
                .frame(height: 56)
        }
        .padding(16)
        .glassCard(cornerRadius: 18)
    }
}
