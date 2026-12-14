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
                NavItemView(title: "陪伴", icon: "heart.fill", selected: tab == 0) { select(0) }
                NavItemView(title: "一起", icon: "person.2.fill", selected: tab == 1) { select(1) }
                NavItemView(title: "游戏", icon: "gamecontroller.fill", selected: tab == 2) { select(2) }
                NavItemView(title: "位置", icon: "location.fill", selected: tab == 3) { select(3) }
                NavItemView(title: "设置", icon: "gearshape.fill", selected: tab == 4) { select(4) }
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
        // Only the background is edge-to-edge. Bottom safe area must stay:
        // ignoring it pinned the tab island over the keyboard and let it
        // cover scroll content / inputs (界面重叠). Pages already carry
        // 132pt bottom padding to clear the floating island.
        .animation(.easeInOut(duration: 0.25), value: app.toast)
        .preferredColorScheme(theme.isLight ? .light : .dark)
        .overlay {
            if !app.roomPending.isEmpty {
                ZStack {
                    Color.black.opacity(179.0 / 255).ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView().tint(.white).scaleEffect(1.5)
                            .frame(width: 56, height: 56)
                        Text(app.roomPending).font(.system(size: 14))
                            .foregroundStyle(Theme.rgb(242, 246, 250))
                            .multilineTextAlignment(.center)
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

    private func select(_ index: Int) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.72)) { tab = index }
    }

}

/// 安卓 pressScale：按下 90ms 缩到 scale，松开 360ms 弹簧回弹（Overshoot 1.12）；
/// rippleRadius 非空时叠一层安卓 glass.ripple 水波纹色。
/// 默认 scale 0.97（primary/secondary/danger/iconButton），行类组件传 0.985/0.98/0.96。
struct AndroidPressScale: ButtonStyle {
    var scale: CGFloat = 0.97
    var rippleRadius: CGFloat? = nil
    func makeBody(configuration: Configuration) -> some View {
        let p = ThemeStore.shared.palette
        let ripple = p.isLight ? p.accentStrong.opacity(40.0 / 255)
                               : Color.white.opacity(58.0 / 255)
        return configuration.label
            .overlay {
                if let rippleRadius, configuration.isPressed {
                    RoundedRectangle(cornerRadius: rippleRadius, style: .continuous)
                        .fill(ripple).allowsHitTesting(false)
                }
            }
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(configuration.isPressed
                       ? .easeOut(duration: 0.09)
                       : .spring(response: 0.36, dampingFraction: 0.68),
                       value: configuration.isPressed)
    }
}

/// 安卓 primaryButton / secondaryButton / dangerButton 的逐项对齐版。
/// 与 Theme.swift 的 GlassButton 的差距：按压 0.97 + ripple、禁用走 disabledFill
/// 底色（文字色不变、不整钮变淡）、左右内边距 14/12、loading 态（LoadingButton：
/// 文字隐藏 + 居中转圈 + 禁用）。Theme.swift 修好后可删此组件改回 GlassButton。
struct AlignedGlassButton: View {
    var title: String
    var style: GlassButtonStyle = .primary
    var enabled: Bool = true
    var loading: Bool = false
    var height: CGFloat = 48
    /// false = 安卓 wrap-content 宽度（背景选择/恢复等行内小按钮）
    var expands: Bool = true
    var action: () -> Void
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        let p = theme.palette
        let active = enabled && !loading
        return Button(action: action) {
            ZStack {
                Text(title)
                    .font(.system(size: style == .primary ? 14 : 13))
                    .lineLimit(1).truncationMode(.tail)
                    .opacity(loading ? 0 : 1)
                if loading { ProgressView().tint(foreground(p)) }
            }
            .padding(.horizontal, style == .primary ? 14 : 12)
            .frame(maxWidth: expands ? .infinity : nil)
            .frame(height: height)
            .foregroundStyle(foreground(p))
            .background(background(p, active: active))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .disabled(!active)
        .buttonStyle(AndroidPressScale(scale: 0.97, rippleRadius: 14))
    }
    private func foreground(_ p: Theme.Palette) -> Color {
        switch style {
        case .primary: return p.onAccent
        case .secondary: return p.textPrimary
        case .danger: return Theme.statusToneColors(3).text
        }
    }
    @ViewBuilder private func background(_ p: Theme.Palette, active: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        if !active {
            // 安卓 buttonStates 禁用态：disabledFill 玻璃面 + 默认描边
            GlassSurfaceBackground(cornerRadius: 14,
                tint: p.isLight ? p.textSecondary.opacity(34.0 / 255)
                                : rgbA(139, 160, 157, 42))
        } else {
            switch style {
            case .primary:
                shape.fill(LinearGradient(colors: [p.accent, p.accentGradientEnd],
                                          startPoint: .leading, endPoint: .trailing))
            case .secondary:
                GlassSurfaceBackground(cornerRadius: 14, tint: p.glassFillSubtle)
            case .danger:
                GlassSurfaceBackground(cornerRadius: 14, tint: Theme.statusToneColors(3).bg,
                                       stroke: Theme.statusToneColors(3).text.opacity(96.0 / 255))
            }
        }
    }
}

/// 安卓 iconButton：布局压到 44 时图标 20（四边 padding 12），圆角 14、fillSubtle、
/// 图标 textPrimary、按压 0.97。Theme.swift 的 GlassIconButton 按压是 0.985 且无 ripple。
struct AlignedIconButton: View {
    var systemImage: String
    var label: String
    var size: CGFloat = 44
    var action: () -> Void
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: size - 24))
                .foregroundStyle(theme.palette.textPrimary)
                .frame(width: size, height: size)
                .background(GlassSurfaceBackground(cornerRadius: 14,
                                                   tint: theme.palette.glassFillSubtle))
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }.accessibilityLabel(label)
        .buttonStyle(AndroidPressScale(scale: 0.97, rippleRadius: 14))
    }
}

/// 安卓 Switch + applyAccentTint：开 = accent 轨道，关 = fillSubtle 轨道，
/// 滑块 thumb 色（深色 rgb(235,248,246) / 浅色白）。禁用只淡开关本身 0.45。
struct AndroidSwitch: View {
    @Binding var isOn: Bool
    var disabled: Bool = false
    var label: String = ""
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        let p = theme.palette
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) { isOn.toggle() }
        } label: {
            ZStack(alignment: .leading) {
                Capsule().fill(isOn ? p.accent : p.glassFillSubtle)
                    .overlay(Capsule().strokeBorder(
                        isOn ? Color.clear : p.glassStroke, lineWidth: 1))
                    .frame(width: 52, height: 30)
                Circle()
                    .fill(p.isLight ? Color.white : Theme.rgb(235, 248, 246))
                    .frame(width: 24, height: 24)
                    .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                    .offset(x: isOn ? 25 : 3)
            }
            .frame(width: 52, height: 30)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
        .animation(.easeInOut(duration: 0.16), value: disabled)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "开" : "关")
    }
}

/// 安卓 GlassSheet 的逐项对齐容器：悬浮玻璃面板（圆角 26、近不透明强表面
/// alpha 232→214、描边 glass.stroke、顶部高光），距屏边 24、距底 14、限宽 616
/// （安卓窗口 min(屏宽-24, 640) 内再留 12 边距）；把手 38×5 secondary alpha110；
/// 内边距 20/10/20/18；标题 19 粗下距 8；message 13.5 secondary 行高 1.28 下距 10；
/// 内容区限高屏高 72% 内部滚动、按钮行常驻（高 52，按钮 48 等宽，间距 16 =
/// negative marginEnd 8 + positive marginStart 8；单个按钮的 8 内缩由调用方加）。
/// 点面板外关闭（cancelable 且未锁定时）；dismissLocked 对应 setDismissLocked。
/// 呈现高度按面板实测内容定档（安卓窗口高 wrap-content），不能用 .large：
/// 全屏档位下系统蒙层把深色底压成一整片黑，面板上方全是空白（连接弹窗）。
/// 保留 .large 作为可上拉档位，给键盘/长内容留展开空间。
struct GlassSheetContainer<Content: View, Buttons: View>: View {
    var title: String
    var messages: [String] = []
    var cancelable: Bool = true
    var dismissLocked: Bool = false
    @ViewBuilder var content: Content
    @ViewBuilder var buttons: Buttons
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var theme = ThemeStore.shared
    @State private var contentHeight: CGFloat = 240

    var body: some View {
        ZStack(alignment: .bottom) {
            // 面板外区域：系统 sheet 的压暗层透过 clear 背景显示，这里只接点按关闭
            Color.clear.contentShape(Rectangle())
                .onTapGesture { if cancelable && !dismissLocked { dismiss() } }
            panel
                .padding(.horizontal, 24).padding(.bottom, 14)
                .frame(maxWidth: 616 + 48)
        }
        .presentationDetents([.height(fittedHeight), .large])
        .presentationBackground(.clear)
        .presentationDragIndicator(.hidden)
        .interactiveDismissDisabled(!cancelable || dismissLocked)
    }

    /// 底部安全区（home indicator）：定档高度是 sheet 总高，含安全区，
    /// 不补上会把面板顶部顶出 sheet 被裁。取 key window 的值，
    /// 键盘弹出不改变它（键盘不进 safeAreaInsets）。
    private var bottomInset: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.safeAreaInsets.bottom }
            .first ?? 0
    }

    /// 内容滚动区高度上限：屏高 72%（安卓 BoundedScrollView），
    /// 横屏时再收一档，保证面板 + 底距 + 安全区不超出屏高。
    private var scrollCap: CGFloat {
        let screenHeight = UIScreen.main.bounds.height
        return max(120, min(screenHeight * 0.72,
                            screenHeight - 113 - bottomInset - 24))
    }

    /// sheet 定档高度 = 面板高 + 底距 14 + 底部安全区。
    /// 面板高 = 上内边距 10 + 把手 19（4+5+10）+ 内容区 + 按钮行 52 + 下内边距 18。
    private var fittedHeight: CGFloat {
        99 + min(contentHeight, scrollCap) + 14 + bottomInset
    }

    private var panel: some View {
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Theme.textSecondary.opacity(110.0 / 255))
                .frame(width: 38, height: 5)
                .padding(.top, 4).padding(.bottom, 10)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.system(size: 19, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 8)
                    ForEach(Array(messages.enumerated()), id: \.offset) { _, message in
                        Text(message).font(.system(size: 13.5))
                            .foregroundStyle(Theme.textSecondary)
                            .lineSpacing(3.78)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 10)
                    }
                    content
                }
                .background(GeometryReader { geo in
                    Color.clear.preference(key: SheetContentHeightKey.self,
                                           value: geo.size.height)
                })
            }
            .onPreferenceChange(SheetContentHeightKey.self) { contentHeight = $0 }
            .frame(height: min(contentHeight, scrollCap))
            buttons.frame(height: 52, alignment: .bottom)
        }
        .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 18)
        .background(panelBackground)
        .animation(.easeOut(duration: 0.3), value: contentHeight)
    }

    private var panelBackground: some View {
        let p = theme.palette
        let base = p.isLight ? Color.white : Theme.rgb(9, 22, 26)
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return ZStack {
            shape.fill(LinearGradient(
                colors: [base.opacity(232.0 / 255), base.opacity(214.0 / 255)],
                startPoint: .top, endPoint: .bottom))
            VStack(spacing: 0) {
                LinearGradient(colors: [p.glassHighlight, .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 28)
                Spacer(minLength: 0)
            }.clipShape(shape)
            shape.strokeBorder(p.glassStroke, lineWidth: 1)
        }
    }
}

private struct SheetContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// 安卓 NavItem：高 52、图标 23、标签 10.5 上距 3；选中指示器 52×52 圆角 21
/// accent alpha36 + alpha60 描边，图标/标签 accentStrong，选中时图标 0.72 弹跳回 1
/// （480ms 弹簧）；未选中图标 textPrimary、标签 tertiary。无按压缩放。
struct NavItemView: View {
    var title: String
    var icon: String
    var selected: Bool
    var action: () -> Void
    @State private var iconScale: CGFloat = 1
    var body: some View {
        Button(action: action) {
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
                        .scaleEffect(iconScale)
                    Text(title).font(.system(size: 10.5))
                        .foregroundStyle(selected ? Theme.accentStrong : Theme.textTertiary)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("打开\(title)页")
        .onChange(of: selected) { _, now in
            guard now else { return }
            iconScale = 0.72
            withAnimation(.spring(response: 0.48, dampingFraction: 0.68)) { iconScale = 1 }
        }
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
            if !subtitle.isEmpty {
                Text(subtitle).font(.system(size: subtitleSize))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.top, subtitleSize == 13 ? 5 : 4)
                    .padding(.bottom, subtitleBottom)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}


struct DisclosureView: View {
    var onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showPrivacy = false
    var body: some View {
        // 安卓 showFirstRunDisclosureIfNeeded：不可取消，negative 查看说明 + positive 了解并继续
        GlassSheetContainer(
            title: "连接你自己的陪伴服务",
            messages: ["本应用只连接你自行部署的 AstrBot 服务，不提供支付、账号找回或远程控制。"
                + "连接码只用于当前设备配对，不是账号密码或支付验证码。"
                + "此位置 LAN 版只额外包含由你手动开启的前台位置，不包含屏幕采集能力。\n\n"
                + "视频通话使用原生相机、麦克风、字幕与音频播放，摄像头和麦克风仅在你主动开启时申请；"
                + "镜头开启时每 5 秒发送一帧画面给你自己的服务。"],
            cancelable: false
        ) {
            EmptyView()
        } buttons: {
            HStack(spacing: 16) {
                AlignedGlassButton(title: "查看说明", style: .secondary) { showPrivacy = true }
                AlignedGlassButton(title: "了解并继续") { onDone(); dismiss() }
            }
        }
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
        // 安卓 showConnectWizard：negative 稍后 + positiveLoading 连接，配对中锁定关闭
        GlassSheetContainer(
            title: "连接陪伴服务",
            messages: app.paired
                ? ["会话令牌已由 iOS 钥匙串加密保存，无需重复填写。只有更换服务或会话失效时才需要新配对令牌。"]
                : [],
            dismissLocked: busy
        ) {
            if !app.paired {
                VStack(spacing: 0) {
                    TextField("网关地址，例如 http://电脑组网 IP:6322", text: $baseUrl)
                        .keyboardType(.URL).autocapitalization(.none).glassField()
                    SecureField("从 Reality Companion 配置页复制配对令牌", text: $token).glassField()
                        .padding(.top, 10)
                    // 安卓 hint：12.5 secondary，padding 2/12/2/0，行高 1.18，状态文案直接替换 hint
                    Text(status.isEmpty
                         ? "用户 ID 会由网关确认。只需填写这两项，完成后应用会安全保存会话。"
                         : status)
                        .font(.system(size: 12.5)).foregroundStyle(Theme.textSecondary)
                        .lineSpacing(2.25)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 2).padding(.top, 12)
                }.padding(.top, 2)
            }
        } buttons: {
            if app.paired {
                // 单个 positiveButton 在安卓带 marginStart 8
                AlignedGlassButton(title: "前往设置管理连接") { tab = 4; dismiss() }
                    .padding(.leading, 8)
            } else {
                HStack(spacing: 16) {
                    AlignedGlassButton(title: "稍后", style: .secondary, enabled: !busy) { dismiss() }
                    AlignedGlassButton(title: "连接", loading: busy) { connect() }
                }
            }
        }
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
