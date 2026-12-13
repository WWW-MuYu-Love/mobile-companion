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
            // 安卓 pageScaffold：左右 22、上 24、下 132；间距靠各元素 margin，不用统一 spacing
            VStack(spacing: 0) {
                HStack(alignment: .center) {
                    Text(greeting).font(.system(size: 27, weight: .bold)).tracking(0.27)
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    GlassIconButton(systemImage: "arrow.clockwise", label: "刷新连接状态") { refresh() }
                }
                Text(dateText).font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                // 连接状态主卡：呼吸光环头像 + 状态药丸（安卓 hero）
                Button { app.showConnectWizard = true } label: {
                    GlassCard(padding: 0) {
                        HStack(spacing: 0) {
                            ZStack {
                                BreathingHalo()
                                AvatarView(size: 62)
                            }.frame(width: 84, height: 78)
                            VStack(alignment: .leading, spacing: 0) {
                                Text("你的陪伴空间").font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(Theme.textPrimary)
                                Text("和 Bot 保持连接 · 随时回来歇歇").font(.system(size: 12))
                                    .foregroundStyle(Theme.textSecondary)
                                    .padding(.top, 3)
                                Button { showHelp = true } label: {
                                    Text(app.homeStatus)
                                        .font(.system(size: 12, weight: .bold))
                                        .lineLimit(1)
                                        .padding(.horizontal, 12).padding(.vertical, 7)
                                        .background(toneColors.bg, in: Capsule())
                                        .foregroundStyle(toneColors.text)
                                }.padding(.top, 10)
                            }.padding(.leading, 14)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 18).padding(.vertical, 16)
                    }
                }.buttonStyle(PressScaleStyle())
                .padding(.top, 16)
                SectionLabel(title: "快捷开始")
                ActionCard(icon: "video.fill", title: "视频通话",
                           subtitle: "和 Bot 面对面聊天，就像真的坐在一起",
                           accentTint: Theme.accent) {
                    Task { if let url = await app.createRoom(mode: "call") {
                        room = RoomPresentation(url: url, mode: "call") } }
                }
                HStack(spacing: 10) {
                    ActionCard(icon: "play.rectangle.fill", title: "一起看",
                               subtitle: "同步看同一个视频", variant: .grid, chevron: false) {
                        Task { if let url = await app.createRoom(mode: "watch") {
                            room = RoomPresentation(url: url, mode: "watch") } }
                    }
                    ActionCard(icon: "gamecontroller.fill", title: "玩游戏",
                               subtitle: "挑一局轻松的小游戏", variant: .grid, chevron: false) { tab = 2 }
                }.padding(.top, 10)
                ActionCard(icon: "link", title: app.paired ? "管理连接" : "连接服务",
                           subtitle: app.paired ? "查看已保存的陪伴服务" : "配对我的陪伴服务") {
                    app.showConnectWizard = true
                }.padding(.top, 10)
                HStack(alignment: .center) {
                    SectionLabel(title: "当前状态")
                    Button { refresh() } label: {
                        Text("刷新").font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Theme.accentStrong)
                            .padding(.horizontal, 11).padding(.vertical, 5)
                            .background(GlassSurfaceBackground(
                                cornerRadius: 20, tint: Theme.accent.opacity(34.0 / 255)))
                    }.padding(.trailing, 4)
                }
                // 能力芯片半宽（安卓 capabilityRow 单芯片占一格）
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "location.fill").font(.system(size: 18))
                            .foregroundStyle(Theme.textTertiary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("位置识别").font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(Theme.textPrimary)
                            Text(app.locationSyncedText.isEmpty ? "GPS 与地点范围自动识别" : app.locationSyncedText)
                                .font(.system(size: 10.5)).foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 11)
                    .frame(maxWidth: .infinity)
                    .background(GlassSurfaceBackground())
                    Color.clear.frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 22).padding(.top, 24).padding(.bottom, 132)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .fullScreenCover(item: $room) { p in RoomHostView(presentation: p) }
        .sheet(isPresented: $showHelp) { ConnectionHelpView() }
    }
    var toneColors: (bg: Color, text: Color) {
        Theme.statusToneColors(min(app.homeStatusTone, 3))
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
                Text("连接排查").font(.system(size: 19, weight: .bold)).foregroundStyle(Theme.textPrimary)
                Text("当前问题：\(app.connectionText)").foregroundStyle(Theme.error)
                Text("同一局域网 / Tailscale、ZeroTier：填写电脑组网 IP，例如 http://100.x.x.x:6322。\n\n跨网络或公网：使用 HTTPS 反向代理或安全隧道。\n\n仅本机测试：127.0.0.1 只能电脑本机访问，手机不能填写；0.0.0.0 也不是手机连接地址。\n\n一起功能一直连接中：确认填写的是移动网关地址和端口（不是 Together 直连端口），并确认陪伴插件的共同房间已启用。")
                    .foregroundStyle(Theme.textSecondary)
                GlassButton(title: "立即刷新") { Task { await app.refreshStatus() }; dismiss() }
                GlassButton(title: "关闭", style: .secondary) { dismiss() }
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

/// 安卓 hero 光环：76 描边圆，呼吸缩放 1.18 / 3.6s
struct BreathingHalo: View {
    @State private var scale: CGFloat = 1
    var body: some View {
        Circle().strokeBorder(Theme.accent.opacity(84.0 / 255), lineWidth: 2)
            .frame(width: 76, height: 76)
            .scaleEffect(scale)
            .onAppear {
                withAnimation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true)) {
                    scale = 1.18
                }
            }
    }
}
