import SwiftUI

struct HomeView: View {
    @EnvironmentObject var app: AppState
    @Binding var tab: Int
    @State private var room: RoomPresentation?
    @State private var showHelp = false
    var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5...10: return "早上好"
        case 11...12: return "中午好"
        case 13...17: return "下午好"
        case 18...22: return "晚上好"
        default: return "夜深了"
        }
    }
    var dateText: String {
        let c = Calendar.current.dateComponents([.month, .day, .weekday], from: Date())
        let weeks = ["日","一","二","三","四","五","六"]
        return "\(c.month ?? 1)月\(c.day ?? 1)日 · 星期\(weeks[(c.weekday ?? 1) - 1])"
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(greeting).font(.system(size: 27, weight: .bold)).foregroundStyle(Theme.textPrimary)
                        Text(dateText).font(.footnote).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Button { refresh() } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                            .background(.ultraThinMaterial.opacity(0.5), in: Circle())
                    }.foregroundStyle(Theme.textPrimary)
                        .accessibilityLabel("刷新连接状态")
                }
                Button { app.showConnectWizard = true } label: {
                    GlassCard {
                        HStack(spacing: 14) {
                            AvatarView(size: 62)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("你的陪伴空间").font(.headline).foregroundStyle(Theme.textPrimary)
                                Text("和 Bot 保持连接 · 随时回来歇歇").font(.footnote).foregroundStyle(Theme.textSecondary)
                                Button { showHelp = true } label: {
                                    HStack(spacing: 6) {
                                        Circle().fill(toneColor).frame(width: 8, height: 8)
                                        Text(app.homeStatus).font(.footnote.weight(.semibold))
                                    }.padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(toneColor.opacity(0.18), in: Capsule())
                                        .foregroundStyle(Theme.textPrimary)
                                }
                            }
                            Spacer()
                        }
                    }
                }
                SectionLabel(title: "快捷开始")
                ActionCard(icon: "video.fill", title: "视频通话",
                           subtitle: "和 Bot 面对面聊天，就像真的坐在一起") {
                    Task { if let url = await app.createRoom(mode: "call") {
                        room = RoomPresentation(url: url, mode: "call") } }
                }
                HStack(spacing: 12) {
                    ActionCard(icon: "play.rectangle.fill", title: "一起看", subtitle: "同步看同一个视频", arrow: false) {
                        Task { if let url = await app.createRoom(mode: "watch") {
                            room = RoomPresentation(url: url, mode: "watch") } }
                    }
                    ActionCard(icon: "gamecontroller.fill", title: "玩游戏", subtitle: "挑一局轻松的小游戏", arrow: false) { tab = 2 }
                }
                ActionCard(icon: "link", title: app.paired ? "管理连接" : "连接服务",
                           subtitle: app.paired ? "查看已保存的陪伴服务" : "配对我的陪伴服务") {
                    app.showConnectWizard = true
                }
                HStack {
                    SectionLabel(title: "当前状态")
                    Button("刷新") { refresh() }.font(.footnote).foregroundStyle(Theme.accent)
                }
                GlassCard {
                    HStack(spacing: 12) {
                        Image(systemName: "location.fill").foregroundStyle(Theme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("位置识别").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                            Text(app.locationSyncedText.isEmpty ? "GPS 与地点范围自动识别" : app.locationSyncedText)
                                .font(.footnote).foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                    }
                }
            }.padding(22)
        }
        .fullScreenCover(item: $room) { p in RoomHostView(presentation: p) }
        .sheet(isPresented: $showHelp) { ConnectionHelpView() }
    }
    var toneColor: Color {
        [Theme.textSecondary, Theme.accent, Theme.ok, Theme.error][min(app.homeStatusTone, 3)]
    }
    func refresh() {
        if !app.paired { app.showToast("尚未配对，请先完成连接"); app.showConnectWizard = true; return }
        app.showToast("正在刷新连接状态")
        app.homeStatus = "正在刷新…"; app.homeStatusTone = 1
        Task { await app.refreshStatus() }
    }
}

struct ConnectionHelpView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack { GlassBackground()
            ScrollView { VStack(alignment: .leading, spacing: 14) {
                Text("连接排查").font(.title2.bold()).foregroundStyle(Theme.textPrimary)
                Text("当前问题：\(app.connectionText)").foregroundStyle(Theme.error)
                Text("同一局域网 / Tailscale、ZeroTier：填写电脑组网 IP，例如 http://100.x.x.x:6322。\n\n跨网络或公网：使用 HTTPS 反向代理或安全隧道。\n\n仅本机测试：127.0.0.1 只能电脑本机访问，手机不能填写；0.0.0.0 也不是手机连接地址。\n\n一起功能一直连接中：确认填写的是移动网关地址和端口（不是 Together 直连端口），并确认陪伴插件的共同房间已启用。")
                    .foregroundStyle(Theme.textSecondary)
                GlassButton(title: "立即刷新") { Task { await app.refreshStatus() }; dismiss() }
                GlassButton(title: "关闭") { dismiss() }
            }.padding(22) }
        }
    }
}

struct RoomHostView: View {
    var presentation: RoomPresentation
    var body: some View {
        switch presentation.mode {
        case "call": CallView(roomUrl: presentation.url)
        case "watch": WatchView(roomUrl: presentation.url)
        case "novel": ReadView(roomUrl: presentation.url)
        default: WebRoomView(urlString: presentation.url,
                              title: presentation.mode == "work" ? "工作协同" : "游戏房间")
        }
    }
}
