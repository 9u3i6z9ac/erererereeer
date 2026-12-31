import Foundation
import CoreMotion
import CoreLocation
import AVFoundation
import UIKit

final class SensorManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var latitude: Double?
    @Published var longitude: Double?
    @Published var altitude: Double?
    @Published var speed: Double = -1 // m/s, -1 无效
    @Published var heading: Double?
    @Published var accelerationText: String = "—"
    @Published var gyroText: String = "—"
    @Published var magnetometerText: String = "—"
    @Published var pressureText: String = "—"
    @Published var stepsText: String = "—"
    @Published var locationStatus: String = "未申请定位权限"

    private let motion = CMMotionManager()
    private let altimeter = CMAltimeter()
    private let pedometer = CMPedometer()
    private let locationManager = CLLocationManager()
    private var started = false

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func start() {
        guard !started else { return }
        started = true

        locationManager.requestWhenInUseAuthorization()
        locationManager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            locationManager.startUpdatingHeading()
        }

        if motion.isAccelerometerAvailable {
            motion.accelerometerUpdateInterval = 0.5
            motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
                guard let a = data?.acceleration else { return }
                self?.accelerationText = String(format: "x %.2f  y %.2f  z %.2f (g)", a.x, a.y, a.z)
            }
        } else {
            accelerationText = "此设备无加速计"
        }

        if motion.isGyroAvailable {
            motion.gyroUpdateInterval = 0.5
            motion.startGyroUpdates(to: .main) { [weak self] data, _ in
                guard let r = data?.rotationRate else { return }
                self?.gyroText = String(format: "x %.2f  y %.2f  z %.2f (rad/s)", r.x, r.y, r.z)
            }
        } else {
            gyroText = "此设备无陀螺仪"
        }

        if motion.isMagnetometerAvailable {
            motion.magnetometerUpdateInterval = 0.5
            motion.startMagnetometerUpdates(to: .main) { [weak self] data, _ in
                guard let f = data?.magneticField else { return }
                self?.magnetometerText = String(format: "x %.1f  y %.1f  z %.1f (µT)", f.x, f.y, f.z)
            }
        } else {
            magnetometerText = "此设备无磁力计"
        }

        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: .main) { [weak self] data, _ in
                guard let data else { return }
                let kpa = data.pressure.doubleValue
                self?.pressureText = String(format: "%.2f kPa，相对高度 %.1f m", kpa, data.relativeAltitude.doubleValue)
            }
        } else {
            pressureText = "此设备无气压计"
        }

        if CMPedometer.isStepCountingAvailable() {
            let startOfDay = Calendar.current.startOfDay(for: Date())
            pedometer.queryPedometerData(from: startOfDay, to: Date()) { [weak self] data, _ in
                DispatchQueue.main.async {
                    if let steps = data?.numberOfSteps {
                        self?.stepsText = "今日 \(steps) 步"
                    } else {
                        self?.stepsText = "暂无步数数据（需运动权限）"
                    }
                }
            }
        } else {
            stepsText = "此设备不支持计步"
        }
    }

    // MARK: CLLocationManagerDelegate

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        latitude = location.coordinate.latitude
        longitude = location.coordinate.longitude
        altitude = location.altitude
        speed = location.speed
        locationStatus = "定位中"
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        heading = newHeading.magneticHeading
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            locationStatus = "已授权"
            manager.startUpdatingLocation()
        case .denied, .restricted:
            locationStatus = "定位被拒绝，请到系统设置打开"
        case .notDetermined:
            locationStatus = "未申请定位权限"
        @unknown default:
            locationStatus = "未知状态"
        }
    }

    var microphoneStatus: String {
        switch AVAudioSession.sharedInstance().recordPermission {
        case .granted: return "已授权"
        case .denied: return "已拒绝"
        case .undetermined: return "未申请"
        @unknown default: return "未知"
        }
    }

    func requestMicrophone() {
        AVAudioSession.sharedInstance().requestRecordPermission { _ in }
    }
}
