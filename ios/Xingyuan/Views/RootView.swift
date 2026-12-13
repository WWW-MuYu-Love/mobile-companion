import SwiftUI

struct RootView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0
    @ObservedObject var theme = ThemeStore.shared
    @AppStorage("disclosure_version") private var disclosure = 0
    @State private var showDisclosure = false

    var body: some View {
        ZStack(alignment: .bottom) {
            GlassBackground().ignoresSafeArea()
            Group {
                switch tab {
                case 0: HomeView(tab: $tab)
                case 1: TogetherView()
                case 2: GamesView()
                case 3: LocationView()
                default: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // 导航岛：圆角 28、内边距 6、限宽 560 居中、底距 12（安卓 buildNavigationIsland）
            HStack(spacing: 0) {
                tabItem(0, "陪伴", "heart.fill")
                tabItem(1, "一起", "person.2.fill")
                tabItem(2, "游戏", "gamecontroller.fill")
                tabItem(3, "位置", "location.fill")
                tabItem(4, "设置", "gearshape.fill")
            }
            .padding(6)
            .frame(maxWidth: 560)
            .background(GlassSurfaceBackground(
                cornerRadius: 28,
                tint: theme.palette.strongSurfaceTint(strength: theme.glassStrength),
                stroke: theme.palette.strokeRgb.opacity(70.0 / 255)))
            .padding(.horizontal, 18)
            .padding(.bottom, 12)

            if !app.toast.isEmpty {
                Text(app.toast)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .background(GlassSurfaceBackground(
                        cornerRadius: 22,
                        tint: theme.palette.strongSurfaceTint(strength: theme.glassStrength)))
                    .padding(.bottom, 92)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        // Only the background (GlassBackground above) is edge-to-edge; content
        // must respect the top safe area or headers slide under the status bar.
        // Bottom stays ignored so the floating tab bar keeps its position.
        .ignoresSafeArea(.container, edges: [.bottom])
        .animation(.easeInOut(duration: 0.25), value: app.toast)
        .preferredColorScheme(theme.isLight ? .light : .dark)
        .overlay {
            if !app.roomPending.isEmpty {
                ZStack {
                    Color.black.opacity(0.45).ignoresSafeArea()
                    VStack(spacing: 14) {
                        ProgressView().tint(.white).scaleEffect(1.4)
                        Text(app.roomPending).foregroundStyle(.white)
                    }
                }
            }
        }
        .sheet(isPresented: $app.showConnectWizard) { ConnectWizardView(tab: $tab) }
        .sheet(isPresented: $showDisclosure) { DisclosureView { disclosure = 1 } }
        .onAppear {
            if disclosure < 1 { showDisclosure = true }
            else if !app.paired {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) { app.showConnectWizard = true }
            }
            app.startPolling()
            app.reportDeviceStatus(appState: "foreground")
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                app.reportDeviceStatus(appState: "foreground")
                Task { await app.refreshStatus() }
            case .background:
                app.reportDeviceStatus(appState: "background")
            default:
                break
            }
        }
    }

    // 安卓 NavItem：高 52、图标 23、标签 10.5；选中指示器 52x52 圆角 21
    // accent alpha36 填充 + alpha60 描边，图标/标签转 accentStrong，
    // 未选中图标 textPrimary、标签 tertiary。
    private func tabItem(_ index: Int, _ title: String, _ icon: String) -> some View {
        let selected = tab == index
        return Button {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.72)) { tab = index }
        } label: {
            ZStack {
                if selected {
                    RoundedRectangle(cornerRadius: 21, style: .continuous)
                        .fill(Theme.accent.opacity(36.0 / 255))
                        .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous)
                            .strokeBorder(Theme.accent.opacity(60.0 / 255), lineWidth: 1))
                        .frame(width: 52, height: 52)
                }
                VStack(spacing: 3) {
                    Image(systemName: icon).font(.system(size: 23))
                        .foregroundStyle(selected ? Theme.accentStrong : Theme.textPrimary)
                    Text(title).font(.system(size: 10.5))
                        .foregroundStyle(selected ? Theme.accentStrong : Theme.textTertiary)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 52)
            .contentShape(Rectangle())
        }.accessibilityLabel("打开\(title)页")
    }
}

/// 安卓 pageScaffold 页头：标题 27 粗字距 0.01em，副标题 13 tertiary 上 5 下 16
struct PageHeader: View {
    var title: String
    var subtitle: String
    var titleSize: CGFloat = 27
    var subtitleSize: CGFloat = 13
    var subtitleBottom: CGFloat = 16
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: titleSize, weight: .bold))
                .tracking(titleSize * 0.01)
                .foregroundStyle(Theme.textPrimary)
            Text(subtitle).font(.system(size: subtitleSize))
                .foregroundStyle(Theme.textTertiary)
                .padding(.top, subtitleSize == 13 ? 5 : 4)
                .padding(.bottom, subtitleBottom)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}


struct DisclosureView: View {
    var onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showPrivacy = false
    var body: some View {
        ZStack { GlassBackground()
            VStack(alignment: .leading, spacing: 16) {
                Text("连接你自己的陪伴服务").font(.system(size: 19, weight: .bold)).foregroundStyle(Theme.textPrimary)
                Text("此位置 LAN 版只额外包含由你手动开启的前台位置，不包含屏幕采集能力。\n\n视频通话使用原生相机、麦克风、字幕与音频播放，摄像头和麦克风仅在你主动开启时申请；镜头开启时每 5 秒发送一帧画面给你自己的服务。")
                    .foregroundStyle(Theme.textSecondary)
                GlassButton(title: "查看说明") { showPrivacy = true }
                GlassButton(title: "了解并继续") { onDone(); dismiss() }
                Spacer()
            }.padding(22)
        }.interactiveDismissDisabled()
        .sheet(isPresented: $showPrivacy) { PrivacyView() }
    }
}

struct ConnectWizardView: View {
    @EnvironmentObject var app: AppState
    @Binding var tab: Int
    @Environment(\.dismiss) private var dismiss
    @State private var baseUrl = GatewayClient.shared.baseUrl
    @State private var token = ""
    @State private var status = ""
    @State private var busy = false
    var body: some View {
        ZStack { GlassBackground()
            VStack(alignment: .leading, spacing: 14) {
                Text("连接陪伴服务").font(.system(size: 19, weight: .bold)).foregroundStyle(Theme.textPrimary)
                if app.paired {
                    Text("会话令牌已由 iOS 钥匙串加密保存，无需重复填写。只有更换服务或会话失效时才需要新配对令牌。")
                        .foregroundStyle(Theme.textSecondary)
                    GlassButton(title: "前往设置管理连接") { tab = 4; dismiss() }
                } else {
                    TextField("网关地址，例如 http://电脑组网 IP:6322", text: $baseUrl)
                        .keyboardType(.URL).autocapitalization(.none).glassField()
                    SecureField("从 Reality Companion 配置页复制配对令牌", text: $token).glassField()
                    Text("用户 ID 会由网关确认。只需填写这两项，完成后应用会安全保存会话。")
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                    if !status.isEmpty {
                        Text(status).font(.footnote).foregroundStyle(Theme.textSecondary)
                    }
                    HStack(spacing: 12) {
                        GlassButton(title: "稍后") { dismiss() }
                        GlassButton(title: busy ? "连接中…" : "连接", enabled: !busy) { connect() }
                    }
                }
                Spacer()
            }.padding(22)
        }.interactiveDismissDisabled(busy)
    }
    func connect() {
        guard !baseUrl.isEmpty, !token.isEmpty else {
            app.showToast("请填写网关地址和配对令牌"); return
        }
        busy = true
        status = "正在确认地址、网络和移动网关版本"
        Task {
            let health = await GatewayClient.shared.health(base: baseUrl)
            guard health.success else {
                busy = false; status = "网关检查失败：\(health.message)"; return
            }
            status = "网关已确认，正在换取本机加密会话"
            let r = await GatewayClient.shared.pair(base: baseUrl, pairing: token, requestedUserId: "")
            busy = false
            if r.success {
                app.paired = true
                app.connectionText = "已连接 · \(GatewayClient.shared.userId)"
                await app.refreshStatus()
                dismiss()
            } else {
                status = r.statusCode == 401
                    ? "配对令牌无效，请从 Reality Companion 配置页重新复制" : r.message
            }
        }
    }
}
