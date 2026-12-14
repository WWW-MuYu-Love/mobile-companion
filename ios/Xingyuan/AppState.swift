import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    @Published var paired: Bool
    @Published var connectionText = "未连接 · 前往设置配对"
    @Published var homeStatus = "未连接 · 前往设置配对"
    @Published var homeStatusTone = 0 // 0 neutral 1 busy 2 ok 3 error
    @Published var connected = false
    @Published var roomReady = false
    @Published var capabilities: [String: Bool] = [:]
    @Published var games: [GameItem] = []
    @Published var gamesReady = false
    @Published var gameBlocker = ""
    @Published var roomBlocker = ""
    @Published var roomText = "配对后即可创建内置 Together 房间"
    @Published var botName: String {
        didSet { UserDefaults.standard.set(botName, forKey: "synced_name") }
    }
    @Published var nameSource = "点击修改称呼"
    @Published var locationSyncedText = ""
    @Published var toast = ""
    @Published var showConnectWizard = false
    @Published var roomPending = ""
    let gateway = GatewayClient.shared
    private var statusTimer: Timer?

    init() {
        paired = gateway.isPaired
        botName = UserDefaults.standard.string(forKey: "synced_name") ?? "星愿"
        if paired { connectionText = "已保存配对 · \(gateway.userId)"; homeStatus = "已连接" }
    }
    func showToast(_ text: String) {
        toast = text
        Task { try? await Task.sleep(nanoseconds: 2_600_000_000); if toast == text { toast = "" } }
    }
    func refreshStatus() async {
        guard gateway.isPaired else {
            paired = false; connected = false
            homeStatus = "未连接 · 前往设置配对"; homeStatusTone = 0
            connectionText = "尚未配对"
            return
        }
        paired = true
        let result = await gateway.status()
        guard result.success else {
            connected = false
            if result.statusCode == 401 {
                homeStatus = "会话已失效 · 点按查看"; homeStatusTone = 3
                connectionText = "自动重连未成功；网关地址已保留，请输入新的配对令牌恢复连接"
            } else {
                homeStatus = "连接异常 · 点按查看"; homeStatusTone = 3
                connectionText = "网关暂时不可达：\(result.message)"
            }
            return
        }
        connected = true
        let data = result.data ?? [:]
        capabilities = (data["capabilities"] as? [String: Any] ?? [:]).compactMapValues { $0 as? Bool }
        roomReady = capabilities["room"] == true
        homeStatus = roomReady ? "已连接 · 共同房间可用" : "已连接 · 位置联动可用"
        homeStatusTone = 2
        connectionText = "已连接 · \(gateway.userId)"
        let together = data["together"] as? [String: Any]
        roomBlocker = ((together?["blockers"] as? [Any]) ?? []).compactMap { $0 as? String }.joined(separator: "；")
        roomText = roomReady ? "视频通话、一起看已就绪；工作协同按插件状态开放"
            : roomBlocker.isEmpty ? "共同房间暂未就绪，请检查 Together Companion" : roomBlocker
        let gameStatus = data["games"] as? [String: Any]
        gamesReady = capabilities["games"] == true
        gameBlocker = ((gameStatus?["blockers"] as? [Any]) ?? []).compactMap { $0 as? String }.joined(separator: "；")
        games = ((gameStatus?["games"] as? [[String: Any]]) ?? []).compactMap { item in
            guard let type = item["game_type"] as? String, !type.isEmpty else { return nil }
            return GameItem(type: type,
                label: (item["label"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? type,
                description: item["description"] as? String ?? "",
                enabled: gamesReady && (item["enabled"] as? Bool) == true)
        }
        if let location = data["location"] as? [String: Any],
           (location["available"] as? Bool) == true,
           let lat = location["latitude"] as? Double, let lon = location["longitude"] as? Double {
            locationSyncedText = String(format: "已同步 · %.4f, %.4f", lat, lon)
        }
        // /persona 的 bot_name 在顶层（{ok,bot_name,source}），不在 data 里；
        // /status 的 data.role_name 作兜底。
        let persona = await gateway.fetchPersona()
        let rawName = (persona.body?["bot_name"] as? String)
            ?? (persona.data?["bot_name"] as? String)
            ?? (data["role_name"] as? String) ?? ""
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty {
            botName = String(name.prefix(12))
            nameSource = "来自陪伴插件 · Bot 对话里也是这个名字"
        }
        if let avatar = await gateway.fetchAvatar() {
            ThemeStore.shared.remoteAvatarData = avatar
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
    /// 建房并返回房间 URL（对齐安卓 createRoom/createGameRoom，稳定 request_id）
    func createRoom(mode: String) async -> String? {
        guard gateway.isPaired else { showToast("请先完成配对"); return nil }
        roomPending = mode == "call" ? "正在呼叫…" : "正在准备房间…"
        roomText = mode == "call" ? "正在准备安全通话通道，首次连接可能需要一点时间…" : "正在准备房间…"
        let rid = gateway.stableRequestId(kind: "room", key: mode)
        let r = await gateway.createRoom(mode: mode, requestId: rid)
        roomPending = ""
        guard r.success else { roomText = r.message; showToast(r.message); return nil }
        gateway.clearRequestId(kind: "room", key: mode)
        let url = (r.data?["room_url"] as? String) ?? (r.data?["url"] as? String) ?? ""
        if url.isEmpty { roomText = "房间没有返回可用链接"; return nil }
        let label = ["call":"视频通话","watch":"一起看","novel":"一起读","work":"工作协同"][mode] ?? mode
        roomText = "房间已准备，正在打开 \(label)"
        return url
    }
    func createGameRoom(_ game: GameItem) async -> String? {
        guard gateway.isPaired else { showToast("请先完成配对"); return nil }
        roomPending = "正在准备 \(game.label) 房间…"
        let rid = gateway.stableRequestId(kind: "game", key: game.type)
        let r = await gateway.createGameRoom(gameType: game.type, requestId: rid)
        roomPending = ""
        guard r.success else { showToast(r.message); await refreshStatus(); return nil }
        gateway.clearRequestId(kind: "game", key: game.type)
        let url = (r.data?["room_url"] as? String) ?? (r.data?["url"] as? String) ?? ""
        if url.isEmpty { showToast("游戏房间没有返回可用链接"); return nil }
        return url
    }
}
