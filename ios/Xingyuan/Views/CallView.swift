import SwiftUI

/// 通话页对齐安卓 NativeCallActivity：顶栏玻璃条/身份层/对话卡/输入条/
/// 圆形五键坞/记录胶囊/页码点/双页历史/摄像头控制条/持续聆听面板。
/// 尺寸、字号、圆角、颜色、状态色均按安卓 dp/sp 与 ThemeTokens 逐项对齐；
/// 横屏同安卓：顶栏拆左右浮岛、控制坞收进右侧竖列、对话卡与输入条并排。
struct CallView: View {
    var roomUrl: String
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var theme = ThemeStore.shared
    @StateObject private var session = CallSession()
    @StateObject private var camera = CameraController()
    @State private var input = ""
    @State private var showHistory = false
    @State private var showListenSheet = false
    @State private var showCameraBar = false
    @State private var frameTimer: Timer?
    @State private var cameraBarTask: Task<Void, Never>?
    @State private var exposureBias: Double = 0
    @State private var talkPressed = false
    @State private var hasConnected = false

    private var p: Theme.Palette { theme.palette }
    private var strongTint: Color { p.strongSurfaceTint(strength: theme.glassStrength) }
    private var surfaceTint: Color { p.surfaceTint(strength: theme.glassStrength) }
    private var errorBg: Color { Theme.statusToneColors(3).bg }
    private var errorText: Color { Theme.statusToneColors(3).text }
    private var hintColor: Color {
        p.isLight ? p.textSecondary.opacity(155.0 / 255) : Theme.rgb(178, 199, 203)
    }
    private func a(_ color: Color, _ alpha: Double) -> Color { color.opacity(alpha / 255) }

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            ZStack {
                // Background edge-to-edge; call content below stays in safe area.
                GlassBackground().ignoresSafeArea()
                // 安卓 stage 半透明底色：压住光斑但不盖死，镜头开时被预览覆盖
                p.bg[0].opacity(150.0 / 255).ignoresSafeArea().allowsHitTesting(false)
                if camera.running {
                    // No pinch / double-tap zoom on the call page (cancelled at
                    // the user's request); zoom is slider-only in cameraBar.
                    // These no-op gestures swallow both on the preview layer.
                    CameraPreview(session: camera.session).ignoresSafeArea()
                        .gesture(MagnificationGesture().onChanged { _ in })
                        .simultaneousGesture(TapGesture(count: 2).onEnded { })
                }
                if showHistory {
                    historyPage.transition(.move(edge: .trailing))
                } else {
                    callPage(geo: geo.size, landscape: landscape)
                        .transition(.move(edge: .leading))
                }
            }
            .animation(.easeOut(duration: 0.24), value: showHistory)
            .gesture(DragGesture(minimumDistance: 40).onEnded { v in
                // 摄像头控制条与底部控制坞上的横拖不翻页（安卓同理拦截）
                if showCameraBar && camera.running && v.startLocation.y < 170 { return }
                if v.startLocation.y > geo.size.height - 120 { return }
                if v.translation.width < -60 { showHistory = true }
                if v.translation.width > 60 { showHistory = false }
            })
        }
        .onAppear {
            session.connect(roomUrl: roomUrl)
            session.cameraFrameProvider = { nil }
        }
        .onDisappear {
            frameTimer?.invalidate()
            cameraBarTask?.cancel()
            camera.stop()
            session.hangup()
        }
        .onChange(of: session.connected) { _, connected in
            if connected { hasConnected = true }
        }
        .onChange(of: camera.running) { _, running in
            // 安卓镜头真正跑起来才浮现控制条 2.6 秒
            if running { revealCameraBar(hold: 2.6) }
        }
        .sheet(isPresented: $showListenSheet) { listenSheet }
    }

    // MARK: - 通话页

    func callPage(geo: CGSize, landscape: Bool) -> some View {
        let compact = !landscape && geo.width < 380
        return ZStack(alignment: .top) {
            if !camera.running { idleIdentity(landscape: landscape, height: geo.height) }
            VStack(spacing: 12) {
                header(landscape: landscape)
                    .padding(.leading, 14)
                    .padding(.trailing, landscape ? 98 : 14)
                secondRow
                    .padding(.leading, 14)
                    .padding(.trailing, landscape ? 98 : 14)
            }
            .padding(.top, 14)
            bottomArea(geo: geo, landscape: landscape, compact: compact)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }

    /// 顶栏下方一行：左摄像头控制条、居中页码点、右记录胶囊（安卓同为 top 80）。
    /// 控制条浮现时页码点与记录胶囊下移 44 让位。
    var secondRow: some View {
        let barVisible = camera.running && showCameraBar
        let shift: CGFloat = barVisible ? 44 : 0
        return ZStack(alignment: .top) {
            pageDots.padding(.top, shift)
                .frame(maxWidth: .infinity, alignment: .center)
            HStack(alignment: .top, spacing: 0) {
                if barVisible {
                    cameraBar
                        .transition(.opacity.combined(with: .scale(scale: 0.965, anchor: .topLeading)))
                }
                Spacer(minLength: 0)
                historyHint.padding(.top, shift)
            }
        }
        .animation(.easeOut(duration: 0.24), value: barVisible)
    }

    var pageDots: some View {
        HStack(spacing: 5) {
            Capsule().fill(p.accentStrong)
                .frame(width: showHistory ? 6 : 18, height: 6)
                .opacity(showHistory ? 0.55 : 1)
            Capsule().fill(a(p.accent, 120))
                .frame(width: showHistory ? 18 : 6, height: 6)
                .opacity(showHistory ? 1 : 0.55)
        }
        .animation(.easeOut(duration: 0.16), value: showHistory)
        .accessibilityHidden(true)
    }

    var historyHint: some View {
        Button { showHistory = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "text.bubble.fill")
                    .font(.system(size: 13)).foregroundStyle(p.accentStrong)
                    .frame(width: 15, height: 15)
                Text("记录").font(.system(size: 11, weight: .bold))
                    .foregroundStyle(p.textSecondary)
            }
            .padding(.horizontal, 11).padding(.vertical, 7)
            .background(GlassSurfaceBackground(cornerRadius: 14, tint: strongTint))
        }
        .buttonStyle(CallPressStyle())
        .accessibilityLabel("查看聊天记录")
    }

    // MARK: - 顶栏

    func header(landscape: Bool) -> some View {
        Group {
            if landscape {
                // 横屏拆左右两块浮岛，中间留空露画面
                HStack(spacing: 0) {
                    headerLeft.padding(6)
                        .background(GlassSurfaceBackground(cornerRadius: 24, tint: strongTint))
                    Spacer(minLength: 24)
                    headerRight.padding(6)
                        .background(GlassSurfaceBackground(cornerRadius: 24, tint: strongTint))
                }
            } else {
                HStack(spacing: 0) { headerLeft; headerRight }
                    .padding(6)
                    .background(GlassSurfaceBackground(cornerRadius: 24, tint: strongTint))
            }
        }
    }

    var headerLeft: some View {
        HStack(spacing: 0) {
            avatarSquare(size: 34, radius: 12).padding(.leading, 8)
            VStack(alignment: .leading, spacing: 1) {
                Text("视频通话").font(.system(size: 14, weight: .bold))
                    .foregroundStyle(p.textPrimary).lineLimit(1)
                HStack(spacing: 5) {
                    Circle().fill(statusDotColor).frame(width: 5, height: 5)
                    Text(session.statusText).font(.system(size: 10.5))
                        .foregroundStyle(p.textTertiary).lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .padding(.leading, 10)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    var headerRight: some View {
        HStack(spacing: 0) {
            Text(hasConnected ? session.botName : "正在连接…")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(p.textPrimary).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 10)
            // 安卓 secondaryButton「结束」66×42、圆角 14、fillSubtle、13 号字
            GlassButton(title: "结束", style: .secondary, height: 42) { dismiss() }
                .frame(width: 66)
                .padding(.trailing, 4)
                .buttonStyle(CallPressStyle())
        }
        .frame(maxWidth: .infinity)
    }

    var statusDotColor: Color {
        let s = session.statusText
        if s.contains("失败") || s.contains("中断") || s.contains("无效") { return errorText }
        return p.accentStrong
    }

    /// 安卓头像是圆角方形玻璃面（顶栏 34/圆角 12，身份层 122/圆角 20），不是圆形。
    func avatarSquare(size: CGFloat, radius: CGFloat) -> some View {
        Group {
            if let data = theme.effectiveAvatarData, let img = UIImage(data: data) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                ZStack {
                    a(p.accent, 52)
                    Image(systemName: "heart.fill")
                        .font(.system(size: size * 0.42)).foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .background(GlassSurfaceBackground(cornerRadius: radius, tint: surfaceTint))
    }

    // MARK: - 身份层（镜头关闭）

    func idleIdentity(landscape: Bool, height: CGFloat) -> some View {
        VStack(spacing: 0) {
            ZStack {
                // 安卓 halo breathing：1 → 1.16，3.2 秒往返
                TimelineView(.animation) { timeline in
                    let t = timeline.date.timeIntervalSince1970
                    let phase = 0.5 - 0.5 * cos(t * 2 * Double.pi / 6.4)
                    Circle().strokeBorder(a(p.accent, 76), lineWidth: 2)
                        .frame(width: 156, height: 156)
                        .scaleEffect(1 + 0.16 * phase)
                }
                .frame(width: 156, height: 156)
                avatarSquare(size: 122, radius: 20)
            }
            .frame(width: 156, height: 156)
            Text(session.connected ? "镜头关闭 · 只发送语音与字幕" : "正在建立通话")
                .font(.system(size: 14)).foregroundStyle(p.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.top, 20).padding(.bottom, 2)
            Text("点下方「镜头」可以打开视频")
                .font(.system(size: 11.5)).foregroundStyle(p.textTertiary)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
        }
        .padding(.horizontal, 28)
        .padding(.top, 30)
        .padding(.bottom, landscape ? 95 : min(280, height * 0.36))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }

    // MARK: - 底部区

    func bottomArea(geo: CGSize, landscape: Bool, compact: Bool) -> some View {
        Group {
            if landscape {
                HStack(alignment: .bottom, spacing: 10) {
                    bottomMix(geo: geo, landscape: true)
                    dock(landscape: true, compact: false)
                }
                .padding(.leading, 10).padding(.trailing, 14).padding(.bottom, 10)
            } else {
                VStack(spacing: 8) {
                    bottomMix(geo: geo, landscape: false)
                    dock(landscape: false, compact: compact)
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 10).padding(.bottom, 10)
            }
        }
    }

    /// 对话卡 + 输入条：竖屏上下堆叠（间距 8），横屏并排（权重 1 : 1.2，间距 8）。
    func bottomMix(geo: CGSize, landscape: Bool) -> some View {
        Group {
            if landscape {
                let avail = max(geo.width - 10 - 14 - 74 - 10 - 8, 200)
                HStack(alignment: .bottom, spacing: 8) {
                    dialogueCard(landscape: true).frame(width: avail / 2.2)
                    textInputBar(landscape: true).frame(width: avail * 1.2 / 2.2)
                }
            } else {
                VStack(spacing: 8) {
                    dialogueCard(landscape: false)
                    textInputBar(landscape: false)
                }
            }
        }
    }

    func dialogueCard(landscape: Bool) -> some View {
        let handsFree = session.listenMode == "hands_free"
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("实时对话").font(.system(size: 10, weight: .bold)).tracking(0.8)
                    .foregroundStyle(p.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                VoiceLevelView(level: session.voiceLevel)
                    .frame(width: 30, height: 14)
                    .opacity(handsFree && !session.handsFreePaused ? 1 : 0)
                    .padding(.trailing, 8)
                listenChip
            }
            .padding(.bottom, 7)
            if !session.userLine.isEmpty {
                Text(session.userLine).font(.system(size: 11.5))
                    .foregroundStyle(p.textTertiary)
                    .lineLimit(landscape ? 1 : 2).lineSpacing(2.3)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.bottom, 6)
            }
            Text(subtitleDisplay).font(.system(size: 15, weight: .bold))
                .foregroundStyle(p.textPrimary)
                .lineLimit(landscape ? 2 : 4).lineSpacing(3.3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, landscape ? 8 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GlassSurfaceBackground(cornerRadius: 20, tint: strongTint))
    }

    var subtitleDisplay: String {
        if !session.subtitle.isEmpty { return session.subtitle }
        if session.listenMode == "hands_free" {
            return session.handsFreePaused ? "点麦克风继续聆听" : "直接开口就好，我在听"
        }
        return session.connected ? "我在听" : "按住下方麦克风说话"
    }

    var listenChip: some View {
        Button { showListenSheet = true } label: {
            Text(listenChipText).font(.system(size: 10, weight: .bold))
                .foregroundStyle(p.textSecondary)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(a(p.accent, p.isLight ? 30 : 40),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(a(p.accent, 78), lineWidth: 1))
        }
        .buttonStyle(CallPressStyle())
        .accessibilityLabel("当前说话方式：\(session.listenMode == "hands_free" ? "持续聆听" : "按住说话")，点按切换")
    }

    var listenChipText: String {
        if session.listenMode != "hands_free" { return "按住说话 · 切换" }
        return session.handsFreePaused ? "聆听已暂停 · 切换" : "持续聆听 · 切换"
    }

    func textInputBar(landscape: Bool) -> some View {
        HStack(spacing: 8) {
            TextField("", text: $input,
                      prompt: Text("也可以输入文字").foregroundColor(hintColor))
                .font(.system(size: 14)).foregroundStyle(p.textPrimary)
                .tint(p.accent)
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(GlassSurfaceBackground(cornerRadius: 12, tint: p.glassFillSubtle))
                .onSubmit(sendInput)
            // 安卓 primaryButton「发送」68×44、圆角 14、14 号字、accent 渐变
            GlassButton(title: "发送", enabled: session.connected && !input.isEmpty,
                        style: .primary, height: 44) { sendInput() }
                .frame(width: 68)
                .buttonStyle(CallPressStyle())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, landscape ? 8 : 10)
        .background(GlassSurfaceBackground(cornerRadius: 24, tint: strongTint))
    }

    // MARK: - 控制坞（圆形五键）

    func dock(landscape: Bool, compact: Bool) -> some View {
        let normal: CGFloat = landscape ? 48 : (compact ? 50 : 56)
        let small: CGFloat = landscape ? 44 : (compact ? 44 : 50)
        let talk: CGFloat = landscape ? 58 : (compact ? 68 : 74)
        let pad: CGFloat = landscape ? 8 : (compact ? 8 : 12)
        let buttons = Group {
            controlButton(icon: "video.fill",
                          label: camera.running ? "关闭镜头" : "镜头",
                          size: normal,
                          fill: camera.running ? a(p.accent, p.isLight ? 58 : 70) : a(p.strokeRgb, 38),
                          stroke: camera.running ? a(p.accent, 160) : a(p.strokeRgb, 70),
                          fg: p.textSecondary, enabled: true) { toggleCamera() }
            controlButton(icon: "arrow.clockwise", label: "切换", size: small,
                          fill: a(p.strokeRgb, 30), stroke: a(p.strokeRgb, 54),
                          fg: p.textSecondary, enabled: camera.running) {
                camera.switchCamera(); exposureBias = 0
            }
            talkButton(size: talk)
            controlButton(icon: session.muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                          label: session.muted ? "已静音" : "静音", size: normal,
                          fill: session.muted ? errorBg : a(p.strokeRgb, 38),
                          stroke: session.muted ? a(errorText, 140) : a(p.strokeRgb, 70),
                          fg: session.muted ? errorText : p.textSecondary,
                          enabled: session.connected,
                          a11y: session.muted ? "开启 Bot 语音" : "关闭 Bot 语音") {
                session.toggleMute()
            }
            controlButton(icon: "phone.down.fill", label: "挂断", size: normal,
                          fill: errorBg, stroke: a(errorText, 140),
                          fg: errorText, enabled: true) { dismiss() }
        }
        return Group {
            if landscape {
                VStack(spacing: 8) { buttons }
            } else {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    // 竖屏五键由等宽间隔均匀摊满整条坞（安卓 6 个等权重 Space）
                    buttonsWithSpacers(normal: normal, small: small, talk: talk)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(pad)
        .background(GlassSurfaceBackground(cornerRadius: 24, tint: strongTint))
    }

    /// 竖屏坞内五键 + 键间等宽间隔（与 dock 共用同一组按钮定义需展开，故单独列）。
    @ViewBuilder
    func buttonsWithSpacers(normal: CGFloat, small: CGFloat, talk: CGFloat) -> some View {
        controlButton(icon: "video.fill",
                      label: camera.running ? "关闭镜头" : "镜头", size: normal,
                      fill: camera.running ? a(p.accent, p.isLight ? 58 : 70) : a(p.strokeRgb, 38),
                      stroke: camera.running ? a(p.accent, 160) : a(p.strokeRgb, 70),
                      fg: p.textSecondary, enabled: true) { toggleCamera() }
        Spacer(minLength: 4)
        controlButton(icon: "arrow.clockwise", label: "切换", size: small,
                      fill: a(p.strokeRgb, 30), stroke: a(p.strokeRgb, 54),
                      fg: p.textSecondary, enabled: camera.running) {
            camera.switchCamera(); exposureBias = 0
        }
        Spacer(minLength: 4)
        talkButton(size: talk)
        Spacer(minLength: 4)
        controlButton(icon: session.muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                      label: session.muted ? "已静音" : "静音", size: normal,
                      fill: session.muted ? errorBg : a(p.strokeRgb, 38),
                      stroke: session.muted ? a(errorText, 140) : a(p.strokeRgb, 70),
                      fg: session.muted ? errorText : p.textSecondary,
                      enabled: session.connected,
                      a11y: session.muted ? "开启 Bot 语音" : "关闭 Bot 语音") {
            session.toggleMute()
        }
        Spacer(minLength: 4)
        controlButton(icon: "phone.down.fill", label: "挂断", size: normal,
                      fill: errorBg, stroke: a(errorText, 140),
                      fg: errorText, enabled: true) { dismiss() }
    }

    /// 安卓 callControlButton：圆形玻璃底、图标 22、状态小字 9.5 粗、间距 2；
    /// 禁用 alpha 0.45；按压 pressScale 0.97。
    func controlButton(icon: String, label: String, size: CGFloat,
                       fill: Color, stroke: Color, fg: Color, enabled: Bool,
                       a11y: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 22))
                Text(label).font(.system(size: 9.5, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(fg)
            .frame(width: size, height: size)
            .background(Circle().fill(fill))
            .overlay(Circle().strokeBorder(stroke, lineWidth: 1))
            .contentShape(Circle())
        }
        .buttonStyle(CallPressStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .animation(.easeOut(duration: 0.16), value: enabled)
        .accessibilityLabel(a11y ?? label)
    }

    /// 麦克风键：accent 底（聆听激活时更深）、图标 mic、按住时缩到 0.92。
    func talkButton(size: CGFloat) -> some View {
        let handsFree = session.listenMode == "hands_free"
        let active = handsFree && !session.handsFreePaused
        let label = handsFree
            ? (session.handsFreePaused ? "继续聆听" : session.speaking ? "正在听你说" : "聆听中")
            : (session.recording ? "松开发送" : "按住说话")
        return VStack(spacing: 2) {
            Image(systemName: "mic.fill").font(.system(size: 22))
            Text(label).font(.system(size: 9.5, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(p.textPrimary)
        .frame(width: size, height: size)
        .background(Circle().fill(a(p.accent, active ? (p.isLight ? 72 : 92) : 52)))
        .overlay(Circle().strokeBorder(a(p.accent, active ? 200 : 150), lineWidth: 1))
        .contentShape(Circle())
        .scaleEffect(talkPressed ? 0.92 : 1)
        .animation(talkPressed ? .easeOut(duration: 0.09)
                   : .spring(response: 0.36, dampingFraction: 0.62), value: talkPressed)
        .opacity(session.connected ? 1 : 0.45)
        .animation(.easeOut(duration: 0.16), value: session.connected)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard session.connected else { return }
                if !talkPressed { talkPressed = true }
                if !handsFree && !session.recording { session.startRecording() }
            }
            .onEnded { _ in
                talkPressed = false
                guard session.connected else { return }
                if handsFree { session.toggleHandsFreePause() }
                else if session.recording { session.stopRecording(sendAudio: true) }
            })
        .accessibilityLabel(handsFree
            ? (session.handsFreePaused ? "点按继续持续聆听" : "持续聆听已开启，点按暂停")
            : "按住说话，松开发送")
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - 摄像头控制条

    /// 安卓 CallCameraControlBar：左上角小条、圆角 24、padding 9/6；
    /// 滑块 76×28 + 倍率 32、分隔线、曝光 −/值/+ 圆钮 24、手电圆钮 26。
    var cameraBar: some View {
        HStack(spacing: 0) {
            Slider(value: Binding(get: { Double(camera.zoom) },
                                  set: { camera.setZoom(CGFloat($0)) }), in: 1...4) { editing in
                if !editing { revealCameraBar(hold: 1.8) }
            }
            .tint(p.accent)
            .frame(width: 76, height: 28)
            .accessibilityLabel("变焦")
            Text(zoomText).font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(p.textPrimary)
                .frame(width: 32, height: 28)
            barDivider
            stepButton("−", a11y: "降低曝光") {
                camera.stepExposure(-0.5)
                exposureBias = max(exposureBias - 0.5, -2)
                revealCameraBar(hold: 1.8)
            }
            Text(exposureText).font(.system(size: 11, weight: .bold))
                .foregroundStyle(p.textSecondary)
                .frame(width: 32, height: 28)
            stepButton("+", a11y: "提高曝光") {
                camera.stepExposure(0.5)
                exposureBias = min(exposureBias + 0.5, 2)
                revealCameraBar(hold: 1.8)
            }
            if !camera.front {
                barDivider
                Button {
                    camera.setTorch(!camera.torchOn)
                    revealCameraBar(hold: 1.8)
                } label: {
                    Image(systemName: "bolt.fill").font(.system(size: 13))
                        .foregroundStyle(camera.torchOn ? p.accentStrong : p.textSecondary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(camera.torchOn
                            ? a(p.accent, 60) : a(p.strokeRgb, 30)))
                        .contentShape(Circle())
                }
                .buttonStyle(CallPressStyle())
                .accessibilityLabel(camera.torchOn ? "关闭手电筒" : "打开手电筒")
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(GlassSurfaceBackground(cornerRadius: 24, tint: strongTint))
    }

    var barDivider: some View {
        Rectangle().fill(a(p.strokeRgb, 44)).frame(width: 1, height: 16)
            .padding(.horizontal, 5)
    }

    func stepButton(_ label: String, a11y: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.system(size: 15, weight: .bold))
                .foregroundStyle(p.textPrimary)
                .frame(width: 24, height: 24)
                .background(Circle().fill(a(p.strokeRgb, 30)))
                .contentShape(Circle())
        }
        .buttonStyle(CallPressStyle())
        .accessibilityLabel(a11y)
    }

    var zoomText: String {
        let rounded = (Double(camera.zoom) * 10).rounded() / 10
        return rounded.truncatingRemainder(dividingBy: 1) == 0
            ? "\(Int(rounded))×" : String(format: "%.1f×", rounded)
    }

    var exposureText: String {
        if exposureBias == 0 { return "0" }
        let v = abs(exposureBias)
        let body = v.truncatingRemainder(dividingBy: 1) == 0
            ? "\(Int(v))" : String(format: "%.1f", v)
        return (exposureBias > 0 ? "+" : "−") + body
    }

    func revealCameraBar(hold: Double) {
        withAnimation(.spring(response: 0.24, dampingFraction: 0.8)) { showCameraBar = true }
        cameraBarTask?.cancel()
        cameraBarTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(hold * 1_000_000_000))
            if !Task.isCancelled {
                withAnimation(.easeOut(duration: 0.16)) { showCameraBar = false }
            }
        }
    }

    // MARK: - 历史页

    var historyPage: some View {
        VStack(spacing: 0) {
            Button { showHistory = false } label: {
                HStack(spacing: 0) {
                    Text("聊天记录").font(.system(size: 15, weight: .bold))
                        .foregroundStyle(p.textPrimary)
                    Text("\(session.transcript.count) 条").font(.system(size: 10.5))
                        .foregroundStyle(p.textTertiary).padding(.leading, 8)
                    Spacer(minLength: 0)
                    Text("右滑返回通话").font(.system(size: 10.5))
                        .foregroundStyle(p.textTertiary)
                }
                .padding(.horizontal, 18).padding(.bottom, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("返回通话")
            Rectangle().fill(a(p.strokeRgb, 36)).frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(session.transcript) { line in
                            HStack(spacing: 0) {
                                if line.isBot { bubble(line); Spacer(minLength: 56) }
                                else { Spacer(minLength: 56); bubble(line) }
                            }.id(line.id)
                        }
                    }
                    .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 14)
                }
                .onChange(of: session.transcript.count) { _, _ in
                    if let last = session.transcript.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
        }
        .padding(.top, 14).padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GlassSurfaceBackground(cornerRadius: 26, tint: strongTint))
        .padding(12)
    }

    func bubble(_ line: TranscriptLine) -> some View {
        VStack(alignment: line.isBot ? .leading : .trailing, spacing: 0) {
            Text(line.speaker).font(.system(size: 9.5, weight: .bold)).tracking(0.38)
                .foregroundStyle(p.textTertiary)
                .padding(.horizontal, 4).padding(.bottom, 3)
            Text(line.text)
                .font(.system(size: 13.5, weight: line.isBot ? .bold : .regular))
                .foregroundStyle(line.isBot ? p.textPrimary : p.textSecondary)
                .lineSpacing(2.7)
                .padding(.horizontal, 13).padding(.vertical, 8)
                .background(a(line.isBot ? p.strokeRgb : p.accent,
                              line.isBot ? 32 : (p.isLight ? 44 : 52)),
                            in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay {
                    if line.isBot {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(a(p.strokeRgb, 40), lineWidth: 1)
                    }
                }
        }
    }

    // MARK: - 说话方式面板（安卓 GlassSheet）

    var listenSheet: some View {
        ZStack {
            GlassBackground().ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                Capsule().fill(a(p.textSecondary, 110)).frame(width: 38, height: 5)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4).padding(.bottom, 10)
                Text("说话方式").font(.system(size: 19, weight: .bold))
                    .foregroundStyle(p.textPrimary).padding(.bottom, 8)
                Text("切换会立即生效，并记住到下一次通话。持续聆听需要麦克风权限。")
                    .font(.system(size: 13.5)).foregroundStyle(p.textSecondary)
                    .lineSpacing(3.8).padding(.bottom, 10)
                listenOption("push_to_talk", "按住说话",
                             "按住麦克风时录音，松开发送。安静环境或想精确控制每一句时更可靠。")
                listenOption("hands_free", "持续聆听",
                             "自动判断你什么时候开口、什么时候说完，分段发送；Bot 说话时你开口会立刻打断播放。")
                Text("持续聆听用手机自己的录音电平判断说话起止；嘈杂环境可能把背景声当成一句话，可以随时切回按住说话。")
                    .font(.system(size: 11.5)).foregroundStyle(p.textTertiary)
                    .lineSpacing(2.9)
                    .padding(.horizontal, 4).padding(.top, 8)
                Spacer(minLength: 12)
                GlassButton(title: "关闭", style: .secondary, height: 48) {
                    showListenSheet = false
                }
                .buttonStyle(CallPressStyle())
                .padding(.top, 6)
            }
            .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 18)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
    }

    func listenOption(_ mode: String, _ title: String, _ desc: String) -> some View {
        let selected = session.listenMode == mode
        return Button {
            session.setListenMode(mode); showListenSheet = false
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Text(title).font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(p.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Circle()
                        .fill(selected ? a(p.accent, 70) : Color.clear)
                        .overlay(Circle().strokeBorder(
                            selected ? a(p.accent, 190) : a(p.textSecondary, 120),
                            lineWidth: 1))
                        .frame(width: 16, height: 16)
                }
                Text(desc).font(.system(size: 11.5))
                    .foregroundStyle(p.textSecondary)
                    .lineSpacing(2.5)
                    .multilineTextAlignment(.leading)
                    .padding(.top, 5)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GlassSurfaceBackground(
                cornerRadius: 14,
                tint: selected ? a(p.accent, p.isLight ? 32 : 44) : p.glassFillSubtle,
                stroke: selected ? a(p.accent, 150) : p.glassStroke))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(CallPressStyle(scale: 0.985))
        .padding(.bottom, 8)
        .accessibilityLabel(title)
    }

    // MARK: - 动作（逻辑与原版一致）

    func sendInput() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        session.sendText(text); input = ""
    }

    func toggleCamera() {
        if camera.running {
            frameTimer?.invalidate(); frameTimer = nil
            cameraBarTask?.cancel()
            camera.stop()
            session.sendCameraFrame(active: false, imageDataUrl: nil)
            withAnimation(.easeOut(duration: 0.16)) { showCameraBar = false }
        } else {
            camera.start()
            session.sendCameraFrame(active: true, imageDataUrl: nil)
            revealCameraBar(hold: 2.6)
            frameTimer?.invalidate()
            frameTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
                Task { @MainActor in
                    guard camera.running, session.connected else { return }
                    let frame = await camera.captureFrame()
                    session.sendCameraFrame(active: true, imageDataUrl: frame)
                }
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 800_000_000)
                if camera.running, session.connected {
                    session.sendCameraFrame(active: true, imageDataUrl: await camera.captureFrame())
                }
            }
        }
    }
}

/// 安卓 pressScale(0.97)：按下 90ms 缩小，松开回弹（涟漪层 iOS 无对应，用缩放代替）。
private struct CallPressStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.easeOut(duration: 0.09), value: configuration.isPressed)
    }
}
