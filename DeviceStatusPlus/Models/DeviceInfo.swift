import Foundation
import UIKit

enum DeviceInfo {
    static var machineIdentifier: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        var identifier = ""
        for child in mirror.children {
            if let value = child.value as? Int8, value != 0 {
                identifier.append(Character(UnicodeScalar(UInt8(value))))
            }
        }
        return identifier
    }

    // (显示名, 芯片)
    static let knownModels: [String: (String, String)] = [
        "iPad15,7": ("iPad (A16) Wi-Fi", "A16 Bionic"),
        "iPad15,8": ("iPad (A16) 蜂窝版", "A16 Bionic"),
        "iPad13,18": ("iPad (第10代) Wi-Fi", "A14 Bionic"),
        "iPad13,19": ("iPad (第10代) 蜂窝版", "A14 Bionic"),
        "iPad12,1": ("iPad (第9代) Wi-Fi", "A13 Bionic"),
        "iPad12,2": ("iPad (第9代) 蜂窝版", "A13 Bionic"),
        "iPad14,1": ("iPad mini (第6代) Wi-Fi", "A15 Bionic"),
        "iPad14,2": ("iPad mini (第6代) 蜂窝版", "A15 Bionic"),
        "iPad16,1": ("iPad mini (A17 Pro) Wi-Fi", "A17 Pro"),
        "iPad16,2": ("iPad mini (A17 Pro) 蜂窝版", "A17 Pro"),
        "iPad14,3": ("iPad Air (第5代) Wi-Fi", "Apple M1"),
        "iPad14,4": ("iPad Air (第5代) 蜂窝版", "Apple M1"),
        "iPad14,8": ("iPad Air 11英寸 (M2) Wi-Fi", "Apple M2"),
        "iPad14,9": ("iPad Air 11英寸 (M2) 蜂窝版", "Apple M2"),
        "iPad14,10": ("iPad Air 13英寸 (M2) Wi-Fi", "Apple M2"),
        "iPad14,11": ("iPad Air 13英寸 (M2) 蜂窝版", "Apple M2"),
        "iPad15,3": ("iPad Air 11英寸 (M3) Wi-Fi", "Apple M3"),
        "iPad15,4": ("iPad Air 11英寸 (M3) 蜂窝版", "Apple M3"),
        "iPad15,5": ("iPad Air 13英寸 (M3) Wi-Fi", "Apple M3"),
        "iPad15,6": ("iPad Air 13英寸 (M3) 蜂窝版", "Apple M3"),
        "iPad13,4": ("iPad Pro 11英寸 (第3代)", "Apple M1"),
        "iPad13,5": ("iPad Pro 11英寸 (第3代)", "Apple M1"),
        "iPad13,6": ("iPad Pro 11英寸 (第3代)", "Apple M1"),
        "iPad13,7": ("iPad Pro 11英寸 (第3代)", "Apple M1"),
        "iPad13,8": ("iPad Pro 12.9英寸 (第5代)", "Apple M1"),
        "iPad13,9": ("iPad Pro 12.9英寸 (第5代)", "Apple M1"),
        "iPad13,10": ("iPad Pro 12.9英寸 (第5代)", "Apple M1"),
        "iPad13,11": ("iPad Pro 12.9英寸 (第5代)", "Apple M1"),
        "iPad14,3x": ("iPad Pro 11英寸 (第4代)", "Apple M2"),
        "iPad14,5": ("iPad Pro 12.9英寸 (第6代)", "Apple M2"),
        "iPad14,6": ("iPad Pro 12.9英寸 (第6代)", "Apple M2"),
        "iPad16,3": ("iPad Pro 11英寸 (M4)", "Apple M4"),
        "iPad16,4": ("iPad Pro 11英寸 (M4)", "Apple M4"),
        "iPad16,5": ("iPad Pro 13英寸 (M4)", "Apple M4"),
        "iPad16,6": ("iPad Pro 13英寸 (M4)", "Apple M4"),
        "iPhone15,4": ("iPhone 15", "A16 Bionic"),
        "iPhone15,5": ("iPhone 15 Plus", "A16 Bionic"),
        "iPhone16,1": ("iPhone 15 Pro", "A17 Pro"),
        "iPhone16,2": ("iPhone 15 Pro Max", "A17 Pro"),
        "iPhone17,3": ("iPhone 16", "A18"),
        "iPhone17,4": ("iPhone 16 Plus", "A18"),
        "iPhone17,1": ("iPhone 16 Pro", "A18 Pro"),
        "iPhone17,2": ("iPhone 16 Pro Max", "A18 Pro"),
        "iPhone17,5": ("iPhone 16e", "A18"),
        "iPhone19,2": ("iPhone 18 Pro", "A20 Pro"),
        "iPhone19,3": ("iPhone 18 Pro Max", "A20 Pro"),
        "iPhone19,7": ("iPhone 18 Pro Max", "A20 Pro")
    ]

    static var modelName: String {
        if machineIdentifier == "arm64" || machineIdentifier == "x86_64" {
            return "模拟器 (\(machineIdentifier))"
        }
        return knownModels[machineIdentifier]?.0 ?? UIDevice.current.model + " (\(machineIdentifier))"
    }

    static var chipName: String {
        knownModels[machineIdentifier]?.1 ?? "未知芯片"
    }

    static var systemName: String {
        "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
    }

    enum CoreKind {
        case efficiency // 能效核 E
        case performance // 性能核 P
    }

    // 每核 E/P 类型：iOS 没有公开接口能读某颗核是能效核还是性能核，
    // 这里按各机型公开规格（能效核数, 性能核数）映射，并假设核心序号
    // 前面是能效核、后面是性能核（如 iPad A16 为 3 能效 + 2 性能，
    // 即 C0~C2 标 E、C3~C4 标 P）。这是推测标注，不是系统读数；
    // 未知机型、或映射核数与实际读到的核数对不上时返回 nil，界面不标 E/P。
    static let knownCoreLayouts: [String: (efficiency: Int, performance: Int)] = [
        "iPad15,7": (3, 2), "iPad15,8": (3, 2), // iPad (A16)：5 核，3 能效 + 2 性能
        "iPad13,18": (4, 2), "iPad13,19": (4, 2), // A14
        "iPad12,1": (4, 2), "iPad12,2": (4, 2), // A13
        "iPad14,1": (4, 2), "iPad14,2": (4, 2), // A15
        "iPad16,1": (4, 2), "iPad16,2": (4, 2), // A17 Pro
        "iPad14,3": (4, 4), "iPad14,4": (4, 4), // M1 Air
        "iPad13,4": (4, 4), "iPad13,5": (4, 4), "iPad13,6": (4, 4), "iPad13,7": (4, 4), // M1 Pro 11"
        "iPad13,8": (4, 4), "iPad13,9": (4, 4), "iPad13,10": (4, 4), "iPad13,11": (4, 4), // M1 Pro 12.9"
        "iPad14,8": (4, 4), "iPad14,9": (4, 4), "iPad14,10": (4, 4), "iPad14,11": (4, 4), // M2 Air
        "iPad14,5": (4, 4), "iPad14,6": (4, 4), // M2 Pro 12.9"
        "iPad15,3": (4, 4), "iPad15,4": (4, 4), "iPad15,5": (4, 4), "iPad15,6": (4, 4), // M3 Air
        "iPhone15,4": (4, 2), "iPhone15,5": (4, 2), // A16（iPhone 版 6 核，与 iPad A16 不同）
        "iPhone16,1": (4, 2), "iPhone16,2": (4, 2), // A17 Pro
        "iPhone17,3": (4, 2), "iPhone17,4": (4, 2), // A18
        "iPhone17,1": (4, 2), "iPhone17,2": (4, 2), // A18 Pro
        "iPhone17,5": (4, 2), // A18（16e）
        "iPhone19,2": (4, 2), "iPhone19,3": (4, 2), "iPhone19,7": (4, 2) // A20 Pro：6 核，4 能效 + 2 性能（super 核）
        // M4 iPad Pro 同一标识有 9 核（6 能效+3 性能）与 10 核（6 能效+4 性能）
        // 两种版本，靠实际核数在 coreKinds 里区分，不放进此表。
    ]

    /// 按实际读到的总核数校验映射，返回每核类型；对不上或未知机型返回 nil。
    static func coreKinds(totalCores: Int) -> [CoreKind]? {
        let layout: (efficiency: Int, performance: Int)?
        switch machineIdentifier {
        case "iPad16,3", "iPad16,4", "iPad16,5", "iPad16,6": // M4 iPad Pro
            layout = totalCores == 9 ? (efficiency: 6, performance: 3)
                : (totalCores == 10 ? (efficiency: 6, performance: 4) : nil)
        default:
            layout = knownCoreLayouts[machineIdentifier]
        }
        guard let layout, layout.efficiency + layout.performance == totalCores else { return nil }
        return Array(repeating: .efficiency, count: layout.efficiency)
            + Array(repeating: .performance, count: layout.performance)
    }

    static var releaseYear: String {
        switch machineIdentifier {
        case "iPhone19,2", "iPhone19,3", "iPhone19,7": return "2026"
        case "iPad15,7", "iPad15,8", "iPad15,3", "iPad15,4", "iPad15,5", "iPad15,6": return "2025"
        case "iPad16,1", "iPad16,2", "iPad16,3", "iPad16,4", "iPad16,5", "iPad16,6": return "2024"
        case "iPad14,8", "iPad14,9", "iPad14,10", "iPad14,11": return "2024"
        case "iPad13,18", "iPad13,19", "iPad14,3", "iPad14,4": return "2022"
        case "iPad12,1", "iPad12,2", "iPad14,1", "iPad14,2": return "2021"
        default: return "—"
        }
    }
}

func formatBytes(_ bytes: Int64) -> String {
    let units = ["B", "KB", "MB", "GB", "TB"]
    var value = Double(bytes)
    var index = 0
    while value >= 1024 && index < units.count - 1 {
        value /= 1024
        index += 1
    }
    if index == 0 { return "\(bytes) B" }
    return String(format: "%.1f %@", value, units[index])
}

func formatSpeed(_ bytesPerSecond: Double) -> String {
    if bytesPerSecond < 1024 { return String(format: "%.0f B/s", bytesPerSecond) }
    if bytesPerSecond < 1024 * 1024 { return String(format: "%.1f K/s", bytesPerSecond / 1024) }
    return String(format: "%.2f MB/s", bytesPerSecond / 1024 / 1024)
}

func formatUptime(_ interval: TimeInterval) -> String {
    let total = Int(interval)
    let days = total / 86400
    let hours = (total % 86400) / 3600
    let minutes = (total % 3600) / 60
    if days > 0 { return "\(days)d \(hours):\(String(format: "%02d", minutes))" }
    return "\(hours):\(String(format: "%02d", minutes))"
}
