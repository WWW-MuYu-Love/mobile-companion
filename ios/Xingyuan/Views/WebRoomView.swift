import AVFoundation
import SwiftUI
import WebKit

/// 游戏/一起看/一起读/工作协同房间先用 WKWebView 打开网关代理的房间页
/// （安卓游戏与工作协同同样是 WebView，一起看为原生播放器，iOS MVP 先网页）。
struct WebRoomView: View {
    var urlString: String
    var title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .top) {
            GlassBackground()
            if let url = URL(string: urlString) {
                RoomWebView(url: url)
                    .ignoresSafeArea(edges: .bottom)
            } else {
                Text("房间链接无效").foregroundStyle(Theme.error)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                Text(title).font(.headline).foregroundStyle(Theme.textPrimary)
                Spacer()
                Button("结束") { dismiss() }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .foregroundStyle(.white)
                    .background(Color.red.opacity(0.55), in: Capsule())
            }
            .padding(16)
            .background(.ultraThinMaterial.opacity(0.6))
        }
        .preferredColorScheme(.dark)
    }
}

private struct RoomWebView: UIViewRepresentable {
    var url: URL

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
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.uiDelegate = context.coordinator
        webView.navigationDelegate = context.coordinator
        context.coordinator.webView = webView
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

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

    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private var micRunning = false

    init(roomURL: URL) {
        self.roomURL = roomURL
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
