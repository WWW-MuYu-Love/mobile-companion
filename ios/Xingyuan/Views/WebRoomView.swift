import AVFoundation
import SwiftUI
import WebKit

/// 游戏/一起看/一起读/工作协同房间先用 WKWebView 打开网关代理的房间页
/// （安卓游戏与工作协同同样是 WebView，一起看为原生播放器，iOS MVP 先网页）。
///
/// 原生 chrome 全面对齐安卓 RoomActivity：安卓没有原生顶栏、标题和
/// 「结束」按钮，WebView 占满系统栏 insets 内的全部区域，网页自带顶栏
/// 因此不会被原生栏压住；退出走系统返回键（可后退先 webView.goBack，
/// 否则 finish）。iOS fullScreenCover 没有系统返回键，等价入口是左缘
/// 右滑（同为 iOS 返回手势位）+ 错误面板里的「返回房间列表」。
/// 原生只保留安卓同款三件套：居中加载态、居中错误面板、外链拦截提示。
struct WebRoomView: View {
    var urlString: String
    var title: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var theme = ThemeStore.shared
    @State private var isLoading: Bool
    @State private var errorMessage: String?
    @State private var toastMessage: String?
    @State private var canGoBack = false
    @State private var reloadToken = 0
    @State private var goBackToken = 0
    @State private var toastTask: Task<Void, Never>?

    init(urlString: String, title: String) {
        self.urlString = urlString
        self.title = title
        let valid = Self.validURL(urlString) != nil
        _isLoading = State(initialValue: valid)
        // 无效链接的错误面板在 onAppear 时滑入，与安卓 showRoomError 一致。
        _errorMessage = State(initialValue: nil)
    }

    private var roomURL: URL? { Self.validURL(urlString) }

    /// 安卓 validRoomUrl 的界面口径：空链接与无效链接分别报错。
    /// 具体的协议/私网策略由创建房间的上游校验，这里只判空与可解析，
    /// 避免把局域网 HTTP 游戏房间误杀。
    private static func validURL(_ value: String) -> URL? {
        guard let url = URL(string: value),
              let scheme = url.scheme, scheme == "http" || scheme == "https",
              url.host != nil else { return nil }
        return url
    }

    private static func invalidMessage(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "房间链接为空，请返回后重新创建。"
            : "房间链接不符合安全要求：视频通话必须使用 HTTPS，LAN 版的一起看与工作协同仅允许私有网络 HTTP。"
    }

    /// 安卓 loadingText 按 mode 分文案：game 专属，其余（含 work）走共同房间。
    private var loadingText: String {
        title == "游戏房间" ? "正在进入游戏房间…" : "正在进入共同房间…"
    }

    var body: some View {
        ZStack {
            // 安卓 root 背景 GlassBackgroundDrawable 铺满全屏，
            // 内容区再按 systemBars/cutout insets 内缩（applyGlassSystemInsets）。
            GlassBackground()
            if let url = roomURL {
                RoomWebView(
                    url: url,
                    reloadToken: reloadToken,
                    goBackToken: goBackToken,
                    onLoadingChange: { loading in
                        // 安卓 onPageStarted：隐藏错误面板并显示加载态。
                        if loading { errorMessage = nil }
                        isLoading = loading
                    },
                    onError: { message in
                        // 安卓 showRoomError：面板自下方 16dp 滑入，360ms。
                        withAnimation(reduceMotion ? .easeOut(duration: 0.16)
                                                   : .easeOut(duration: 0.36)) {
                            errorMessage = message
                            isLoading = false
                        }
                    },
                    onBlockedNavigation: { showToast("已阻止离开当前房间") },
                    onCanGoBackChange: { canGoBack = $0 }
                )
                // 不 ignoresSafeArea：四边安全区即安卓的系统栏 insets，
                // 网页顶栏落在状态栏之下、底栏落在 Home 指示条之上，
                // 不再与原生 chrome 或系统栏重叠。
            }
            if isLoading && errorMessage == nil {
                loadingOverlay
            }
            if let errorMessage {
                errorPanel(errorMessage)
            }
            if let toastMessage {
                toast(toastMessage)
            }
        }
        // 安卓 enableGlassEdgeToEdge 按主题明暗切换系统栏图标，
        // 不再写死深色，浅色主题下加载/错误 chrome 跟随 palette。
        .preferredColorScheme(theme.isLight ? .light : .dark)
        .simultaneousGesture(edgeBackGesture)
        .accessibilityAction(.escape) { dismiss() }
        // 安卓 FLAG_KEEP_SCREEN_ON：房间页期间不息屏。
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            if roomURL == nil {
                withAnimation(reduceMotion ? .easeOut(duration: 0.16)
                                           : .easeOut(duration: 0.36)) {
                    errorMessage = Self.invalidMessage(urlString)
                }
            }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            toastTask?.cancel()
        }
    }

    /// 安卓加载态：36dp 居中转圈 + 13sp secondary 文案，
    /// 文案框高 28dp、中心在屏幕中心下方 62dp。不拦截网页触摸。
    private var loadingOverlay: some View {
        ZStack {
            ProgressView()
                .controlSize(.large)
                .tint(Theme.accent)
                .frame(width: 36, height: 36)
                .accessibilityLabel("正在连接房间")
            Text(loadingText)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .offset(y: 62)
        }
        .allowsHitTesting(false)
    }

    /// 安卓 buildErrorPanel：左右 margin 24、padding 20/18、圆角 20
    /// （RADIUS_CARD_DP）、glassPanel 以 errorText alpha78 染色；
    /// 文案 14 粗 errorText 居中、行高 1.15；按钮行距文案 12。
    /// 「重试连接」是安卓面板唯一的按钮（secondaryButton）；
    /// 「返回房间列表」为 iOS 无系统返回键的等价出口，样式同 secondary。
    private func errorPanel(_ message: String) -> some View {
        VStack(spacing: 0) {
            Text(message)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.error)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .frame(maxWidth: .infinity)
            HStack(spacing: 12) {
                RoomSecondaryButton(title: "重试连接", reduceMotion: reduceMotion) { retry() }
                RoomSecondaryButton(title: "返回房间列表", reduceMotion: reduceMotion) { dismiss() }
            }
            .padding(.top, 12)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
        .background(GlassSurfaceBackground(cornerRadius: 20,
                                           tint: Theme.error.opacity(78.0 / 255)))
        .padding(.horizontal, 24)
        .transition(reduceMotion
                    ? AnyTransition.opacity
                    : AnyTransition.offset(y: 16).combined(with: .opacity))
        // 安卓 errorMessage 的 ACCESSIBILITY_LIVE_REGION_ASSERTIVE。
        .onAppear { AccessibilityNotification.Announcement(message).post() }
    }

    /// 安卓外链拦截走系统 Toast；这里用同语义的玻璃小条近似，
    /// 底部居中、13sp、停留约 2 秒，不拦截触摸。
    private func toast(_ message: String) -> some View {
        VStack {
            Spacer(minLength: 0)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(GlassSurfaceBackground(cornerRadius: 14,
                                                   tint: theme.palette.glassFillSubtle))
                .padding(.bottom, 24)
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    /// 左缘右滑 = 安卓返回键：网页可后退先 goBack，否则退出房间。
    private var edgeBackGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                guard value.startLocation.x < 24,
                      value.translation.width > 72,
                      abs(value.translation.height) < 80 else { return }
                if canGoBack {
                    goBackToken += 1
                } else {
                    dismiss()
                }
            }
    }

    private func retry() {
        // 安卓 loadRoom：重新校验后 loadUrl(roomUrl) 全量重载。
        guard roomURL != nil else {
            errorMessage = Self.invalidMessage(urlString)
            return
        }
        errorMessage = nil
        isLoading = true
        reloadToken += 1
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.16)) { toastMessage = message }
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.16)) { toastMessage = nil }
        }
    }
}

/// 安卓 secondaryButton 逐项复刻：高 48、左右 padding 12（宽度随文案，
/// 不是 GlassButton 的整行宽）、圆角 14（RADIUS_BUTTON_DP）、
/// fillSubtle 玻璃面、13sp textPrimary、单行、pressScale(0.97)
/// 按下 90ms / 松手 360ms 弹簧回位。Theme 的 GlassButton 整行宽且
/// 无按压缩放，与安卓面板按钮不一致，故本地复刻、复用玻璃面组件。
private struct RoomSecondaryButton: View {
    var title: String
    var reduceMotion: Bool
    var action: () -> Void
    @ObservedObject private var theme = ThemeStore.shared

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(theme.palette.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minHeight: 48)
                .background(GlassSurfaceBackground(cornerRadius: 14,
                                                   tint: theme.palette.glassFillSubtle))
        }
        .buttonStyle(RoomPressStyle(reduceMotion: reduceMotion))
    }
}

/// 安卓 pressScale 默认值 0.97（ActionCard 的 0.985 不适用于按钮）：
/// 按下 DURATION_TAP_MS=90 easeOut，松手 DURATION_SLOW_MS=360
/// OvershootInterpolator(1.12) 近似为低阻尼弹簧。减弱动效时不缩放。
private struct RoomPressStyle: ButtonStyle {
    var reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(configuration.isPressed
                       ? .easeOut(duration: 0.09)
                       : .spring(response: 0.36, dampingFraction: 0.62),
                       value: configuration.isPressed)
    }
}

/// 房间页缩放锁定（安卓 setSupportZoom(false)）：zoom scale 上下限
/// 都钉在 1、关回弹缩放、禁捏合手势；已被捏偏时无动画拉回。
/// 单靠这里仍可能被 WebKit 按 viewport 重置，故另有 zoomLockScript
/// 锁 viewport，两层一起才稳。
private func lockRoomZoom(_ webView: WKWebView) {
    let scrollView = webView.scrollView
    scrollView.minimumZoomScale = 1
    scrollView.maximumZoomScale = 1
    scrollView.bouncesZoom = false
    scrollView.pinchGestureRecognizer?.isEnabled = false
    if scrollView.zoomScale != 1 {
        scrollView.setZoomScale(1, animated: false)
    }
}

private struct RoomWebView: UIViewRepresentable {
    var url: URL
    var reloadToken: Int
    var goBackToken: Int
    var onLoadingChange: (Bool) -> Void
    var onError: (String) -> Void
    var onBlockedNavigation: () -> Void
    var onCanGoBackChange: (Bool) -> Void

    func makeCoordinator() -> RoomWebCoordinator {
        RoomWebCoordinator(roomURL: url)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // 局域网 HTTP 不是安全上下文，WKWebView 里 navigator.mediaDevices
        // 直接是 undefined，房间页调用 getUserMedia 会抛
        // "undefined is not an object (evaluating 'navigator.mediaDevices.getUserMedia')"。
        // 注入 shim：仅在原生 getUserMedia 缺失时，用原生麦克风 PCM
        // 喂 WebAudio 生成的 MediaStream 顶替；HTTPS 下原生可用则不介入。
        config.userContentController.addUserScript(WKUserScript(
            source: RoomWebCoordinator.mediaDevicesShim,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        config.userContentController.addScriptMessageHandler(
            context.coordinator, contentWorld: .page, name: "xingyuanMic"
        )
        // 安卓 setSupportZoom(false) 的网页层等价：锁 viewport 禁捏合/
        // 双击缩放。只禁 scrollView.pinchGestureRecognizer 不够——它在
        // makeUIView 时常还没创建（可选链落空），页面加载后 WebKit
        // 又按 viewport 重置 zoom scale，于是游戏/协同页仍能捏小到
        // 四成、整页浮在玻璃背景上（缩放重影）。保留页面原 viewport
        // 内容，只追加 maximum-scale/user-scalable，不动其布局宽度。
        config.userContentController.addUserScript(WKUserScript(
            source: RoomWebCoordinator.zoomLockScript,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        ))
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        lockRoomZoom(webView)
        webView.uiDelegate = context.coordinator
        webView.navigationDelegate = context.coordinator
        context.coordinator.webView = webView
        context.coordinator.bindCallbacks(from: self)
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        // pinch recognizer 可能在 makeUIView 之后才被 WebKit 创建，
        // 每次 update 再禁一次，并把已被捏偏的 scale 拉回 1。
        lockRoomZoom(uiView)
        context.coordinator.bindCallbacks(from: self)
        if reloadToken != context.coordinator.lastReloadToken {
            context.coordinator.lastReloadToken = reloadToken
            uiView.load(URLRequest(url: url))
        }
        if goBackToken != context.coordinator.lastGoBackToken {
            context.coordinator.lastGoBackToken = goBackToken
            if uiView.canGoBack { uiView.goBack() }
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: RoomWebCoordinator) {
        coordinator.stopMic()
        uiView.configuration.userContentController
            .removeScriptMessageHandler(forName: "xingyuanMic", contentWorld: .page)
        uiView.stopLoading()
    }
}

/// 房间页媒体权限与麦克风桥接（对齐安卓 RoomActivity.onPermissionRequest：
/// 只给房间同源页面授权；安卓工作协同只给音频、视频仅通话模式，
/// iOS 通话已是原生页，这里 WebView 房间同样只放行麦克风）。
private final class RoomWebCoordinator: NSObject, WKUIDelegate, WKNavigationDelegate,
    WKScriptMessageHandlerWithReply {
    private let roomURL: URL
    weak var webView: WKWebView?
    var lastReloadToken = 0
    var lastGoBackToken = 0
    private var onLoadingChange: ((Bool) -> Void)?
    private var onError: ((String) -> Void)?
    private var onBlockedNavigation: (() -> Void)?
    private var onCanGoBackChange: ((Bool) -> Void)?

    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private var micRunning = false

    init(roomURL: URL) {
        self.roomURL = roomURL
    }

    func bindCallbacks(from view: RoomWebView) {
        onLoadingChange = view.onLoadingChange
        onError = view.onError
        onBlockedNavigation = view.onBlockedNavigation
        onCanGoBackChange = view.onCanGoBackChange
    }

    private func reportLoading(_ loading: Bool) {
        DispatchQueue.main.async { [weak self] in self?.onLoadingChange?(loading) }
    }

    private func reportError(_ message: String) {
        DispatchQueue.main.async { [weak self] in self?.onError?(message) }
    }

    private func reportCanGoBack(_ webView: WKWebView) {
        let canGoBack = webView.canGoBack
        DispatchQueue.main.async { [weak self] in self?.onCanGoBackChange?(canGoBack) }
    }

    deinit {
        stopMic()
    }

    // MARK: - 安全上下文（HTTPS）下原生 getUserMedia 的授权

    func webView(_ webView: WKWebView,
                 requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        // WKSecurityOrigin.port 在默认端口时为 0，需先归一化再比。
        let originPort = origin.port == 0
            ? (origin.protocol == "https" ? 443 : 80) : origin.port
        let sameOrigin = origin.protocol == roomURL.scheme
            && origin.host == roomURL.host
            && originPort == Self.effectivePort(of: roomURL)
        // 系统层麦克风/摄像头权限仍由 WebKit 按 Info.plist 说明弹窗申请，
        // 这里只决定网页层是否放行：麦克风直接放行（对齐安卓），
        // 带摄像头的请求交给 WebKit 弹窗让用户决定，跨源一律拒绝。
        if !sameOrigin {
            decisionHandler(.deny)
        } else {
            decisionHandler(type == .microphone ? .grant : .prompt)
        }
    }

    // MARK: - 非安全上下文（局域网 HTTP）下 shim 的原生麦克风

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame,
              let frameURL = message.frameInfo.request.url,
              Self.sameOrigin(frameURL, roomURL) else {
            replyHandler(nil, "origin not allowed")
            return
        }
        let action = (message.body as? [String: Any])?["action"] as? String
        switch action {
        case "start":
            startMic(replyHandler: replyHandler)
        case "stop":
            stopMic()
            replyHandler(["ok": true], nil)
        default:
            replyHandler(nil, "unknown action")
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        // 页面跳转/刷新后旧流已失效，别让麦克风继续开着。
        stopMic()
        // 安卓 onPageStarted：隐藏错误面板、显示加载态。
        reportLoading(true)
        reportCanGoBack(webView)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // 页面加载完 WebKit 可能已重置 zoom scale / 新建 pinch
        // recognizer，再锁一次（见 lockRoomZoom）。
        lockRoomZoom(webView)
        // 安卓 onPageFinished：只隐藏加载态，错误面板不随之消失。
        reportLoading(false)
        reportCanGoBack(webView)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        reportLoadFailure(webView, error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!,
                 withError error: Error) {
        reportLoadFailure(webView, error)
    }

    /// 安卓 onReceivedError（主框架）：「房间连接失败…（host · 描述）」。
    private func reportLoadFailure(_ webView: WKWebView, _ error: Error) {
        let nsError = error as NSError
        // 重载/退出触发的取消不是连接失败，安卓重载同样不弹错误面板。
        guard nsError.code != NSURLErrorCancelled else { return }
        let failingURL = nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL ?? webView.url
        let host = failingURL?.host ?? "房间"
        reportError("房间连接失败，请检查组网连接后重试。（\(host) · \(nsError.localizedDescription)）")
        reportCanGoBack(webView)
    }

    /// 安卓 onReceivedHttpError：主框架 HTTP >= 400 弹错误面板，页面照常加载。
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if navigationResponse.isForMainFrame,
           let http = navigationResponse.response as? HTTPURLResponse,
           http.statusCode >= 400 {
            reportError("房间服务返回 HTTP \(http.statusCode)，请返回后重新创建或重试。")
        }
        decisionHandler(.allow)
    }

    /// 安卓 shouldOverrideUrlLoading：只允许房间同源导航，
    /// 跨源拦截并提示「已阻止离开当前房间」；新窗口链接改在当前页打开
    /// （安卓未开多窗口支持，同样落回当前 WebView）。
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let target = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        if target.scheme == "about" || Self.sameOrigin(target, roomURL) {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        } else {
            decisionHandler(.cancel)
            DispatchQueue.main.async { [weak self] in self?.onBlockedNavigation?() }
        }
    }

    private func startMic(replyHandler: @escaping (Any?, String?) -> Void) {
        if micRunning {
            replyHandler(["ok": true], nil)
            return
        }
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                guard let self else {
                    replyHandler(["ok": false, "message": "页面已关闭"], nil)
                    return
                }
                guard granted else {
                    replyHandler(["ok": false, "message": "未授予麦克风权限"], nil)
                    return
                }
                do {
                    try self.beginEngine()
                    replyHandler(["ok": true], nil)
                } catch {
                    replyHandler(["ok": false, "message": error.localizedDescription], nil)
                }
            }
        }
    }

    private func beginEngine() throws {
        guard !micRunning else { return }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat,
                                options: [.defaultToSpeaker, .allowBluetooth])
        try session.setActive(true)

        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard let targetFormat = AVAudioFormat(commonFormat: .pcmFormatInt16,
                                               sampleRate: 16000,
                                               channels: 1,
                                               interleaved: true),
              let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw NSError(domain: "RoomWebMic", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "麦克风格式不受支持"])
        }
        self.converter = converter
        input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
            self?.pushPCM(buffer, converter: converter, targetFormat: targetFormat)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            // 启动失败必须摘掉 tap，否则重试 installTap 会抛异常崩溃。
            input.removeTap(onBus: 0)
            self.converter = nil
            throw error
        }
        micRunning = true
    }

    func stopMic() {
        guard micRunning else { return }
        micRunning = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        converter = nil
    }

    /// 把一帧原生 PCM 转成 16kHz 单声道 Int16，base64 后喂给页面 shim。
    private func pushPCM(_ buffer: AVAudioPCMBuffer,
                         converter: AVAudioConverter,
                         targetFormat: AVAudioFormat) {
        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity)
        else { return }
        var conversionError: NSError?
        var supplied = false
        let status = converter.convert(to: output, error: &conversionError) { _, outStatus in
            if supplied {
                outStatus.pointee = .noDataNow
                return nil
            }
            supplied = true
            outStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, output.frameLength > 0,
              let channel = output.int16ChannelData else { return }
        let data = Data(bytes: channel[0], count: Int(output.frameLength) * MemoryLayout<Int16>.size)
        let base64 = data.base64EncodedString()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.micRunning else { return }
            self.webView?.evaluateJavaScript(
                "window.__xingyuanMicPush && window.__xingyuanMicPush('\(base64)',16000)",
                completionHandler: nil
            )
        }
    }

    private static func effectivePort(of url: URL) -> Int {
        url.port ?? (url.scheme == "https" ? 443 : 80)
    }

    private static func sameOrigin(_ left: URL, _ right: URL) -> Bool {
        left.scheme == right.scheme
            && left.host == right.host
            && effectivePort(of: left) == effectivePort(of: right)
    }

    /// 锁 viewport 禁缩放：已有 meta 时只追加 maximum-scale=1 与
    /// user-scalable=no（去掉原有的 maximum-scale/user-scalable
    /// 旧值防冲突），没有 meta 时按移动端默认新建。documentEnd
    /// 注入，此时 head/meta 已解析完。
    static let zoomLockScript = """
    (function () {
      var meta = document.querySelector('meta[name="viewport"]');
      if (!meta) {
        meta = document.createElement('meta');
        meta.name = 'viewport';
        meta.content = 'width=device-width, initial-scale=1';
        document.head.appendChild(meta);
      }
      var parts = meta.content.split(',').map(function (p) {
        return p.trim();
      }).filter(function (p) {
        return p && !/^(maximum-scale|user-scalable)\\s*=/i.test(p);
      });
      parts.push('maximum-scale=1', 'user-scalable=no');
      meta.content = parts.join(', ');
    })();
    """

    /// 仅当原生 mediaDevices.getUserMedia 缺失（非安全上下文）时生效：
    /// getUserMedia 返回 WebAudio 生成的音频流，样本由原生麦克风推送；
    /// track.stop() 回调原生停麦。视频请求明确拒绝，不再抛 undefined。
    static let mediaDevicesShim = """
    (function () {
      if (navigator.mediaDevices && navigator.mediaDevices.getUserMedia) return;
      var handler = window.webkit && window.webkit.messageHandlers
        && window.webkit.messageHandlers.xingyuanMic;
      if (!handler) return;
      var ctx = null, dest = null, stream = null, track = null;
      var nextTime = 0, sources = [];
      window.__xingyuanMicPush = function (b64, sampleRate) {
        if (!ctx || !dest) return;
        var bin = atob(b64), len = bin.length >> 1;
        if (!len) return;
        var buf = ctx.createBuffer(1, len, sampleRate);
        var ch = buf.getChannelData(0);
        for (var i = 0; i < len; i++) {
          var v = bin.charCodeAt(i * 2) | (bin.charCodeAt(i * 2 + 1) << 8);
          ch[i] = (v > 32767 ? v - 65536 : v) / 32768;
        }
        var src = ctx.createBufferSource();
        src.buffer = buf;
        src.connect(dest);
        var t = Math.max(ctx.currentTime + 0.05, nextTime);
        if (t - ctx.currentTime > 1) {
          sources.forEach(function (s) { try { s.stop(); } catch (e) {} });
          sources = [];
          t = ctx.currentTime + 0.05;
        }
        src.onended = function () {
          var i = sources.indexOf(src);
          if (i >= 0) sources.splice(i, 1);
        };
        sources.push(src);
        src.start(t);
        nextTime = t + buf.duration;
      };
      function ensureStream() {
        if (stream && track && track.readyState === 'live') return stream;
        ctx = ctx || new (window.AudioContext || window.webkitAudioContext)();
        dest = ctx.createMediaStreamDestination();
        stream = dest.stream;
        track = stream.getAudioTracks()[0];
        var origStop = track.stop.bind(track);
        track.stop = function () {
          origStop();
          stream = null; track = null; dest = null; nextTime = 0;
          handler.postMessage({ action: 'stop' }).catch(function () {});
        };
        return stream;
      }
      function getUserMedia(constraints) {
        if (!constraints || (!constraints.audio && !constraints.video)) {
          return Promise.reject(new DOMException(
            'getUserMedia requires audio or video constraints', 'TypeError'));
        }
        if (!constraints.audio) {
          return Promise.reject(new DOMException(
            '当前房间页仅支持麦克风，摄像头请用视频通话', 'NotAllowedError'));
        }
        var s = ensureStream();
        return handler.postMessage({ action: 'start' }).then(function (res) {
          if (!res || !res.ok) {
            throw new DOMException(
              (res && res.message) || '未授予麦克风权限', 'NotAllowedError');
          }
          return ctx.resume().then(function () { return s; });
        });
      }
      var md = navigator.mediaDevices || {};
      md.getUserMedia = getUserMedia;
      if (!md.enumerateDevices) {
        md.enumerateDevices = function () {
          return Promise.resolve([{ deviceId: 'default', kind: 'audioinput',
            label: 'iPhone 麦克风', groupId: '' }]);
        };
      }
      if (!md.getSupportedConstraints) {
        md.getSupportedConstraints = function () {
          return { echoCancellation: true, noiseSuppression: true,
                   autoGainControl: true };
        };
      }
      if (!md.addEventListener) {
        md.addEventListener = function () {};
        md.removeEventListener = function () {};
        md.dispatchEvent = function () { return true; };
      }
      try {
        Object.defineProperty(navigator, 'mediaDevices',
          { value: md, configurable: true });
      } catch (e) { /* 定义失败则保持原样，页面走原报错路径 */ }
    })();
    """
}
