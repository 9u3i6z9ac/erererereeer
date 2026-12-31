import SwiftUI

struct ContentView: View {
    @StateObject private var monitor = SystemMonitor()
    @StateObject private var sensors = SensorManager()
    @State private var tab: Int = 0
    @Namespace private var tabNamespace

    private let tabs = ["指标", "硬件", "工具", "设置"]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(tabs.indices, id: \.self) { index in
                    Button {
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                            tab = index
                        }
                    } label: {
                        Text(tabs[index])
                            .font(.headline)
                            .foregroundStyle(tab == index ? Color.cyan : Color.white)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 9)
                            .background {
                                if tab == index {
                                    Capsule()
                                        .fill(Color.white.opacity(0.18))
                                        .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 1))
                                        .matchedGeometryEffect(id: "tabPill", in: tabNamespace)
                                }
                            }
                    }
                }
            }
            .padding(5)
            .glassCard(cornerRadius: 999, interactive: true)
            .padding(.vertical, 10)

            Group {
                switch tab {
                case 0:
                    NavigationStack { MetricsView(monitor: monitor) }
                case 1:
                    NavigationStack { HardwareView(sensors: sensors) }
                case 2:
                    NavigationStack { ToolsView(monitor: monitor, sensors: sensors) }
                default:
                    NavigationStack { SettingsView() }
                }
            }
        }
        .background(GlassBackdrop())
        .onAppear {
            PiPManager.shared.monitor = monitor
            LiveActivityManager.shared.monitor = monitor
            sensors.start()
            NotificationManager.shared.refreshStatus()
        }
    }
}
