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
    private var didRequestAlwaysUpgrade = false
    var permissionDenied: Bool { authorization == .denied || authorization == .restricted }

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
            foregroundSharing = true
            ensureAuthorization()
        } else {
            foregroundSharing = false
            if !continuousSharing { stop(revoke: true) }
        }
    }
    func setContinuous(_ on: Bool) {
        if on {
            guard gateway.isPaired else { lastText = "请先完成配对"; return }
            continuousSharing = true
            ensureAuthorization()
            if authorization == .authorizedAlways { lastText = "正在启动持续位置共享…" }
        } else {
            continuousSharing = false
            didRequestAlwaysUpgrade = false
            manager.allowsBackgroundLocationUpdates = false
            if !foregroundSharing { stop(revoke: true) }
        }
    }
    /// kCLErrorDomain error 1 (kCLErrorDenied) 的根源多半在这里：未授权就
    /// startUpdatingLocation 只会立刻失败，且 denied 后系统不再弹窗。
    /// 所以先按授权状态走：未决定先弹「使用期间」授权（持续共享也一样，
    /// 拿到后再申请升级「始终」；直接 requestAlways 在未决定时也只弹
    /// 使用期间）；已拒绝只能引导去系统设置，开关意图保留，用户在设置里
    /// 打开后 locationManagerDidChangeAuthorization 会自动恢复上报。
    private func ensureAuthorization() {
        authorization = manager.authorizationStatus
        switch authorization {
        case .notDetermined:
            lastText = "等待位置授权…"
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            notePermissionDenied()
        case .authorizedWhenInUse:
            if continuousSharing { requestAlwaysUpgrade() }
            start()
        case .authorizedAlways:
            applyContinuousFlags()
            start()
        @unknown default:
            start()
        }
    }
    private func requestAlwaysUpgrade() {
        guard !didRequestAlwaysUpgrade else { return }
        didRequestAlwaysUpgrade = true
        manager.requestAlwaysAuthorization()
    }
    private func applyContinuousFlags() {
        guard continuousSharing, authorization == .authorizedAlways else { return }
        manager.allowsBackgroundLocationUpdates = true
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
    }
    private func notePermissionDenied() {
        manager.stopUpdatingLocation()
        heartbeatTimer?.invalidate()
        lastError = "位置权限未授予"
        lastText = "位置权限未授予 · 请到系统设置 > 手机陪伴终端 > 位置开启（或检查定位服务总开关），开启后自动恢复"
    }
    private func start() {
        guard authorization == .authorizedWhenInUse || authorization == .authorizedAlways else { return }
        manager.startUpdatingLocation()
        if lastText.hasPrefix("关闭") || lastText.contains("权限未授予") || lastText.hasPrefix("等待位置授权") {
            lastText = "等待新的定位结果…"
        }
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
        lastError = ""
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
            switch authorization {
            case .denied, .restricted:
                if sharing { notePermissionDenied() }
                else { lastText = "位置权限仍未授予" }
            case .authorizedWhenInUse, .authorizedAlways:
                lastError = ""
                if authorization == .authorizedAlways { didRequestAlwaysUpgrade = false }
                // 授权刚拿到（含用户去系统设置打开后回来）：之前 startUpdating
                // 已因 denied 停掉，必须在这里重新启动，否则开关开着却永远没定位。
                if sharing { ensureAuthorization() }
            case .notDetermined:
                break
            @unknown default:
                break
            }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in if sharing { maybeUpload(location) } }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            // denied 是永久失败（没权限/定位总开关关），不会自动重试好，
            // 不能和 locationUnknown 这种暂时拿不到信号混为一谈。
            if let clError = error as? CLError {
                switch clError.code {
                case .denied:
                    notePermissionDenied()
                    return
                case .locationUnknown:
                    lastText = "暂时拿不到定位信号 · 保持开启并自动重试"
                    return
                default:
                    break
                }
            }
            lastError = "定位失败（\((error as NSError).code)）"
            lastText = "系统定位服务暂不可用 · 保持开启并自动重试"
        }
    }
}
