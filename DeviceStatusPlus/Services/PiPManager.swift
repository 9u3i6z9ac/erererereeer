import AVFoundation
import AVKit
import CoreMedia
import UIKit

/// 真悬浮窗：借画中画（PiP）实现。
///
/// 原理：AVPictureInPictureController + AVSampleBufferDisplayLayer，
/// 每秒把指标画成一帧图，转成 CMSampleBuffer 喂给 layer，
/// PiP 小窗就能浮到其他 App 上面，数字持续更新。
///
/// 1.2 修「点不动」：旧版把 host view 设成 alpha 0.01 并垫在不透明的
/// SwiftUI 根视图下面，display layer 实际不可见，系统判定
/// isPictureInPicturePossible 为 false，重试几次后静默失败，用户点了
/// 跟没点一样。现在 host 是窗口最上层一个可见的小预览窗（不拦截触摸），
/// PiP 真正启动后隐藏；同时用 KVO 监听 isPictureInPicturePossible，
/// 状态文字常显，启动失败一定给出原因，绝不无反应。
///
/// 保活：Info.plist 开了 audio 后台模式，PiP 期间循环播放一段静音音频，
/// 切到别的 App 后进程不被挂起，帧循环才能继续。关掉 PiP 就停音频。
/// 代价是状态栏/控制中心会显示正在播放（静音），这是这类悬浮窗的通用做法。
final class PiPManager: NSObject, ObservableObject {
    static let shared = PiPManager()

    enum Mode: Equatable {
        case full        // CPU 使用率卡（图1）：大号总百分比 + 用户/系统 + 进度条
        case perCore     // 每核使用率卡（图3）：竖向柱 + 平均胶囊
        case chart       // 图表横幅（图2）：历史曲线 + 用户/系统 + 每核横条
        case compactCPU  // 简洁浮动窗口：左侧竖条风格，图标 + 大号百分比
        case network
        case clock
        case temperature
        case speed

        var title: String {
            switch self {
            case .full: return "浮动窗口"
            case .perCore: return "每核浮动窗口"
            case .chart: return "图表浮动窗口"
            case .compactCPU: return "简洁浮动窗口"
            case .network: return "网速悬浮窗"
            case .clock: return "时钟悬浮窗"
            case .temperature: return "温度悬浮窗"
            case .speed: return "速度计悬浮窗"
            }
        }

        /// 每帧画面尺寸。PiP 小窗宽高比由帧（和 host layer）决定，
        /// 两者比例必须一致。chart 4:1、compact 1:4 是很极端的比例，
        /// 系统可能钳制小窗比例，画面用 resizeAspect 不会变形。
        var frameSize: CGSize {
            switch self {
            case .full, .perCore: return CGSize(width: 680, height: 340)
            case .chart: return CGSize(width: 1200, height: 300)
            case .compactCPU: return CGSize(width: 160, height: 640)
            case .network, .clock, .temperature, .speed:
                return CGSize(width: 640, height: 360)
            }
        }

        /// App 内可见预览窗尺寸，与 frameSize 同比例。
        var hostSize: CGSize {
            switch self {
            case .full, .perCore: return CGSize(width: 300, height: 150)
            case .chart: return CGSize(width: 340, height: 85)
            case .compactCPU: return CGSize(width: 56, height: 224)
            case .network, .clock, .temperature, .speed:
                return CGSize(width: 288, height: 162)
            }
        }
    }

    @Published private(set) var isActive: Bool = false
    @Published private(set) var isStarting: Bool = false
    @Published private(set) var activeMode: Mode?
    @Published private(set) var statusText: String = "未开启"

    weak var monitor: SystemMonitor?
    /// 速度计模式的速度来源（m/s），由工具页注入传感器读数。
    var speedProvider: (() -> Double)?

    private var pipController: AVPictureInPictureController?
    private var displayLayer: AVSampleBufferDisplayLayer?
    private var hostView: UIView?
    private var possibleObservation: NSKeyValueObservation?
    private var startRequested = false
    private var frameTimer: Timer?
    private var frameIndex: Int64 = 0
    private var generation: Int = 0

    private var audioEngine: AVAudioEngine?
    private var audioPlayer: AVAudioPlayerNode?

    private override init() { super.init() }

    func toggle(_ mode: Mode) {
        if (isActive || isStarting), activeMode == mode {
            stop()
        } else {
            start(mode)
        }
    }

    func start(_ mode: Mode) {
        // 即时反馈：先把状态亮出来，点了绝不装没事。
        statusText = "正在启动\(mode.title)…"
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            statusText = "启动失败：此设备不支持画中画"
            return
        }
        // 已有 PiP 在跑/在启动时先停掉旧的，等它收尾再起新的（换模式）。
        if pipController != nil {
            stop()
            statusText = "正在切换到\(mode.title)…"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                self?.start(mode)
            }
            return
        }
        teardown()
        generation += 1
        let gen = generation
        activeMode = mode
        isStarting = true
        startRequested = false

        startSilentAudio()

        guard let window = keyWindow() else {
            statusText = "启动失败：找不到窗口，无法启动画中画"
            activeMode = nil
            isStarting = false
            stopSilentAudio()
            return
        }

        // host 必须是真正可见的：alpha 1、窗口最上层、右下角小预览。
        // 旧版 alpha 0.01 垫在根视图下面，layer 不可见，PiP 永远
        // isPictureInPicturePossible == false，这就是「点不动」的根源。
        // isUserInteractionEnabled = false 保证不挡下面的按钮触摸。
        let hostSize = mode.hostSize
        let bounds = window.bounds
        let origin: CGPoint
        if mode == .compactCPU {
            origin = CGPoint(x: 8, y: (bounds.height - hostSize.height) / 2)
        } else {
            origin = CGPoint(
                x: bounds.width - hostSize.width - 16,
                y: bounds.height - window.safeAreaInsets.bottom - hostSize.height - 76)
        }
        let host = UIView(frame: CGRect(origin: origin, size: hostSize))
        host.alpha = 1
        host.isUserInteractionEnabled = false
        host.backgroundColor = Self.cardBackground
        host.layer.cornerRadius = mode == .compactCPU ? 20 : 16
        host.layer.masksToBounds = true
        host.layer.borderWidth = 1
        host.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
        window.addSubview(host)
        hostView = host

        let layer = AVSampleBufferDisplayLayer()
        layer.frame = host.bounds
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = Self.cardBackground.cgColor
        host.layer.addSublayer(layer)
        displayLayer = layer
        setupTimebase(for: layer)

        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: layer,
            playbackDelegate: self)
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        pipController = controller

        // 先喂几帧，layer 有画面了 PiP 才肯启动。
        frameIndex = 0
        enqueueFrame()
        enqueueFrame()
        enqueueFrame()
        startFrameTimer()

        // KVO 监听系统何时允许 PiP，一允许立刻启动；同时保留轮询兜底，
        // 重试窗口拉长到约 10 秒，超时明确报失败原因。
        possibleObservation = controller.observe(
            \.isPictureInPicturePossible, options: [.initial, .new]
        ) { [weak self] ctrl, _ in
            DispatchQueue.main.async {
                self?.requestStartIfPossible(controller: ctrl, generation: gen)
            }
        }
        attemptStart(controller: controller, generation: gen, retriesLeft: 40)
    }

    func stop() {
        generation += 1
        let wasActive = pipController?.isPictureInPictureActive ?? false
        if wasActive, let controller = pipController {
            statusText = "正在关闭…"
            controller.stopPictureInPicture()
            // 真正的清理在 didStop 回调里做；兜底：1.2 秒后还没清理就强拆。
            let gen = generation
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                guard let self, self.generation == gen else { return }
                self.teardown()
                self.isActive = false
                self.isStarting = false
                self.activeMode = nil
                self.statusText = "未开启"
            }
        } else {
            teardown()
            isActive = false
            isStarting = false
            activeMode = nil
            statusText = "未开启"
        }
    }

    private func requestStartIfPossible(controller: AVPictureInPictureController,
                                        generation gen: Int) {
        guard gen == generation, !startRequested else { return }
        guard controller.isPictureInPicturePossible else { return }
        startRequested = true
        statusText = "正在启动…"
        controller.startPictureInPicture()
    }

    private func attemptStart(controller: AVPictureInPictureController,
                              generation gen: Int, retriesLeft: Int) {
        guard gen == generation, !startRequested else { return }
        requestStartIfPossible(controller: controller, generation: gen)
        if startRequested { return }
        if retriesLeft > 0 {
            if retriesLeft == 32 {
                statusText = "正在启动…（等待系统允许画中画）"
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.attemptStart(controller: controller,
                                   generation: gen,
                                   retriesLeft: retriesLeft - 1)
            }
        } else {
            statusText = "启动失败：系统一直不允许画中画，请确认 App 在前台后重试"
            teardown()
            isActive = false
            isStarting = false
            activeMode = nil
        }
    }

    private func teardown() {
        possibleObservation?.invalidate()
        possibleObservation = nil
        frameTimer?.invalidate()
        frameTimer = nil
        displayLayer?.flushAndRemoveImage()
        displayLayer?.removeFromSuperlayer()
        displayLayer = nil
        hostView?.removeFromSuperview()
        hostView = nil
        pipController = nil
        startRequested = false
        stopSilentAudio()
    }

    private func keyWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
    }

    // MARK: - 静音音频保活

    private func startSilentAudio() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            // 音频会话失败不致命，PiP 本身还能起，只是后台保活可能打折。
        }

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)
        guard let format,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100)
        else { return }
        buffer.frameLength = 44100
        // buffer 默认就是静音（全 0），不用填数据。
        engine.connect(player, to: engine.mainMixerNode, format: format)
        player.volume = 0.01
        do {
            try engine.start()
            player.scheduleBuffer(buffer, at: nil, options: .loops)
            player.play()
            audioEngine = engine
            audioPlayer = player
        } catch {
            audioEngine = nil
            audioPlayer = nil
        }
    }

    private func stopSilentAudio() {
        audioPlayer?.stop()
        audioEngine?.stop()
        audioPlayer = nil
        audioEngine = nil
        try? AVAudioSession.sharedInstance()
            .setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - 帧循环

    private func startFrameTimer() {
        frameTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.enqueueFrame()
            // PiP 保活期间顺手推 Live Activity（内部有节流）。
            LiveActivityManager.shared.updateIfNeeded()
        }
        RunLoop.main.add(timer, forMode: .common)
        frameTimer = timer
    }

    private func setupTimebase(for layer: AVSampleBufferDisplayLayer) {
        var timebase: CMTimebase?
        let status = CMTimebaseCreateWithSourceClock(
            allocator: kCFAllocatorDefault,
            sourceClock: CMClockGetHostTimeClock(),
            timebaseOut: &timebase)
        guard status == noErr, let timebase else { return }
        CMTimebaseSetTime(timebase, time: .zero)
        CMTimebaseSetRate(timebase, rate: 1.0)
        layer.controlTimebase = timebase
    }

    private func enqueueFrame() {
        guard let layer = displayLayer, let mode = activeMode else { return }
        if layer.status == .failed {
            layer.flush()
        }
        let image = renderFrame(mode: mode)
        guard let sampleBuffer = makeSampleBuffer(from: image,
                                                  presentationIndex: frameIndex)
        else { return }
        frameIndex += 1
        layer.enqueue(sampleBuffer)
    }

    private func makeSampleBuffer(from image: UIImage,
                                  presentationIndex: Int64) -> CMSampleBuffer? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width
        let height = cgImage.height

        var pixelBuffer: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true
        ]
        let createStatus = CVPixelBufferCreate(
            kCFAllocatorDefault, width, height,
            kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pixelBuffer)
        guard createStatus == kCVReturnSuccess, let pixelBuffer else { return nil }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(
            data: baseAddress, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: bytesPerRow,
            space: colorSpace, bitmapInfo: bitmapInfo)
        else { return nil }
        // CGContext 原点在左下，翻转一下免得画面上下颠倒。
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var formatDescription: CMVideoFormatDescription?
        let formatStatus = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDescription)
        guard formatStatus == noErr, let formatDescription else { return nil }

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 1),
            presentationTimeStamp: CMTime(value: presentationIndex, timescale: 1),
            decodeTimeStamp: .invalid)
        var sampleBuffer: CMSampleBuffer?
        let sampleStatus = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDescription,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer)
        guard sampleStatus == noErr, let sampleBuffer else { return nil }

        // 立刻显示这一帧，不等时间戳排队。
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(
                sampleBuffer, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(
                CFArrayGetValueAtIndex(attachments, 0),
                to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sampleBuffer
    }

    // MARK: - 画面绘制（按参考截图：深色圆角卡 + 绿色主色）

    static let cardBackground = UIColor(red: 0.04, green: 0.086, blue: 0.13, alpha: 1) // #0A1622
    private static let green = UIColor(red: 0.13, green: 0.85, blue: 0.35, alpha: 1)
    private static let orange = UIColor(red: 0.98, green: 0.55, blue: 0.12, alpha: 1)
    private static let track = UIColor(red: 0.12, green: 0.17, blue: 0.22, alpha: 1)
    private static let labelGray = UIColor(red: 0.62, green: 0.68, blue: 0.74, alpha: 1)

    private func renderFrame(mode: Mode) -> UIImage {
        let size = mode.frameSize
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            Self.cardBackground.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))

            switch mode {
            case .full: drawCPUCard(in: size)
            case .perCore: drawPerCoreCard(in: size)
            case .chart: drawChart(in: size)
            case .compactCPU: drawCompactStrip(in: size)
            case .network: drawNetwork(in: size)
            case .clock: drawClock(in: size)
            case .temperature: drawTemperature(in: size)
            case .speed: drawSpeed(in: size)
            }

            // 内描边，贴近截图的卡片边缘感（PiP 窗口本身也会圆角裁切）。
            let radius: CGFloat = mode == .compactCPU ? 44 : 30
            let border = UIBezierPath(
                roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: 1.5, dy: 1.5),
                cornerRadius: radius)
            UIColor.white.withAlphaComponent(0.08).setStroke()
            border.lineWidth = 3
            border.stroke()
        }
    }

    private var cpu: Double { monitor?.cpuPercent ?? 0 }
    private var cpuUser: Double { monitor?.cpuUserPercent ?? 0 }
    private var cpuSystem: Double { monitor?.cpuSystemPercent ?? 0 }
    private var cores: [Double] { monitor?.cpuCorePercents ?? [] }

    /// 图1：CPU 使用率卡。大号总百分比 + 右侧用户/系统 + 底部进度条。
    private func drawCPUCard(in size: CGSize) {
        drawIconChip(at: CGPoint(x: 36, y: 30), side: 46, symbol: "cpu")
        drawText("CPU 使用率", at: CGPoint(x: 98, y: 36),
                 font: .systemFont(ofSize: 34, weight: .semibold), color: .white)

        let numberSize = drawText("\(Int(cpu.rounded()))",
                                  at: CGPoint(x: 34, y: 96),
                                  font: .systemFont(ofSize: 148, weight: .bold),
                                  color: percentColor(cpu))
        drawText("%", at: CGPoint(x: 34 + numberSize.width + 14, y: 96 + 78),
                 font: .systemFont(ofSize: 54, weight: .semibold),
                 color: percentColor(cpu))

        drawLabelValue(rightX: size.width - 36, y: 128,
                       label: "用户", value: "\(Int(cpuUser.rounded()))%",
                       valueColor: Self.green)
        drawLabelValue(rightX: size.width - 36, y: 178,
                       label: "系统", value: "\(Int(cpuSystem.rounded()))%",
                       valueColor: Self.orange)

        let barRect = CGRect(x: 36, y: size.height - 52,
                             width: size.width - 72, height: 14)
        roundedFill(barRect, radius: 7, color: Self.track)
        let fillWidth = max(14, barRect.width * CGFloat(min(100, max(0, cpu)) / 100))
        roundedFill(CGRect(x: barRect.minX, y: barRect.minY,
                           width: fillWidth, height: barRect.height),
                    radius: 7, color: percentColor(cpu))
    }

    /// 图3：每核使用率卡。平均胶囊 + 竖向柱（柱顶数字、柱底 C0..Cn）。
    private func drawPerCoreCard(in size: CGSize) {
        drawIconChip(at: CGPoint(x: 36, y: 30), side: 46, symbol: "cpu")
        drawText("每核使用率", at: CGPoint(x: 98, y: 36),
                 font: .systemFont(ofSize: 34, weight: .semibold), color: .white)

        let values = cores.isEmpty ? [cpu] : cores
        let average = values.reduce(0, +) / Double(values.count)
        let capsuleText = "● 平均 \(Int(average.rounded()))%"
        let capsuleFont = UIFont.systemFont(ofSize: 27, weight: .semibold)
        let textWidth = (capsuleText as NSString)
            .size(withAttributes: [.font: capsuleFont]).width
        let capsuleRect = CGRect(x: size.width - 36 - textWidth - 36, y: 32,
                                 width: textWidth + 36, height: 44)
        roundedFill(capsuleRect, radius: 22,
                    color: Self.green.withAlphaComponent(0.18))
        drawText(capsuleText, at: CGPoint(x: capsuleRect.minX + 18, y: 39),
                 font: capsuleFont, color: Self.green)

        let areaX: CGFloat = 36
        let areaWidth = size.width - 72
        let slot = areaWidth / CGFloat(values.count)
        let barWidth = min(92, slot - 16)
        let barTop: CGFloat = 138
        let barHeight: CGFloat = 128
        let numberFont = UIFont.systemFont(ofSize: values.count <= 6 ? 30 : 22,
                                           weight: .bold)
        for (index, percent) in values.enumerated() {
            let centerX = areaX + slot * (CGFloat(index) + 0.5)
            drawTextCenteredAt("\(Int(percent.rounded()))", centerX: centerX, y: 94,
                               font: numberFont, color: percentColor(percent))
            let trackRect = CGRect(x: centerX - barWidth / 2, y: barTop,
                                   width: barWidth, height: barHeight)
            roundedFill(trackRect, radius: 10, color: Self.track)
            let fillHeight = barHeight * CGFloat(min(100, max(0, percent)) / 100)
            if fillHeight > 0 {
                // 填充自下而上，底部圆角、顶部直角近似截图效果。
                let fillRect = CGRect(x: trackRect.minX,
                                      y: trackRect.maxY - fillHeight,
                                      width: barWidth, height: fillHeight)
                let path = UIBezierPath(
                    roundedRect: fillRect,
                    byRoundingCorners: fillHeight >= barHeight - 10
                        ? [.allCorners] : [.bottomLeft, .bottomRight],
                    cornerRadii: CGSize(width: 10, height: 10))
                percentColor(percent).setFill()
                path.fill()
            }
            drawTextCenteredAt("C\(index)", centerX: centerX, y: barTop + barHeight + 10,
                               font: .systemFont(ofSize: 25, weight: .medium),
                               color: Self.labelGray)
        }
    }

    /// 图2：宽横幅。蓝色历史曲线 + 用户/系统图例 + 每核横条两列。
    private func drawChart(in size: CGSize) {
        let history = monitor?.cpuHistory ?? []
        let curveRect = CGRect(x: 36, y: 22, width: size.width - 72, height: 92)
        for fraction in [0.0, 0.5, 1.0] {
            let y = curveRect.minY + curveRect.height * CGFloat(fraction)
            UIColor.white.withAlphaComponent(0.06).setFill()
            UIRectFill(CGRect(x: curveRect.minX, y: y, width: curveRect.width, height: 1.5))
        }
        let samples = history.count >= 2 ? history : [cpu, cpu]
        let maxValue = min(100, max(40, (samples.max() ?? cpu) * 1.25))
        let points: [CGPoint] = samples.enumerated().map { index, value in
            let x = curveRect.minX
                + curveRect.width * CGFloat(index) / CGFloat(samples.count - 1)
            let y = curveRect.maxY
                - curveRect.height * CGFloat(min(maxValue, max(0, value)) / maxValue)
            return CGPoint(x: x, y: y)
        }
        if let first = points.first, let last = points.last {
            let fillPath = UIBezierPath()
            fillPath.move(to: CGPoint(x: first.x, y: curveRect.maxY))
            points.forEach { fillPath.addLine(to: $0) }
            fillPath.addLine(to: CGPoint(x: last.x, y: curveRect.maxY))
            fillPath.close()
            UIColor(red: 0.1, green: 0.55, blue: 1, alpha: 0.16).setFill()
            fillPath.fill()

            let linePath = UIBezierPath()
            linePath.move(to: first)
            points.dropFirst().forEach { linePath.addLine(to: $0) }
            linePath.lineWidth = 4
            linePath.lineJoinStyle = .round
            UIColor(red: 0.1, green: 0.6, blue: 1, alpha: 1).setStroke()
            linePath.stroke()
        }

        // 图例居中：●用户 x%  ●系统 y%
        let legendFont = UIFont.systemFont(ofSize: 27, weight: .medium)
        let userText = String(format: "● 用户 %.1f%%", cpuUser)
        let systemText = String(format: "● 系统 %.1f%%", cpuSystem)
        let userWidth = (userText as NSString).size(withAttributes: [.font: legendFont]).width
        let systemWidth = (systemText as NSString).size(withAttributes: [.font: legendFont]).width
        let legendX = (size.width - userWidth - systemWidth - 44) / 2
        drawText(userText, at: CGPoint(x: legendX, y: 126),
                 font: legendFont, color: Self.green)
        drawText(systemText, at: CGPoint(x: legendX + userWidth + 44, y: 126),
                 font: legendFont, color: Self.orange)

        // 每核横条两列：偶数核左列、奇数核右列（同截图 C0/C2/C4 | C1/C3）。
        let values = cores.isEmpty ? [cpu] : cores
        let rows = (values.count + 1) / 2
        let rowHeight: CGFloat = rows <= 3 ? 38 : max(24, 118 / CGFloat(rows))
        let columnWidth = (size.width - 72 - 48) / 2
        for (index, percent) in values.enumerated() {
            let column = index % 2
            let row = index / 2
            let x = 36 + CGFloat(column) * (columnWidth + 48)
            let y = 172 + CGFloat(row) * rowHeight
            drawText("C\(index)", at: CGPoint(x: x, y: y),
                     font: .systemFont(ofSize: 24, weight: .medium),
                     color: Self.labelGray)
            let barRect = CGRect(x: x + 54, y: y + 7,
                                 width: columnWidth - 54 - 52, height: 11)
            roundedFill(barRect, radius: 5.5, color: Self.track)
            let fillWidth = barRect.width * CGFloat(min(100, max(0, percent)) / 100)
            if fillWidth > 0 {
                roundedFill(CGRect(x: barRect.minX, y: barRect.minY,
                                   width: fillWidth, height: barRect.height),
                            radius: 5.5, color: percentColor(percent))
            }
            drawText("\(Int(percent.rounded()))",
                     at: CGPoint(x: x + columnWidth - 44, y: y),
                     font: .systemFont(ofSize: 24, weight: .semibold),
                     color: percentColor(percent))
        }
    }

    /// 简洁版：左边缘竖条。顶部图标，底部大号百分比竖排（数字 / %）。
    private func drawCompactStrip(in size: CGSize) {
        drawIconChip(at: CGPoint(x: (size.width - 56) / 2, y: 40),
                     side: 56, symbol: "cpu")
        drawTextCenteredAt("\(Int(cpu.rounded()))", centerX: size.width / 2,
                           y: size.height - 196,
                           font: .systemFont(ofSize: 78, weight: .bold),
                           color: percentColor(cpu))
        drawTextCenteredAt("%", centerX: size.width / 2,
                           y: size.height - 104,
                           font: .systemFont(ofSize: 46, weight: .semibold),
                           color: percentColor(cpu))
    }

    private func drawNetwork(in size: CGSize) {
        drawTextCentered("网速", in: size, yOffset: -120,
                         font: .systemFont(ofSize: 34, weight: .medium), color: Self.labelGray)
        drawTextCentered("↓ \(formatSpeed(monitor?.downloadSpeed ?? 0))", in: size,
                         yOffset: -46,
                         font: .systemFont(ofSize: 72, weight: .bold),
                         color: UIColor(red: 0.1, green: 0.75, blue: 0.95, alpha: 1))
        drawTextCentered("↑ \(formatSpeed(monitor?.uploadSpeed ?? 0))", in: size,
                         yOffset: 44,
                         font: .systemFont(ofSize: 72, weight: .bold), color: Self.green)
    }

    private func drawClock(in size: CGSize) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        drawTextCentered(formatter.string(from: Date()), in: size, yOffset: -36,
                         font: .systemFont(ofSize: 110, weight: .bold), color: .white)
        formatter.dateFormat = "yyyy年M月d日 EEEE"
        formatter.locale = Locale(identifier: "zh_CN")
        drawTextCentered(formatter.string(from: Date()), in: size, yOffset: 66,
                         font: .systemFont(ofSize: 34, weight: .medium), color: Self.labelGray)
    }

    private func drawTemperature(in size: CGSize) {
        let text: String
        let color: UIColor
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: text = "正常"; color = Self.green
        case .fair: text = "轻微发热"; color = .yellow
        case .serious: text = "明显发热"; color = Self.orange
        case .critical: text = "过热"; color = .red
        @unknown default: text = "未知"; color = Self.labelGray
        }
        drawTextCentered("热状态", in: size, yOffset: -104,
                         font: .systemFont(ofSize: 34, weight: .medium), color: Self.labelGray)
        drawTextCentered(text, in: size, yOffset: -24,
                         font: .systemFont(ofSize: 96, weight: .bold), color: color)
        drawTextCentered("iOS 不开放芯片温度读数", in: size, yOffset: 76,
                         font: .systemFont(ofSize: 26, weight: .regular), color: .gray)
    }

    private func drawSpeed(in size: CGSize) {
        let speed = speedProvider?() ?? -1
        let text = speed >= 0 ? String(format: "%.1f", speed * 3.6) : "—"
        drawTextCentered(text, in: size, yOffset: -36,
                         font: .systemFont(ofSize: 130, weight: .bold),
                         color: UIColor(red: 0.1, green: 0.75, blue: 0.95, alpha: 1))
        drawTextCentered("km/h", in: size, yOffset: 74,
                         font: .systemFont(ofSize: 36, weight: .medium), color: Self.labelGray)
    }

    // MARK: - 绘制小工具

    private func percentColor(_ percent: Double) -> UIColor {
        if percent >= 80 { return .red }
        if percent >= 50 { return Self.orange }
        return Self.green
    }

    private func roundedFill(_ rect: CGRect, radius: CGFloat, color: UIColor) {
        color.setFill()
        UIBezierPath(roundedRect: rect, cornerRadius: radius).fill()
    }

    private func drawIconChip(at origin: CGPoint, side: CGFloat, symbol: String) {
        roundedFill(CGRect(origin: origin, size: CGSize(width: side, height: side)),
                    radius: side * 0.28,
                    color: UIColor(red: 0.07, green: 0.15, blue: 0.27, alpha: 1))
        let config = UIImage.SymbolConfiguration(pointSize: side * 0.52, weight: .semibold)
        if let image = UIImage(systemName: symbol, withConfiguration: config)?
            .withTintColor(UIColor(red: 0.25, green: 0.7, blue: 1, alpha: 1),
                           renderingMode: .alwaysOriginal) {
            let imageSize = image.size
            image.draw(in: CGRect(
                x: origin.x + (side - imageSize.width) / 2,
                y: origin.y + (side - imageSize.height) / 2,
                width: imageSize.width, height: imageSize.height))
        }
    }

    /// 右对齐的「标签 数值」，标签灰、数值彩色（图1 右侧用户/系统）。
    private func drawLabelValue(rightX: CGFloat, y: CGFloat,
                                label: String, value: String, valueColor: UIColor) {
        let labelFont = UIFont.systemFont(ofSize: 29, weight: .medium)
        let valueFont = UIFont.systemFont(ofSize: 32, weight: .semibold)
        let valueWidth = (value as NSString).size(withAttributes: [.font: valueFont]).width
        let labelWidth = (label as NSString).size(withAttributes: [.font: labelFont]).width
        drawText(label, at: CGPoint(x: rightX - valueWidth - 14 - labelWidth, y: y + 3),
                 font: labelFont, color: Self.labelGray)
        drawText(value, at: CGPoint(x: rightX - valueWidth, y: y),
                 font: valueFont, color: valueColor)
    }

    @discardableResult
    private func drawText(_ text: String, at point: CGPoint,
                          font: UIFont, color: UIColor) -> CGSize {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color
        ]
        (text as NSString).draw(at: point, withAttributes: attributes)
        return (text as NSString).size(withAttributes: attributes)
    }

    private func drawTextCenteredAt(_ text: String, centerX: CGFloat, y: CGFloat,
                                    font: UIFont, color: UIColor) {
        let width = (text as NSString).size(withAttributes: [.font: font]).width
        drawText(text, at: CGPoint(x: centerX - width / 2, y: y),
                 font: font, color: color)
    }

    private func drawTextCentered(_ text: String, in size: CGSize,
                                  yOffset: CGFloat, font: UIFont, color: UIColor) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color
        ]
        let textSize = (text as NSString).size(withAttributes: attributes)
        let point = CGPoint(x: (size.width - textSize.width) / 2,
                            y: size.height / 2 + yOffset - textSize.height / 2)
        (text as NSString).draw(at: point, withAttributes: attributes)
    }
}

// MARK: - AVPictureInPictureControllerDelegate

extension PiPManager: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerWillStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController) {
        isStarting = true
        statusText = "正在启动…"
    }

    func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController) {
        isActive = true
        isStarting = false
        // PiP 小窗已经浮起来，App 内的预览 host 藏掉，免得留个空框。
        hostView?.isHidden = true
        statusText = "运行中，可切到其他 App"
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error) {
        statusText = "启动失败：\(error.localizedDescription)"
        teardown()
        isActive = false
        isStarting = false
        activeMode = nil
    }

    func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController) {
        // 用户点关闭或点展开回到 App，都会走到这里。
        teardown()
        isActive = false
        isStarting = false
        activeMode = nil
        statusText = "未开启"
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler
            completionHandler: @escaping (Bool) -> Void) {
        completionHandler(true)
    }
}

// MARK: - AVPictureInPictureSampleBufferPlaybackDelegate

extension PiPManager: AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureControllerTimeRangeForPlayback(
        _ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        // 直播式无限时长，小窗上不显示进度条拖动。
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    func pictureInPictureControllerIsPlaybackPaused(
        _ pictureInPictureController: AVPictureInPictureController) -> Bool {
        false
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
        // 尺寸变化不用处理，帧本身是固定比例。
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        setPlaying playing: Bool) {
        // 指标画面不接受暂停，保持一直刷新。
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping () -> Void) {
        // 直播式指标画面没有可快进/快退的内容，直接回调。
        completionHandler()
    }
}
