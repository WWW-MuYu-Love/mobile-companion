import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    @Published var paired: Bool
    @Published var connectionText: String = "未连接"
    @Published var connected = false
    @Published var roomReady = false
    @Published var capabilities: [String: Bool] = [:]
    @Published var games: [GameItem] = []
    @Published var gamesReady = false
    @Published var gameBlocker = ""
    @Published var roomBlocker = ""
    @Published var botName = "大肥鱼"
    @Published var locationSyncedText = ""
    @Published var toast = ""

    private let gateway = GatewayClient.shared
    private var statusTimer: Timer?

    init() {
        paired = gateway.isPaired
        if paired { connectionText = "已配对 · \(gateway.userId)" }
    }

    func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if toast == text { toast = "" }
        }
    }

    func refreshStatus() async {
        guard gateway.isPaired else {
            paired = false; connected = false
            connectionText = "未连接 · 前往设置配对"
            return
        }
        paired = true
        let result = await gateway.status()
        guard result.success else {
            connected = false
            connectionText = result.statusCode == 401
                ? "会话已失效，请在设置里重新配对"
                : "网关暂时不可达：\(result.message)"
            return
        }
        connected = true
        let data = result.data ?? [:]
        let caps = data["capabilities"] as? [String: Any] ?? [:]
        capabilities = caps.compactMapValues { $0 as? Bool }
        roomReady = capabilities["room"] == true
        connectionText = roomReady ? "已连接 · 共同房间可用" : "已连接 · 位置联动可用"

        let together = data["together"] as? [String: Any]
        roomBlocker = ((together?["blockers"] as? [Any]) ?? [])
            .compactMap { $0 as? String }.joined(separator: "；")

        let gameStatus = data["games"] as? [String: Any]
        gamesReady = capabilities["games"] == true
        gameBlocker = ((gameStatus?["blockers"] as? [Any]) ?? [])
            .compactMap { $0 as? String }.joined(separator: "；")
        games = ((gameStatus?["games"] as? [[String: Any]]) ?? []).compactMap { item in
            guard let type = item["game_type"] as? String, !type.isEmpty else { return nil }
            return GameItem(type: type,
                            label: (item["label"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? type,
                            description: item["description"] as? String ?? "",
                            enabled: gamesReady && (item["enabled"] as? Bool) == true)
        }

        if let location = data["location"] as? [String: Any],
           (location["available"] as? Bool) == true,
           let lat = location["latitude"] as? Double,
           let lon = location["longitude"] as? Double {
            locationSyncedText = String(format: "已同步 · %.4f, %.4f", lat, lon)
        }

        let persona = await gateway.fetchPersona()
        if let name = persona.data?["bot_name"] as? String, !name.isEmpty {
            botName = name
        }
    }

    func startPolling() {
        statusTimer?.invalidate()
        statusTimer = Timer.scheduledTimer(withTimeInterval: 45, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshStatus() }
        }
        Task { await refreshStatus() }
    }

    func reportDeviceStatus(appState: String) {
        guard gateway.isPaired else { return }
        Task { await gateway.reportDeviceStatus(appState: appState) }
    }
}
