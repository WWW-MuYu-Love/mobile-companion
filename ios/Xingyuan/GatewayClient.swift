import Foundation
import UIKit

struct GatewayResult {
    var success: Bool
    var statusCode: Int
    var body: [String: Any]?
    var message: String
    var data: [String: Any]? { body?["data"] as? [String: Any] }
}

struct GameItem: Identifiable {
    var id: String { type }
    var type: String
    var label: String
    var description: String
    var enabled: Bool
}

/// Reality Companion 移动网关客户端，协议对齐安卓 GatewayClient.kt：
/// 根路径接口、X-Companion-Mobile-Token 头、{ok,data,message} 信封、
/// 404 回落旧前缀、401 用保存的配对令牌自动重配对重试一次。
final class GatewayClient {
    static let shared = GatewayClient()
    private let defaults = UserDefaults.standard
    private var lastRepairAt: Date = .distantPast
    private let repairLock = NSLock()

    var baseUrl: String {
        get { defaults.string(forKey: "base_url") ?? "" }
        set { defaults.set(Self.normalize(newValue), forKey: "base_url") }
    }
    var userId: String {
        get { defaults.string(forKey: "user_id") ?? "" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespaces), forKey: "user_id") }
    }
    var pairingToken: String {
        get { Keychain.get("pairing_token") }
        set { Keychain.set("pairing_token", newValue) }
    }
    var sessionToken: String {
        get { Keychain.get("session_token") }
        set { Keychain.set("session_token", newValue) }
    }
    var isPaired: Bool { !sessionToken.isEmpty && !baseUrl.isEmpty && !userId.isEmpty }

    static func normalize(_ value: String) -> String {
        var v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        while v.hasSuffix("/") { v.removeLast() }
        return v
    }

    // MARK: - 接口

    func health(base: String) async -> GatewayResult {
        let result = await request("/health", method: "GET", payload: nil,
                                   token: "", targetBase: Self.normalize(base), allowRepair: false)
        if result.success, (result.data?["service"] as? String) != "reality_companion_mobile" {
            return GatewayResult(success: false, statusCode: result.statusCode,
                                 body: result.body, message: "该地址不是 Reality Companion 移动网关")
        }
        return result
    }

    func pair(base: String, pairing: String, requestedUserId: String) async -> GatewayResult {
        let pairing = pairing.trimmingCharacters(in: .whitespacesAndNewlines)
        let effective = pairing.isEmpty ? pairingToken : pairing
        guard !effective.isEmpty else {
            return GatewayResult(success: false, statusCode: 0, body: nil, message: "请填写配对令牌")
        }
        return await pairSync(base: Self.normalize(base), pairing: effective, user: requestedUserId)
    }

    private func pairSync(base: String, pairing: String, user: String) async -> GatewayResult {
        guard !base.isEmpty else {
            return GatewayResult(success: false, statusCode: 0, body: nil,
                                 message: "请先填写 Reality Companion 移动网关地址")
        }
        let payload: [String: Any] = [
            "user_id": user.trimmingCharacters(in: .whitespaces),
            "device_name": "手机陪伴终端 iOS",
        ]
        let result = await execute("/pair", method: "POST", payload: payload,
                                   token: pairing, target: base, timeout: 15)
        guard result.success else { return result }
        let session = (result.data?["session_token"] as? String ?? "")
            .trimmingCharacters(in: .whitespaces)
        let pairedUser = (result.data?["user_id"] as? String ?? "")
            .trimmingCharacters(in: .whitespaces)
        guard !session.isEmpty, !pairedUser.isEmpty else {
            return GatewayResult(success: false, statusCode: 502, body: result.body,
                                 message: "配对响应缺少会话令牌或用户 ID")
        }
        baseUrl = base
        pairingToken = pairing   // 保留，服务端重启清会话时自动重配对
        sessionToken = session
        userId = pairedUser
        return result
    }

    func status() async -> GatewayResult {
        await request("/status", method: "GET", payload: nil, token: sessionToken)
    }

    func fetchPersona() async -> GatewayResult {
        await request("/persona", method: "GET", payload: nil, token: sessionToken)
    }
    /// Bot 头像：网关 GET /avatar 代理到 Together（QQ 头像/默认图），二进制非 JSON 信封。
    func fetchAvatar() async -> Data? {
        guard isPaired, let url = URL(string: baseUrl + "/avatar") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue(sessionToken, forHTTPHeaderField: "X-Companion-Mobile-Token")
        req.setValue("image/*", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (200...299).contains((response as? HTTPURLResponse)?.statusCode ?? 0),
              !data.isEmpty, UIImage(data: data) != nil else { return nil }
        return data
    }
    func savePersona(name: String) async -> GatewayResult {
        await request("/persona", method: "POST",
                      payload: ["bot_name": String(name.trimmingCharacters(in: .whitespaces).prefix(12))],
                      token: sessionToken)
    }
    func reportDeviceActivity(privacyMode: Bool) async -> GatewayResult {
        // iOS 无使用情况访问，活动摘要占位上报空类别（安卓为 AppActivityCollector）
        await request("/device/activity", method: "POST", payload: [
            "app_id": "", "app_label": "", "display_title": "", "category": "other",
            "music_playing": false, "music_source": "", "privacy_mode": privacyMode,
            "consent": true, "app_state": "foreground",
            "captured_at": Int64(Date().timeIntervalSince1970 * 1000)], token: sessionToken)
    }
    var clientId: String {
        if let v = defaults.string(forKey: "client_id"), !v.isEmpty { return v }
        let v = "ios-" + UUID().uuidString; defaults.set(v, forKey: "client_id"); return v
    }

    func createRoom(mode: String, requestId: String) async -> GatewayResult {
        // client 标记：网关据此允许统一代理下的 LAN 明文通话（安卓为 android_native）
        let payload: [String: Any] = ["mode": mode, "client": "ios_native", "request_id": requestId]
        return await request("/room/create", method: "POST", payload: payload,
                             token: sessionToken, timeout: 90)
    }

    func createGameRoom(gameType: String, requestId: String) async -> GatewayResult {
        let payload: [String: Any] = ["game_type": gameType, "request_id": requestId]
        return await request("/game/room/create", method: "POST", payload: payload,
                             token: sessionToken, timeout: 90)
    }

    func prepareRooms() async -> GatewayResult {
        await request("/room/prepare", method: "POST", payload: [:], token: sessionToken)
    }

    @discardableResult
    func reportDeviceStatus(appState: String) async -> GatewayResult {
        await MainActor.run { UIDevice.current.isBatteryMonitoringEnabled = true }
        let level = await MainActor.run { UIDevice.current.batteryLevel }
        let state = await MainActor.run { UIDevice.current.batteryState }
        var payload: [String: Any] = [
            "app_state": appState,
            "charging": state == .charging || state == .full,
            "device_name": await MainActor.run { UIDevice.current.name },
            "platform": "ios",
            "captured_at": Int64(Date().timeIntervalSince1970 * 1000),
        ]
        if level >= 0 { payload["battery_percent"] = Int(level * 100) }
        return await request("/device/status", method: "POST", payload: payload, token: sessionToken)
    }

    @discardableResult
    func uploadLocation(latitude: Double, longitude: Double, accuracy: Double,
                        altitude: Double?, speed: Double, bearing: Double,
                        capturedAt: Date, label: String = "", place: [String: Any]? = nil) async -> GatewayResult {
        var payload: [String: Any] = [
            "latitude": latitude, "longitude": longitude,
            "accuracy_m": accuracy, "speed_mps": max(speed, 0),
            "bearing": bearing >= 0 ? bearing : 0,
            "captured_at": Int64(capturedAt.timeIntervalSince1970 * 1000),
            "label": label,
        ]
        if let altitude { payload["altitude_m"] = altitude }
        if let place { payload["place"] = place }
        return await request("/location", method: "POST", payload: payload, token: sessionToken)
    }

    func heartbeatLocation() async -> GatewayResult {
        await request("/location/heartbeat", method: "POST", payload: [:], token: sessionToken)
    }

    func revokeLocation() async -> GatewayResult {
        await request("/location/revoke", method: "POST", payload: [:], token: sessionToken)
    }

    func closeSession() async -> GatewayResult {
        let result = await request("/session/close", method: "POST", payload: [:],
                                   token: sessionToken, allowRepair: false)
        if result.success { clearLocalSession() }
        return result
    }

    func clearLocalSession() {
        pairingToken = ""; sessionToken = ""; userId = ""; baseUrl = ""
    }

    /// 同一动作重试复用 request_id，避免响应丢失时重复建房（对齐安卓）。
    func stableRequestId(kind: String, key: String) -> String {
        let prefKey = "request_id:\(kind):\(key)"
        if let existing = defaults.string(forKey: prefKey), !existing.isEmpty { return existing }
        let id = "ios-\(kind)-" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        defaults.set(id, forKey: prefKey)
        return id
    }

    func clearRequestId(kind: String, key: String) {
        defaults.removeObject(forKey: "request_id:\(kind):\(key)")
    }

    // MARK: - 传输

    private func request(_ path: String, method: String, payload: [String: Any]?,
                         token: String, targetBase: String? = nil,
                         timeout: TimeInterval = 15, allowRepair: Bool = true) async -> GatewayResult {
        let target = Self.normalize(targetBase ?? baseUrl)
        guard !target.isEmpty else {
            return GatewayResult(success: false, statusCode: 0, body: nil,
                                 message: "请先填写 Reality Companion 移动网关地址")
        }
        var result = await execute(path, method: method, payload: payload,
                                   token: token, target: target, timeout: timeout)
        if result.statusCode == 404 {
            let legacy = "/astrbot_plugin_reality_companion/mobile" + path
            result = await execute(legacy, method: method, payload: payload,
                                   token: token, target: target, timeout: timeout)
        }
        if !result.success, result.statusCode == 401, allowRepair,
           token == sessionToken, !pairingToken.isEmpty {
            if let repaired = await repairSession(target: target), repaired != token {
                result = await execute(path, method: method, payload: payload,
                                       token: repaired, target: target, timeout: timeout)
            }
        }
        return result
    }

    private func repairSession(target: String) async -> String? {
        repairLock.lock()
        let now = Date()
        if now.timeIntervalSince(lastRepairAt) < 10 { repairLock.unlock(); return nil }
        lastRepairAt = now
        repairLock.unlock()
        guard !pairingToken.isEmpty, !userId.isEmpty else { return nil }
        let result = await pairSync(base: target, pairing: pairingToken, user: userId)
        guard result.success, !sessionToken.isEmpty else { return nil }
        return sessionToken
    }

    private func execute(_ path: String, method: String, payload: [String: Any]?,
                         token: String, target: String, timeout: TimeInterval) async -> GatewayResult {
        guard let url = URL(string: target + path) else {
            return GatewayResult(success: false, statusCode: 0, body: nil, message: "网关地址无效")
        }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if !token.isEmpty { req.setValue(token, forHTTPHeaderField: "X-Companion-Mobile-Token") }
        if let payload {
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let success = (200...299).contains(code) && (body?["ok"] as? Bool) == true
            var message = body?["message"] as? String ?? ""
            if message.isEmpty && !success { message = "请求失败（HTTP \(code)）" }
            return GatewayResult(success: success, statusCode: code, body: body, message: message)
        } catch {
            return GatewayResult(success: false, statusCode: 0, body: nil,
                                 message: error.localizedDescription)
        }
    }
}
