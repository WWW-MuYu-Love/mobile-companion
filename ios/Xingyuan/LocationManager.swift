import CoreLocation
import Foundation

/// 前台/后台位置共享：移动感知节流对齐安卓（移动最快 15s、静止约 55s 心跳）。
@MainActor
final class LocationManager: NSObject, ObservableObject {
    @Published var sharing = false
    @Published var continuous = false
    @Published var lastText = "未共享"
    @Published var lastError = ""
    @Published var authorization: CLAuthorizationStatus = .notDetermined

    private let manager = CLLocationManager()
    private let gateway = GatewayClient.shared
    private var lastUploadAt: Date = .distantPast
    private var lastUploaded: CLLocation?
    private var heartbeatTimer: Timer?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 25
        authorization = manager.authorizationStatus
    }

    func setSharing(_ on: Bool, continuous: Bool = false) {
        if on {
            self.continuous = continuous
            if continuous {
                manager.requestAlwaysAuthorization()
            } else {
                manager.requestWhenInUseAuthorization()
            }
            manager.allowsBackgroundLocationUpdates = continuous
            manager.pausesLocationUpdatesAutomatically = false
            manager.startUpdatingLocation()
            sharing = true
            lastText = "正在定位…"
            startHeartbeat()
        } else {
            sharing = false
            self.continuous = false
            manager.stopUpdatingLocation()
            manager.allowsBackgroundLocationUpdates = false
            heartbeatTimer?.invalidate()
            lastText = "位置共享已关闭"
            Task { await gateway.revokeLocation() }
        }
    }

    private func startHeartbeat() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 55, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.sharing else { return }
                if Date().timeIntervalSince(self.lastUploadAt) >= 50 {
                    await self.gateway.heartbeatLocation()
                }
            }
        }
    }

    private func maybeUpload(_ location: CLLocation) {
        let now = Date()
        let moved = lastUploaded.map { location.distance(from: $0) } ?? .infinity
        let elapsed = now.timeIntervalSince(lastUploadAt)
        guard elapsed >= 55 || (elapsed >= 15 && moved >= 25) || lastUploaded == nil else { return }
        lastUploadAt = now
        lastUploaded = location
        Task {
            let result = await gateway.uploadLocation(
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude,
                accuracy: max(location.horizontalAccuracy, 0),
                altitude: location.verticalAccuracy >= 0 ? location.altitude : nil,
                speed: location.speed,
                bearing: location.course,
                capturedAt: location.timestamp)
            if result.success {
                lastError = ""
                lastText = String(format: "已上报 · %.4f, %.4f · 精度 %.0fm",
                                  location.coordinate.latitude,
                                  location.coordinate.longitude,
                                  max(location.horizontalAccuracy, 0))
            } else {
                lastError = result.message
            }
        }
    }
}

extension LocationManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in authorization = manager.authorizationStatus }
    }

    nonisolated func locationManager(_ manager: CLLocationManager,
                                     didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in if sharing { maybeUpload(location) } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager,
                                     didFailWithError error: Error) {
        Task { @MainActor in lastError = error.localizedDescription }
    }
}
