import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

/// 一起看原生播放器：AVPlayer + 房间 WS（resolve_media/player_state/user_text/ping）。
@MainActor
final class WatchSession: NSObject, ObservableObject {
    @Published var statusText = "正在连接房间"
    @Published var connected = false
    @Published var subtitle = ""
    @Published var title = ""
    @Published var hasMedia = false
    @Published var resolving = false
    let player = AVPlayer()
    private var task: URLSessionWebSocketTask?
    private var resumeToken = ""
    private var roomUrl = ""
    private var attempt = 0
    private var leaving = false
    private var source = ""
    private var heartbeat: Timer?
    private var audioPlayer: AVAudioPlayer?
    private var lastStateSent: Date = .distantPast

    func connect(roomUrl: String) { self.roomUrl = roomUrl; open() }
    func leave() {
        leaving = true
        sendState(event: "pause")
        heartbeat?.invalidate()
        task?.cancel(with: .normalClosure, reason: nil)
        player.pause()
    }
    private func endpoint() -> (URL, String)? {
        guard let comps = URLComponents(string: roomUrl), let scheme = comps.scheme,
              let host = comps.host else { return nil }
        let authority = comps.port.map { "\(host):\($0)" } ?? host
        let cred: String
        if !resumeToken.isEmpty {
            cred = "resume=" + resumeToken.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)!
        } else {
            let parts = comps.path.split(separator: "/")
            guard parts.count == 2, parts[0] == "join" else { return nil }
            cred = "ticket=" + String(parts[1]).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)!
        }
        let ws = scheme == "https" ? "wss" : "ws"
        guard let url = URL(string: "\(ws)://\(authority)/ws?\(cred)") else { return nil }
        return (url, "\(scheme)://\(authority)")
    }
    private func open() {
        guard !leaving, let (url, origin) = endpoint() else {
            statusText = "房间凭证无效，请返回后重新创建"; return
        }
        statusText = resumeToken.isEmpty ? "正在连接房间" : "正在恢复房间"
        var req = URLRequest(url: url)
        req.setValue(origin, forHTTPHeaderField: "Origin")
        req.setValue("ios-watch-v1", forHTTPHeaderField: "X-Together-Native-Client")
        let socket = URLSession.shared.webSocketTask(with: req)
        task = socket; socket.resume()
        receive(socket)
    }
    private func receive(_ socket: URLSessionWebSocketTask) {
        socket.receive { [weak self] result in
            Task { @MainActor in
                guard let self, self.task === socket else { return }
                switch result {
                case .success(let msg):
                    if case .string(let text) = msg, let data = text.data(using: .utf8),
                       let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                        self.handle(json)
                    }
                    self.receive(socket)
                case .failure:
                    self.connected = false
                    self.scheduleReconnect()
                }
            }
        }
    }
    private func scheduleReconnect() {
        guard !leaving, attempt < 6 else {
            if !leaving { statusText = "房间恢复失败，请返回后重新进入" }
            return
        }
        attempt += 1
        let delay = min(pow(2.0, Double(attempt)), 30)
        statusText = "连接中断 · \(Int(delay)) 秒后恢复"
        Task {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if !leaving { open() }
        }
    }
    private func handle(_ m: [String: Any]) {
        switch m["type"] as? String ?? "" {
        case "ready":
            connected = true; attempt = 0
            resumeToken = m["resume_token"] as? String ?? ""
            statusText = "已连接"
            heartbeat?.invalidate()
            heartbeat = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.send(["type": "ping"])
                    self?.sendState(event: "")
                }
            }
        case "media_resolving":
            resolving = true; statusText = m["message"] as? String ?? "正在解析视频"
        case "media_ready":
            resolving = false
            if let url = m["url"] as? String, let u = URL(string: url) {
                load(url: u, title: m["title"] as? String ?? "视频",
                     source: url, resume: m["resume_time"] as? Double ?? 0)
            }
        case "media_error":
            resolving = false; statusText = m["message"] as? String ?? "视频解析失败"
        case "bot_delta", "bot_text", "tts_fallback":
            subtitle = (m["display_text"] as? String) ?? (m["text"] as? String ?? "")
        case "audio":
            subtitle = (m["display_text"] as? String) ?? (m["text"] as? String ?? "")
            if let b64 = m["data"] as? String, let data = Data(base64Encoded: b64) {
                audioPlayer = try? AVAudioPlayer(data: data); audioPlayer?.play()
            }
        case "status": statusText = m["text"] as? String ?? statusText
        case "notice": subtitle = m["message"] as? String ?? ""
        case "error": statusText = m["message"] as? String ?? "房间处理失败"
        default: break
        }
    }
    func openUrl(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespaces)
        if text.contains("bilibili.com") || text.contains("b23.tv") {
            resolving = true; statusText = "正在解析视频"
            send(["type": "resolve_media", "url": text])
        } else if let url = URL(string: text), ["http", "https"].contains(url.scheme ?? "") {
            load(url: url, title: url.lastPathComponent, source: text, resume: 0)
        } else {
            statusText = "媒体地址不符合安全要求"
        }
    }
    func loadLocal(_ url: URL) {
        _ = url.startAccessingSecurityScopedResource()
        load(url: url, title: url.lastPathComponent,
             source: "local:" + String(url.absoluteString.suffix(80)), resume: 0)
    }
    private func load(url: URL, title: String, source: String, resume: Double) {
        self.title = title; self.source = source; hasMedia = true
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        if resume > 0 { player.seek(to: CMTime(seconds: resume, preferredTimescale: 600)) }
        statusText = "视频已就绪"
        sendState(event: "loaded")
    }
    var stateDict: [String: Any] {
        let item = player.currentItem
        let dur = item?.duration.seconds ?? 0
        return ["title": title, "source": source,
                "current_time": player.currentTime().seconds,
                "duration": dur.isFinite ? dur : 0,
                "paused": player.rate == 0, "playback_rate": Double(player.rate)]
    }
    func sendState(event: String) {
        guard connected, !source.isEmpty else { return }
        if event.isEmpty, Date().timeIntervalSince(lastStateSent) < 15, player.rate != 0 { return }
        lastStateSent = Date()
        send(["type": "player_state", "event": event, "state": stateDict])
    }
    func sendText(_ text: String) {
        send(["type": "user_text", "text": text, "source": "ios_native", "state": stateDict])
    }
    private func send(_ payload: [String: Any]) {
        guard let task, let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return }
        task.send(.string(text)) { _ in }
    }
}

/// 一起看界面对齐 NativeWatchActivity.kt：
/// 顶栏浮岛（边距 14、圆角 22、内边距 8、strongSurfaceTint）、
/// 底部控制坞（边距 14/底 10、圆角 26、内边距 14/10）、
/// 字幕卡（圆角 20、14 号居中最多 3 行）、空状态卡（宽 282、圆角 20）、
/// 打开视频 GlassSheet。播放中 3.5 秒自动收起控制层，点画面切换显隐。
struct WatchView: View {
    var roomUrl: String
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var theme = ThemeStore.shared
    @StateObject private var session = WatchSession()
    @State private var showOpen = false
    @State private var showPicker = false
    @State private var urlInput = ""
    @State private var input = ""
    @State private var playing = false
    @State private var progress: Double = 0
    @State private var currentText = "00:00"
    @State private var durationText = "00:00"
    @State private var tick: Timer?
    @State private var chromeVisible = true
    @State private var immersive = false
    @State private var hideWork: DispatchWorkItem?
    @FocusState private var inputFocused: Bool

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if session.hasMedia {
                PlayerLayerView(player: session.player).ignoresSafeArea()
                // 点画面收起/唤回控制层（安卓单独触摸层）
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { toggleChrome() }
                    .ignoresSafeArea()
            } else {
                emptyState
            }
            if session.resolving {
                // 安卓 loading：48 见方居中，accentStrong 色
                ProgressView()
                    .controlSize(.large)
                    .tint(theme.palette.accentStrong)
                    .frame(width: 48, height: 48)
            }
            VStack(spacing: 0) {
                topBar
                    .allowsHitTesting(chromeVisible)
                    .opacity(chromeVisible ? 1 : 0)
                    .offset(y: chromeVisible ? 0 : -72)
                Spacer(minLength: 0)
                if !session.subtitle.isEmpty {
                    captionCard
                        // 字幕卡贴在控制坞顶边上方 16（坞高约 114 + 底边距 10）
                        .padding(.bottom, 16)
                }
                bottomDock
                    .allowsHitTesting(chromeVisible)
                    .opacity(chromeVisible ? 1 : 0)
                    .offset(y: chromeVisible ? 0 : 140)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
            .animation(.easeOut(duration: 0.24), value: chromeVisible)
        }
        .statusBarHidden(immersive)
        .persistentSystemOverlays(immersive ? .hidden : .automatic)
        .onAppear {
            session.connect(roomUrl: roomUrl)
            tick = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                Task { @MainActor in updateProgress() }
            }
        }
        .onDisappear {
            tick?.invalidate()
            hideWork?.cancel()
            session.leave()
        }
        .onChange(of: playing) { _, isPlaying in
            if isPlaying { scheduleChromeHide() } else { showChrome(autoHide: false) }
        }
        .onChange(of: inputFocused) { _, focused in
            if focused { showChrome(autoHide: false) }
        }
        .sheet(isPresented: $showOpen) {
            GlassSheetPanel {
                GlassSheetTitle(text: "打开视频")
                AndroidTextField(hint: "B 站链接或可播放的 HTTPS/HTTP 视频地址", text: $urlInput)
                    .keyboardType(.URL)
                    .autocapitalization(.none)
                    .autocorrectionDisabled()
                    .onSubmit { parseAndOpen() }
                GlassSheetButtonRow {
                    AndroidButton(title: "取消", kind: .secondary) { showOpen = false }
                    AndroidButton(title: "本地文件", kind: .secondary) {
                        showOpen = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            showPicker = true
                        }
                    }
                    AndroidButton(title: "解析并打开") { parseAndOpen() }
                }
            }
            .androidGlassSheetPresentation(height: 208)
        }
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.movie, .video]) { result in
            if case .success(let url) = result { session.loadLocal(url) }
        }
    }

    // MARK: - 顶栏浮岛

    private var topBar: some View {
        HStack(spacing: 0) {
            AndroidIconButton(systemImage: "arrow.left", label: "返回房间", size: 42) {
                dismiss()
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(session.title.isEmpty ? "一起看" : session.title)
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .lineLimit(1)
                Text(session.statusText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.palette.textTertiary)
                    .lineLimit(1)
            }
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            // 安卓 secondaryButton 压到 86×40、字号 12，未连接禁用
            AndroidButton(title: "打开视频", kind: .secondary, height: 40, fontSize: 12,
                          enabled: session.connected, fillsWidth: false, width: 86) {
                showOpen = true
                showChrome()
            }
            // 全屏 chip：11 粗 secondary、高 40、左右 10、圆角 12、
            // strokeRgb alpha28 底 + alpha60 描边，无按压缩放
            Button {
                immersive.toggle()
                showChrome()
            } label: {
                Text(immersive ? "退出全屏" : "全屏")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(theme.palette.textSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .frame(height: 40)
                    .background(theme.palette.strokeRgb.opacity(28.0 / 255),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(theme.palette.strokeRgb.opacity(60.0 / 255), lineWidth: 1))
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.leading, 6)
        }
        .padding(8)
        .frame(maxWidth: 960)
        .background(GlassSurfaceBackground(
            cornerRadius: 22,
            tint: theme.palette.strongSurfaceTint(strength: theme.glassStrength)))
    }

    // MARK: - 底部控制坞

    private var bottomDock: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                // 安卓 playButton：44 见方、无底、图标 textPrimary、无按压缩放
                Button { togglePlayback() } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(theme.palette.textPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(playing ? "暂停" : "播放")
                Text(currentText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.palette.textTertiary)
                    .frame(minWidth: 44)
                    .multilineTextAlignment(.center)
                Slider(value: $progress, in: 0...1) { editing in
                    if editing {
                        showChrome(autoHide: false)
                    } else if let item = session.player.currentItem {
                        let dur = item.duration.seconds
                        if dur.isFinite {
                            session.player.seek(to: CMTime(seconds: progress * dur, preferredTimescale: 600))
                            session.sendState(event: "seeked")
                        }
                        showChrome()
                    }
                }
                .tint(theme.palette.accentStrong)
                .frame(height: 36)
                .padding(.horizontal, 4)
                Text(durationText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.palette.textTertiary)
                    .frame(minWidth: 44)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 8) {
                AndroidTextField(hint: "和 Bot 说点什么", text: $input, height: 44,
                                 externalFocus: $inputFocused)
                    .onSubmit { sendText() }
                // 安卓 primaryButton 72×44，无禁用态，空输入点击忽略
                AndroidButton(title: "发送", height: 44, fillsWidth: false, width: 72) { sendText() }
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: 960)
        .background(GlassSurfaceBackground(
            cornerRadius: 26,
            tint: theme.palette.strongSurfaceTint(strength: theme.glassStrength)))
    }

    // MARK: - 字幕卡 / 空状态

    private var captionCard: some View {
        Text(session.subtitle)
            .font(.system(size: 14))
            .foregroundStyle(theme.palette.textPrimary)
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .lineSpacing(14 * 0.24)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: 960)
            .background(GlassSurfaceBackground(
                tint: theme.palette.strongSurfaceTint(strength: theme.glassStrength)))
    }

    private var emptyState: some View {
        ZStack {
            Color.black.opacity(150.0 / 255).ignoresSafeArea()
            VStack(spacing: 0) {
                // 安卓 ic_action_watch：描边显示器+播放三角，accentStrong，46 见方
                Image(systemName: "play.rectangle")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(theme.palette.accentStrong)
                    .frame(width: 46, height: 46)
                Text("还没有视频")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                Text("打开 B 站链接、视频直链或本地文件，\nBot 会和你同步播放进度。")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(12 * 0.3)
                // 安卓空状态按钮不随连接禁用，高 46，上距 16
                AndroidButton(title: "打开视频", height: 46) { showOpen = true }
                    .padding(.top, 16)
            }
            .padding(.horizontal, 22)
            .padding(.top, 22)
            .padding(.bottom, 20)
            .frame(width: 282)
            .background(GlassSurfaceBackground(
                tint: theme.palette.strongSurfaceTint(strength: theme.glassStrength)))
        }
    }

    // MARK: - 行为（逻辑不变，只补安卓控制层显隐）

    func togglePlayback() {
        if playing {
            session.player.pause()
            session.sendState(event: "pause")
        } else {
            if session.hasMedia {
                if progress > 0.99 { session.player.seek(to: .zero) }
                session.player.play()
                session.sendState(event: "play")
            } else {
                showOpen = true
            }
        }
        playing.toggle()
        showChrome()
    }

    func sendText() {
        let text = input.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, session.connected else { return }
        session.sendText(text)
        input = ""
        showChrome()
    }

    func parseAndOpen() {
        let text = urlInput.trimmingCharacters(in: .whitespaces)
        let valid = text.contains("bilibili.com") || text.contains("b23.tv")
            || (URL(string: text).map { ["http", "https"].contains($0.scheme ?? "") } ?? false)
        guard valid else {
            // 安卓校验失败弹 toast 且弹层不关
            session.statusText = "媒体地址不符合安全要求"
            return
        }
        session.openUrl(text)
        urlInput = ""
        showOpen = false
        showChrome()
    }

    func toggleChrome() {
        if chromeVisible {
            hideWork?.cancel()
            chromeVisible = false
        } else {
            showChrome()
        }
    }

    func showChrome(autoHide: Bool = true) {
        chromeVisible = true
        if autoHide, playing { scheduleChromeHide() }
    }

    func scheduleChromeHide() {
        hideWork?.cancel()
        let work = DispatchWorkItem {
            if playing, !inputFocused { chromeVisible = false }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5, execute: work)
    }

    func updateProgress() {
        guard let item = session.player.currentItem else { return }
        let dur = item.duration.seconds
        let cur = session.player.currentTime().seconds
        playing = session.player.rate != 0
        if dur.isFinite, dur > 0 {
            progress = cur / dur
            durationText = format(dur)
        }
        currentText = format(cur)
        if playing { session.sendState(event: "") }
    }

    /// 安卓 NativeWatchProtocol.formatClock：%02d:%02d
    func format(_ s: Double) -> String {
        guard s.isFinite else { return "00:00" }
        let total = max(Int(s), 0)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

/// 无原生控件的播放层（安卓 PlayerView useController=false），
/// 画面按比例适配、黑底，控制全部走自定义浮岛/控制坞。
struct PlayerLayerView: UIViewRepresentable {
    var player: AVPlayer
    func makeUIView(context: Context) -> PlayerLayerUIView {
        let view = PlayerLayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        view.backgroundColor = .black
        return view
    }
    func updateUIView(_ view: PlayerLayerUIView, context: Context) {
        if view.playerLayer.player !== player {
            view.playerLayer.player = player
        }
    }
    final class PlayerLayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
