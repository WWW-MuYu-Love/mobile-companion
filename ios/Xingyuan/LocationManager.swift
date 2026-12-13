import CoreLocation
import Foundation

/// 前台/持续位置共享，对齐安卓：坐标上报四舍五入3位小数、节流55s/15s+25m、
/// 心跳保活、地点 payload、活动备注 label、轨迹采样。
@MainActor
final class LocationManager: NSObject, ObservableObject {
    static let shared = LocationManager()
    @Published var foregroundSharing = false
    @Published var continuousSharing = false
    @Published var lastText = "关闭 · 前台共享或持续共享均可随时停止"
    @Published var lastError = ""
    @Published var lastFixAt: Date?
    @Published var lastUploadAt: Date?
    @Published var providerText = "暂无"
    @Published var authorization: CLAuthorizationStatus = .notDetermined
    var sharing: Bool { foregroundSharing || continuousSharing }

    private let manager = CLLocationManager()
    private let gateway = GatewayClient.shared
    private var lastUploaded: CLLocation?
    private var heartbeatTimer: Timer?
    private var retryCount = 0

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 15
        authorization = manager.authorizationStatus
    }
    func setForeground(_ on: Bool) {
        if on {
            guard gateway.isPaired else { lastText = "请先完成配对"; return }
            manager.requestWhenInUseAuthorization()
            foregroundSharing = true; start()
        } else {
            foregroundSharing = false
            if !continuousSharing { stop(revoke: true) }
        }
    }
    func setContinuous(_ on: Bool) {
        if on {
            guard gateway.isPaired else { lastText = "请先完成配对"; return }
            manager.requestAlwaysAuthorization()
            continuousSharing = true
            manager.allowsBackgroundLocationUpdates = true
            manager.pausesLocationUpdatesAutomatically = false
            manager.showsBackgroundLocationIndicator = true
            start()
            lastText = "正在启动持续位置共享…"
        } else {
            continuousSharing = false
            manager.allowsBackgroundLocationUpdates = false
            if !foregroundSharing { stop(revoke: true) }
        }
    }
    private func start() {
        manager.startUpdatingLocation()
        if lastText.hasPrefix("关闭") { lastText = "等待新的定位结果…" }
        heartbeatTimer?.invalidate()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.sharing else { return }
                if let up = self.lastUploadAt, Date().timeIntervalSince(up) >= 300 {
                    let r = await self.gateway.heartbeatLocation()
                    if r.success { self.lastUploadAt = Date(); self.lastText = "已保活 · 位置共享在线" }
                    else if r.statusCode == 409 { self.lastText = "服务端位置已失效 · 正在等待新定位" }
                }
            }
        }
    }
    private func stop(revoke: Bool) {
        manager.stopUpdatingLocation()
        heartbeatTimer?.invalidate()
        lastText = "位置共享已关闭"
        if revoke { Task { await gateway.revokeLocation() } }
    }
    func forceUpload() {
        if let loc = PlaceStore.shared.lastLocation { upload(loc, force: true) }
    }
    private func maybeUpload(_ location: CLLocation) {
        PlaceStore.shared.recordSample(location)
        lastFixAt = location.timestamp
        providerText = "GPS · ±\(Int(max(location.horizontalAccuracy, 0))) 米"
        let moved = lastUploaded.map { location.distance(from: $0) } ?? .infinity
        let elapsed = lastUploadAt.map { Date().timeIntervalSince($0) } ?? .infinity
        guard elapsed >= 55 || (elapsed >= 15 && moved >= 25) || lastUploaded == nil else { return }
        upload(location, force: false)
    }
    private func upload(_ location: CLLocation, force: Bool) {
        lastUploaded = location
        let note = PlaceStore.shared.customNote.trimmingCharacters(in: .whitespaces)
        let label = note.isEmpty ? "" : "活动备注：\(note)"
        let place = PlaceStore.shared.currentPlacePayload()
        Task {
            let r = await gateway.uploadLocation(
                latitude: (location.coordinate.latitude * 1000).rounded() / 1000,
                longitude: (location.coordinate.longitude * 1000).rounded() / 1000,
                accuracy: max(location.horizontalAccuracy, 0),
                altitude: location.verticalAccuracy >= 0 ? location.altitude : nil,
                speed: location.speed, bearing: location.course,
                capturedAt: location.timestamp, label: label, place: place)
            if r.success {
                retryCount = 0; lastError = ""; lastUploadAt = Date()
                var suffix = ""
                if let place, place["matched"] as? Bool == true {
                    suffix = " · 已在\(place["name"] as? String ?? "")"
                } else if let place, place["confidence"] as? String == "boundary_uncertain" {
                    suffix = " · 接近\(place["name"] as? String ?? "")"
                }
                lastText = String(format: "Bot 已接收 · %.4f, %.4f · ±%.0fm%@",
                                  location.coordinate.latitude, location.coordinate.longitude,
                                  max(location.horizontalAccuracy, 0), suffix)
            } else {
                retryCount += 1; lastError = r.message
                lastText = "位置上报失败：\(r.message) · 将自动重试"
            }
        }
    }
}
extension LocationManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            authorization = manager.authorizationStatus
            if authorization == .denied || authorization == .restricted {
                lastText = "位置权限仍未授予"
            }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in if sharing { maybeUpload(location) } }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            lastError = error.localizedDescription
            lastText = "系统定位服务暂不可用 · 保持开启并自动重试"
        }
    }
}
