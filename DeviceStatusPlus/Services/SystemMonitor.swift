import Foundation
import UIKit
import Darwin

final class SystemMonitor: ObservableObject {
    @Published var cpuPercent: Double = 0
    /// CPU 用户态占比（%），含 nice，与 cpuSystemPercent 之和约等于 cpuPercent。
    @Published var cpuUserPercent: Double = 0
    /// CPU 系统态（内核）占比（%）。
    @Published var cpuSystemPercent: Double = 0
    @Published var cpuHistory: [Double] = []
    /// 每核使用率（%），下标即核心序号 C0、C1…，由 host_processor_info 真读。
    @Published var cpuCorePercents: [Double] = []
    /// 每核最近 60 秒使用率历史，供 CPU 详情页「历史」使用。
    @Published var cpuCoreHistory: [[Double]] = []
    @Published var memoryUsed: Int64 = 0
    @Published var memoryTotal: Int64 = 0
    @Published var memoryPercent: Double = 0
    @Published var memoryHistory: [Double] = []
    @Published var storageTotal: Int64 = 0
    @Published var storageFree: Int64 = 0
    @Published var storagePercent: Double = 0
    @Published var batteryLevel: Float = -1
    @Published var batteryState: UIDevice.BatteryState = .unknown
    @Published var downloadSpeed: Double = 0
    @Published var uploadSpeed: Double = 0
    @Published var totalDownloaded: Int64 = 0
    @Published var totalUploaded: Int64 = 0
    @Published var networkHistory: [Double] = []
    @Published var uptime: TimeInterval = 0

    private var timer: Timer?
    private var previousCPUTicks: (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)?
    private var previousCoreTicks: [(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)] = []
    private var previousNetwork: (received: Int64, sent: Int64, date: Date)?
    private var cpuHighSeconds: Int = 0
    private var wasCharging: Bool = false
    private var notifiedChargeComplete: Bool = false

    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        memoryTotal = Int64(ProcessInfo.processInfo.physicalMemory)
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    deinit { timer?.invalidate() }

    func refresh() {
        uptime = ProcessInfo.processInfo.systemUptime
        updateCPU()
        updateCPUCores()
        updateMemory()
        updateStorage()
        updateBattery()
        updateNetwork()
        checkAlerts()
    }

    // MARK: - CPU (host_statistics / HOST_CPU_LOAD_INFO)

    private func updateCPU() {
        var size = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        var info = host_cpu_load_info_data_t()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &size)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let ticks = info.cpu_ticks
        let current = (user: ticks.0, system: ticks.1, idle: ticks.2, nice: ticks.3)
        if let previous = previousCPUTicks {
            let userDiff = Double(current.user &- previous.user)
            let systemDiff = Double(current.system &- previous.system)
            let idleDiff = Double(current.idle &- previous.idle)
            let niceDiff = Double(current.nice &- previous.nice)
            let total = userDiff + systemDiff + idleDiff + niceDiff
            if total > 0 {
                cpuUserPercent = min(100, max(0, (userDiff + niceDiff) / total * 100))
                cpuSystemPercent = min(100, max(0, systemDiff / total * 100))
                cpuPercent = min(100, max(0, (userDiff + systemDiff + niceDiff) / total * 100))
            }
        }
        previousCPUTicks = current
        cpuHistory.append(cpuPercent)
        if cpuHistory.count > 60 { cpuHistory.removeFirst(cpuHistory.count - 60) }
    }

    // MARK: - 每核 CPU (host_processor_info / PROCESSOR_CPU_LOAD_INFO)
    //
    // 真读每核 ticks，与上一秒做差值算使用率：
    // 使用率 = (user + system + nice) 差值 / 全部差值。
    // 注意：这里只能拿到每核忙闲，拿不到每核是能效核还是性能核，
    // E/P 标注靠 DeviceInfo 按机型规格映射推测，见 DeviceInfo.coreKinds。

    private func updateCPUCores() {
        var processorCount: natural_t = 0
        var processorInfo: processor_info_array_t?
        var processorInfoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO,
                                         &processorCount, &processorInfo, &processorInfoCount)
        guard result == KERN_SUCCESS, let info = processorInfo else { return }
        defer {
            vm_deallocate(mach_task_self_,
                          vm_address_t(bitPattern: UnsafeRawPointer(info)),
                          vm_size_t(processorInfoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }

        let coreCount = Int(processorCount)
        let statesPerCore = Int(CPU_STATE_MAX)
        var current: [(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)] = []
        current.reserveCapacity(coreCount)
        for core in 0..<coreCount {
            let base = core * statesPerCore
            current.append((
                user: UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]),
                system: UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]),
                idle: UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]),
                nice: UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)])
            ))
        }

        if previousCoreTicks.count == coreCount {
            cpuCorePercents = (0..<coreCount).map { core in
                let now = current[core]
                let previous = previousCoreTicks[core]
                let userDiff = Double(now.user &- previous.user)
                let systemDiff = Double(now.system &- previous.system)
                let idleDiff = Double(now.idle &- previous.idle)
                let niceDiff = Double(now.nice &- previous.nice)
                let total = userDiff + systemDiff + idleDiff + niceDiff
                guard total > 0 else { return 0 }
                return min(100, max(0, (userDiff + systemDiff + niceDiff) / total * 100))
            }
        } else {
            // 第一帧没有上一秒样本，先占位为 0，下一秒起就是真实差值。
            cpuCorePercents = Array(repeating: 0, count: coreCount)
            cpuCoreHistory = Array(repeating: [], count: coreCount)
        }
        previousCoreTicks = current

        if cpuCoreHistory.count != coreCount {
            cpuCoreHistory = Array(repeating: [], count: coreCount)
        }
        for core in 0..<coreCount {
            cpuCoreHistory[core].append(cpuCorePercents[core])
            if cpuCoreHistory[core].count > 60 {
                cpuCoreHistory[core].removeFirst(cpuCoreHistory[core].count - 60)
            }
        }
    }

    // MARK: - Memory (host_statistics64 / HOST_VM_INFO64)

    private func updateMemory() {
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)

        var size = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        var stats = vm_statistics64_data_t()
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &size)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let usedPages = Int64(stats.active_count) + Int64(stats.wire_count) + Int64(stats.compressor_page_count)
        memoryUsed = usedPages * Int64(pageSize)
        if memoryTotal > 0 {
            memoryPercent = min(100, Double(memoryUsed) / Double(memoryTotal) * 100)
        }
        memoryHistory.append(memoryPercent)
        if memoryHistory.count > 60 { memoryHistory.removeFirst(memoryHistory.count - 60) }
    }

    // MARK: - Storage

    private func updateStorage() {
        if let attributes = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
           let total = attributes[.systemSize] as? NSNumber,
           let free = attributes[.systemFreeSize] as? NSNumber {
            storageTotal = total.int64Value
            storageFree = free.int64Value
            if storageTotal > 0 {
                storagePercent = Double(storageTotal - storageFree) / Double(storageTotal) * 100
            }
        }
    }

    // MARK: - Battery

    private func updateBattery() {
        batteryLevel = UIDevice.current.batteryLevel
        batteryState = UIDevice.current.batteryState
    }

    var batteryStateText: String {
        switch batteryState {
        case .charging: return "正在充电"
        case .full: return "已充满"
        case .unplugged: return "未连接电源"
        default: return "未知"
        }
    }

    // MARK: - Network (getifaddrs)

    private func updateNetwork() {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return }
        defer { freeifaddrs(interfaces) }

        var received: Int64 = 0
        var sent: Int64 = 0
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            let interface = current.pointee
            if let address = interface.ifa_addr,
               address.pointee.sa_family == UInt8(AF_LINK),
               let name = interface.ifa_name,
               String(cString: name) != "lo0",
               let dataPointer = interface.ifa_data {
                let data = dataPointer.assumingMemoryBound(to: if_data.self).pointee
                received += Int64(data.ifi_ibytes)
                sent += Int64(data.ifi_obytes)
            }
            pointer = interface.ifa_next
        }

        totalDownloaded = received
        totalUploaded = sent
        let now = Date()
        if let previous = previousNetwork {
            let elapsed = now.timeIntervalSince(previous.date)
            if elapsed > 0 {
                downloadSpeed = max(0, Double(received - previous.received) / elapsed)
                uploadSpeed = max(0, Double(sent - previous.sent) / elapsed)
            }
        }
        previousNetwork = (received, sent, now)
        networkHistory.append(downloadSpeed)
        if networkHistory.count > 60 { networkHistory.removeFirst(networkHistory.count - 60) }
    }

    // MARK: - Alerts / local notifications

    private func checkAlerts() {
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: "notificationsEnabled") as? Bool ?? true
        guard enabled else { return }

        let batteryThreshold = defaults.object(forKey: "batteryThreshold") as? Double ?? 20
        let storageFreeThreshold = defaults.object(forKey: "storageFreeThreshold") as? Double ?? 10
        let cpuThreshold = defaults.object(forKey: "cpuThreshold") as? Double ?? 85
        let cpuDuration = defaults.object(forKey: "cpuDurationSeconds") as? Double ?? 30

        // 低电量
        if batteryLevel >= 0, batteryState == .unplugged,
           Double(batteryLevel * 100) <= batteryThreshold {
            NotificationManager.shared.send(
                identifier: "low-battery",
                title: "电量低",
                body: "当前电量 \(Int(batteryLevel * 100))%，已低于 \(Int(batteryThreshold))%，记得充电。")
        }

        // 存储不足
        if storageTotal > 0 {
            let freePercent = Double(storageFree) / Double(storageTotal) * 100
            if freePercent <= storageFreeThreshold {
                NotificationManager.shared.send(
                    identifier: "low-storage",
                    title: "存储空间不足",
                    body: "可用空间只剩 \(formatBytes(storageFree))（\(String(format: "%.1f", freePercent))%）。")
            }
        }

        // CPU 持续高负载
        if cpuPercent >= cpuThreshold {
            cpuHighSeconds += 1
            if Double(cpuHighSeconds) >= cpuDuration {
                NotificationManager.shared.send(
                    identifier: "high-cpu",
                    title: "CPU 持续高负载",
                    body: "CPU 已连续 \(Int(cpuDuration)) 秒高于 \(Int(cpuThreshold))%，当前 \(String(format: "%.1f", cpuPercent))%。")
                cpuHighSeconds = 0
            }
        } else {
            cpuHighSeconds = 0
        }

        // 充电完成
        let charging = batteryState == .charging
        if batteryState == .full, wasCharging, !notifiedChargeComplete {
            NotificationManager.shared.send(
                identifier: "charge-complete",
                title: "充电完成",
                body: "电池已充满，可以拔掉充电器了。")
            notifiedChargeComplete = true
        }
        if batteryState == .unplugged { notifiedChargeComplete = false }
        wasCharging = charging || batteryState == .full
    }
}
