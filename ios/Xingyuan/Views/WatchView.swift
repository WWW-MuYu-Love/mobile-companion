import AVFoundation
import AVKit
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

struct WatchView: View {
    var roomUrl: String
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session = WatchSession()
    @State private var showOpen = false
    @State private var showPicker = false
    @State private var urlInput = ""
    @State private var input = ""
    @State private var playing = false
    @State private var progress: Double = 0
    @State private var currentText = "0:00"
    @State private var durationText = "0:00"
    @State private var tick: Timer?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if session.hasMedia {
                VideoPlayer(player: session.player).ignoresSafeArea()
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "play.rectangle.fill").font(.system(size: 52)).foregroundStyle(Theme.accent)
                    Text("还没有视频").font(.headline).foregroundStyle(.white)
                    Text("打开 B 站链接、视频直链或本地文件，\nBot 会和你同步播放进度。")
                        .multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.7))
                    GlassButton(title: "打开视频") { showOpen = true }
                        .frame(width: 200).disabled(!session.connected)
                }
            }
            VStack(spacing: 10) {
                HStack {
                    Button("返回房间") { dismiss() }.foregroundStyle(.white)
                    Spacer()
                    VStack(spacing: 1) {
                        Text(session.title.isEmpty ? "一起看" : session.title)
                            .font(.headline).foregroundStyle(.white).lineLimit(1)
                        Text(session.statusText).font(.caption).foregroundStyle(.white.opacity(0.7))
                    }
                    Spacer()
                    Button("打开视频") { showOpen = true }.foregroundStyle(.white)
                        .disabled(!session.connected).opacity(session.connected ? 1 : 0.4)
                }
                if session.resolving { ProgressView().tint(.white) }
                Spacer()
                if !session.subtitle.isEmpty {
                    Text(session.subtitle).foregroundStyle(.white)
                        .padding(12).background(Color.black.opacity(0.55),
                                                in: RoundedRectangle(cornerRadius: 14))
                }
                HStack(spacing: 12) {
                    Button {
                        if playing { session.player.pause(); session.sendState(event: "pause") }
                        else {
                            if session.hasMedia {
                                if progress > 0.99 { session.player.seek(to: .zero) }
                                session.player.play(); session.sendState(event: "play")
                            } else { showOpen = true }
                        }
                        playing.toggle()
                    } label: {
                        Image(systemName: playing ? "pause.fill" : "play.fill")
                            .frame(width: 44, height: 44)
                    }.foregroundStyle(.white)
                        .accessibilityLabel(playing ? "暂停" : "播放")
                    Text(currentText).font(.caption.monospaced()).foregroundStyle(.white)
                    Slider(value: $progress, in: 0...1) { editing in
                        if !editing, let item = session.player.currentItem {
                            let dur = item.duration.seconds
                            if dur.isFinite {
                                session.player.seek(to: CMTime(seconds: progress * dur, preferredTimescale: 600))
                                session.sendState(event: "seeked")
                            }
                        }
                    }
                    Text(durationText).font(.caption.monospaced()).foregroundStyle(.white)
                }
                HStack(spacing: 10) {
                    TextField("和 Bot 说点什么", text: $input).glassField()
                    Button("发送") {
                        session.sendText(input); input = ""
                    }.foregroundStyle(Theme.accent).disabled(input.isEmpty)
                }
            }.padding(18)
        }
        .onAppear {
            session.connect(roomUrl: roomUrl)
            tick = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                Task { @MainActor in updateProgress() }
            }
        }
        .onDisappear { tick?.invalidate(); session.leave() }
        .alert("打开视频", isPresented: $showOpen) {
            TextField("B 站链接或可播放的 HTTPS/HTTP 视频地址", text: $urlInput)
            Button("取消", role: .cancel) {}
            Button("本地文件") { showPicker = true }
            Button("解析并打开") { session.openUrl(urlInput); urlInput = "" }
        }
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.movie, .video]) { result in
            if case .success(let url) = result { session.loadLocal(url) }
        }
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
    func format(_ s: Double) -> String {
        guard s.isFinite else { return "0:00" }
        return String(format: "%d:%02d", Int(s) / 60, Int(s) % 60)
    }
}
