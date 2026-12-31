import SwiftUI
import UIKit
import LocalAuthentication

struct HardwareItem: Identifiable {
    let id = UUID()
    let title: String
    let icon: String
    let color: Color
}

struct HardwareView: View {
    @ObservedObject var sensors: SensorManager
    @State private var searchText = ""

    private let motionItems: [HardwareItem] = [
        .init(title: "GPS", icon: "location.fill", color: .blue),
        .init(title: "速度计", icon: "speedometer", color: .cyan),
        .init(title: "指南针", icon: "safari.fill", color: .green),
        .init(title: "高度计", icon: "mountain.2.fill", color: .orange),
        .init(title: "加速计", icon: "move.3d", color: .red),
        .init(title: "陀螺仪", icon: "gyroscope", color: .purple),
        .init(title: "磁力计", icon: "magnet", color: .pink),
        .init(title: "气压计", icon: "barometer", color: .teal),
        .init(title: "运动跟踪", icon: "figure.walk", color: .yellow),
        .init(title: "计步器", icon: "figure.walk.motion", color: .mint)
    ]

    private let sensorItems: [HardwareItem] = [
        .init(title: "麦克风", icon: "mic.fill", color: .brown),
        .init(title: "多点触控", icon: "hand.tap.fill", color: .blue),
        .init(title: "接近感应", icon: "sensor.fill", color: .green),
        .init(title: "面容 ID", icon: "faceid", color: .orange)
    ]

    var body: some View {
        List {
            Section("位置与运动") {
                ForEach(filtered(motionItems)) { item in
                    NavigationLink {
                        detail(for: item.title)
                    } label: {
                        ListRow(title: item.title, icon: item.icon, color: item.color)
                    }
                }
            }
            Section("传感器和输入") {
                ForEach(filtered(sensorItems)) { item in
                    NavigationLink {
                        detail(for: item.title)
                    } label: {
                        ListRow(title: item.title, icon: item.icon, color: item.color)
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "搜索工具或问题")
        .navigationTitle("硬件")
    }

    private func filtered(_ items: [HardwareItem]) -> [HardwareItem] {
        searchText.isEmpty ? items : items.filter { $0.title.contains(searchText) }
    }

    @ViewBuilder
    private func detail(for title: String) -> some View {
        switch title {
        case "GPS":
            DetailPage(title: title, lines: [
                "状态：\(sensors.locationStatus)",
                "纬度：\(sensors.latitude.map { String(format: "%.6f", $0) } ?? "—")",
                "经度：\(sensors.longitude.map { String(format: "%.6f", $0) } ?? "—")",
                "海拔：\(sensors.altitude.map { String(format: "%.1f m", $0) } ?? "—")"
            ])
        case "速度计":
            DetailPage(title: title, lines: [
                sensors.speed >= 0
                    ? String(format: "当前速度：%.1f km/h", sensors.speed * 3.6)
                    : "当前速度：—（需要定位且移动中才有读数）"
            ])
        case "指南针":
            DetailPage(title: title, lines: [
                "磁北方向：\(sensors.heading.map { String(format: "%.0f°", $0) } ?? "—（此设备可能无磁力计或未授权）")"
            ])
        case "高度计", "气压计":
            DetailPage(title: title, lines: ["气压/相对高度：\(sensors.pressureText)"])
        case "加速计":
            DetailPage(title: title, lines: [sensors.accelerationText])
        case "陀螺仪":
            DetailPage(title: title, lines: [sensors.gyroText])
        case "磁力计":
            DetailPage(title: title, lines: [sensors.magnetometerText])
        case "运动跟踪", "计步器":
            DetailPage(title: title, lines: [sensors.stepsText])
        case "麦克风":
            VStack(spacing: 16) {
                Text("麦克风权限：\(sensors.microphoneStatus)")
                Button("申请麦克风权限") { sensors.requestMicrophone() }
                    .buttonStyle(.borderedProminent)
            }
            .navigationTitle(title)
        case "多点触控":
            DetailPage(title: title, lines: [
                "屏幕：\(Int(UIScreen.main.bounds.width)) × \(Int(UIScreen.main.bounds.height)) pt",
                "缩放：\(UIScreen.main.scale)x",
                "多点触控由系统处理，App 无法读取原始触点硬件数据。"
            ])
        case "接近感应":
            DetailPage(title: title, lines: [
                UIDevice.current.isProximityMonitoringEnabled
                    ? "接近感应已开启，状态：\(UIDevice.current.proximityState ? "有物体靠近" : "无物体靠近")"
                    : "接近感应未开启（iPad 多数型号无此传感器）"
            ])
            .onAppear { UIDevice.current.isProximityMonitoringEnabled = true }
        case "面容 ID":
            DetailPage(title: title, lines: [biometryText])
        default:
            DetailPage(title: title, lines: ["暂无数据"])
        }
    }

    private var biometryText: String {
        let context = LAContext()
        var error: NSError?
        let available = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        switch context.biometryType {
        case .faceID: return "此设备支持面容 ID，可用状态：\(available ? "可用" : "不可用")"
        case .touchID: return "此设备支持触控 ID，可用状态：\(available ? "可用" : "不可用")"
        default: return "此设备无生物识别硬件或未录入"
        }
    }
}
