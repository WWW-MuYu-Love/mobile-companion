import AVFoundation
import Foundation

struct TranscriptLine: Identifiable {
    let id = UUID()
    var speaker: String
    var text: String
    var isBot: Bool
}

/// Together 通话房间 WebSocket 协议（对齐安卓 NativeCallActivity）：
/// 房间 URL 形如 http(s)://host/join/<ticket>，转 ws(s)://host/ws?ticket=<ticket>，
/// 断线用 ready 里的 resume_token 以 ?resume= 重连。
/// 收：ready/status/user_text/bot_delta/bot_text/audio/tts_fallback/call_tts/stop_audio/notice/error
/// 发：call_state/user_text/audio_utterance(base64 m4a)/call_activity
@MainActor
final class CallSession: NSObject, ObservableObject {
    @Published var statusText = "正在接通"
    @Published var subtitle = ""
    @Published var botName = "Bot"
    @Published var connected = false
    @Published var transcript: [TranscriptLine] = []
    @Published var recording = false
    @Published var muted = false
    @Published var listenMode: String = UserDefaults.standard.string(forKey: "listen_mode") ?? "push_to_talk" {
        didSet { UserDefaults.standard.set(listenMode, forKey: "listen_mode") }
    }
    @Published var handsFreePaused = false
    @Published var speaking = false
    @Published var voiceLevel: Double = 0
    @Published var userLine = ""
    var cameraFrameProvider: (() -> String?)?
    var cameraActive = false
    private var vadTimer: Timer?
    private var noiseFloor = 520.0
    private var loudStreak = 0
    private var speechStartedAt: Date?
    private var lastLoudAt: Date?
    private var segmentStartedAt: Date?
    private var bargedIn = false

    private var task: URLSessionWebSocketTask?
    private var resumeToken = ""
    private var roomUrl = ""
    private var reconnectAttempt = 0
    private var userLeaving = false
    private var recorder: AVAudioRecorder?
    private var recordingURL: URL?
    private var player: AVAudioPlayer?
    private let synthesizer = AVSpeechSynthesizer()

    func connect(roomUrl: String) {
        self.roomUrl = roomUrl
        userLeaving = false
        openSocket()
    }

    func hangup() {
        userLeaving = true
        if connected { send(["type": "call_state", "active": false]) }
        stopHandsFree()
        stopRecording(sendAudio: false)
        stopPlayback()
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        connected = false
    }

    private func endpoint() -> (url: URL, origin: String)? {
        guard let comps = URLComponents(string: roomUrl.trimmingCharacters(in: .whitespaces)),
              let scheme = comps.scheme, scheme == "http" || scheme == "https",
              let host = comps.host else { return nil }
        let authority = comps.port.map { "\(host):\($0)" } ?? host
        let origin = "\(scheme)://\(authority)"
        var credential: String
        if !resumeToken.isEmpty {
            credential = "resume=" + resumeToken.addingPercentEncoding(
                withAllowedCharacters: .urlQueryAllowed)!
        } else {
            let parts = comps.path.split(separator: "/")
            guard parts.count == 2, parts[0] == "join" else { return nil }
            credential = "ticket=" + String(parts[1]).addingPercentEncoding(
                withAllowedCharacters: .urlQueryAllowed)!
        }
        let wsScheme = scheme == "https" ? "wss" : "ws"
        guard let url = URL(string: "\(wsScheme)://\(authority)/ws?\(credential)") else { return nil }
        return (url, origin)
    }

    private func openSocket() {
        guard !userLeaving else { return }
        guard let endpoint = endpoint() else {
            statusText = "房间凭证无效，请返回后重新创建通话"
            return
        }
        statusText = resumeToken.isEmpty ? "正在接通" : "正在恢复通话"
        var request = URLRequest(url: endpoint.url)
        request.setValue(endpoint.origin, forHTTPHeaderField: "Origin")
        request.setValue("ios-v1", forHTTPHeaderField: "X-Together-Native-Client")
        let socket = URLSession.shared.webSocketTask(with: request)
        task = socket
        socket.resume()
        receiveLoop(socket)
    }

    private func receiveLoop(_ socket: URLSessionWebSocketTask) {
        socket.receive { [weak self] result in
            Task { @MainActor in
                guard let self, self.task === socket else { return }
                switch result {
                case .success(let message):
                    if case .string(let text) = message,
                       let data = text.data(using: .utf8),
                       let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                        self.handle(json)
                    }
                    self.receiveLoop(socket)
                case .failure(let error):
                    self.connected = false
                    self.scheduleReconnect(reason: error.localizedDescription)
                }
            }
        }
    }

    private func scheduleReconnect(reason: String) {
        guard !userLeaving, reconnectAttempt < 6 else {
            if !userLeaving { statusText = "通话恢复失败，请返回后重新进入" }
            return
        }
        reconnectAttempt += 1
        let delay = min(pow(2.0, Double(reconnectAttempt)), 30)
        statusText = "连接中断 · \(Int(delay)) 秒后自动恢复"
        subtitle = String(reason.prefix(80))
        Task {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if !userLeaving { openSocket() }
        }
    }

    private func handle(_ message: [String: Any]) {
        switch message["type"] as? String ?? "" {
        case "ready":
            connected = true
            reconnectAttempt = 0
            resumeToken = message["resume_token"] as? String ?? ""
            let room = message["room"] as? [String: Any] ?? [:]
            botName = room["bot_name"] as? String ?? "Bot"
            statusText = "已接通"
            subtitle = "我在听"
            send(["type": "call_state", "active": true])
            send(["type": "call_frame", "active": cameraActive])
            if listenMode == "hands_free" && !handsFreePaused { startHandsFree() }
        case "status":
            statusText = message["text"] as? String ?? "通话中"
        case "user_text":
            userLine = message["text"] as? String ?? ""
            addLine(speaker: "你", text: userLine, isBot: false)
        case "bot_delta":
            subtitle = message["text"] as? String ?? ""
        case "bot_text":
            let text = message["text"] as? String ?? ""
            if !text.isEmpty {
                subtitle = text
                addLine(speaker: botName, text: text, isBot: true)
            }
        case "audio":
            if muted { showMuted(message) } else { playAudio(message) }
        case "tts_fallback":
            if muted { showMuted(message) } else { speakFallback(message) }
        case "call_tts":
            muted = !((message["enabled"] as? Bool) ?? true)
            if muted { stopPlayback() }
        case "stop_audio":
            stopPlayback()
        case "notice":
            subtitle = message["message"] as? String ?? ""
        case "error":
            statusText = message["message"] as? String ?? "房间处理失败"
        default:
            break
        }
    }

    private func addLine(speaker: String, text: String, isBot: Bool) {
        guard !text.isEmpty else { return }
        transcript.append(TranscriptLine(speaker: speaker, text: text, isBot: isBot))
        if transcript.count > 40 { transcript.removeFirst(transcript.count - 40) }
    }

    func sendText(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, connected else { return }
        stopPlayback()
        send(["type": "user_text", "text": text, "source": "ios_native"])
    }

    func toggleMute() {
        muted.toggle()
        if muted { stopPlayback() }
        send(["type": "set_call_tts", "enabled": !muted])
    }

    // MARK: - 录音（按住说话，m4a/AAC 对齐安卓）

    func startRecording() {
        guard connected, !recording else { return }
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            Task { @MainActor in
                guard let self, granted else {
                    self?.subtitle = "未授予麦克风权限"
                    return
                }
                self.beginRecording()
            }
        }
    }

    private func beginRecording() {
        stopPlayback()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .voiceChat,
                                    options: [.defaultToSpeaker, .allowBluetoothHFP])
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("native-call-\(Int(Date().timeIntervalSince1970 * 1000)).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 96000,
            ]
            let next = try AVAudioRecorder(url: url, settings: settings)
            next.isMeteringEnabled = true
            next.record()
            recorder = next
            recordingURL = url
            recording = true
            statusText = "正在听你说"
            send(["type": "call_activity"])
        } catch {
            subtitle = error.localizedDescription
        }
    }

    func stopRecording(sendAudio: Bool) {
        guard recording else { return }
        recording = false
        recorder?.stop()
        recorder = nil
        statusText = "我在听"
        guard sendAudio, let url = recordingURL,
              let data = try? Data(contentsOf: url), data.count >= 256 else {
            if let recordingURL { try? FileManager.default.removeItem(at: recordingURL) }
            recordingURL = nil
            return
        }
        try? FileManager.default.removeItem(at: url)
        recordingURL = nil
        var payload: [String: Any] = [
            "type": "audio_utterance",
            "utterance_id": UUID().uuidString,
            "mime": "audio/mp4",
            "data": data.base64EncodedString(),
            "client_local_time": ISO8601DateFormatter().string(from: Date()),
            "client_timezone": TimeZone.current.identifier,
        ]
        if cameraActive, let frame = cameraFrameProvider?() { payload["frame"] = frame }
        send(payload)
    }

    // MARK: - 播放

    private func playAudio(_ message: [String: Any]) {
        guard let base64 = message["data"] as? String,
              let data = Data(base64Encoded: base64) else { return }
        stopPlayback()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
            player = try AVAudioPlayer(data: data)
            player?.delegate = self
            player?.play()
        } catch {
            subtitle = "Bot 音频播放失败"
            return
        }
        let text = (message["display_text"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (message["text"] as? String ?? "")
        if !text.isEmpty {
            subtitle = text
            addLine(speaker: botName, text: text, isBot: true)
        }
    }

    private func speakFallback(_ message: [String: Any]) {
        let spoken = message["text"] as? String ?? ""
        let visible = (message["display_text"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? spoken
        if !visible.isEmpty {
            subtitle = visible
            addLine(speaker: botName, text: visible, isBot: true)
        }
        guard !spoken.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: spoken)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        synthesizer.speak(utterance)
    }

    private func showMuted(_ message: [String: Any]) {
        let text = (message["display_text"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (message["text"] as? String ?? "")
        if !text.isEmpty {
            subtitle = text
            addLine(speaker: botName, text: text, isBot: true)
        }
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    // MARK: - 持续聆听 VAD（对齐 CallListenPolicy：自适应阈值/900ms静音/380ms最短/20s最长/barge-in）
    func setListenMode(_ mode: String) {
        listenMode = mode
        if mode == "hands_free" {
            handsFreePaused = false
            subtitle = "持续聆听已开启：直接开口即可"
            if connected { startHandsFree() }
        } else {
            stopHandsFree()
            subtitle = "已切回按住说话"
        }
    }
    func toggleHandsFreePause() {
        if handsFreePaused {
            handsFreePaused = false; subtitle = "持续聆听中"
            if connected { startHandsFree() }
        } else {
            handsFreePaused = true; stopHandsFree(); subtitle = "已暂停聆听"
        }
    }
    func startHandsFree() {
        guard connected, listenMode == "hands_free", !handsFreePaused, vadTimer == nil else { return }
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            Task { @MainActor in
                guard let self, granted else {
                    self?.subtitle = "未授予麦克风权限，已暂停持续聆听"
                    self?.handsFreePaused = true
                    return
                }
                self.beginSegment()
                self.vadTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.vadTick() }
                }
            }
        }
    }
    func stopHandsFree() {
        vadTimer?.invalidate(); vadTimer = nil
        speaking = false; voiceLevel = 0
        if recording { stopRecording(sendAudio: false) }
    }
    private func beginSegment() {
        segmentStartedAt = Date(); speechStartedAt = nil; lastLoudAt = nil
        loudStreak = 0; bargedIn = false
        if !recording { beginRecording() }
        statusText = "持续聆听中"
    }
    private func vadTick() {
        guard let recorder, recording else { return }
        recorder.updateMeters()
        let db = Double(recorder.averagePower(forChannel: 0)) // -160..0
        let amplitude = pow(10, db / 20) * 32767
        voiceLevel = min(amplitude / 11000, 1)
        let threshold = min(max(noiseFloor * 2.4 + 900, 2200), 9500)
        let now = Date()
        if amplitude < threshold { noiseFloor += (amplitude - noiseFloor) * 0.08 }
        if speechStartedAt == nil {
            if amplitude >= threshold {
                loudStreak += 1
                if loudStreak >= 2 {
                    speechStartedAt = now; lastLoudAt = now; speaking = true
                    statusText = "正在听你说"
                }
            } else { loudStreak = 0 }
        } else {
            if amplitude >= threshold {
                lastLoudAt = now
                let botPlaying = player?.isPlaying == true || synthesizer.isSpeaking
                if !bargedIn, botPlaying, amplitude >= threshold * 1.45,
                   now.timeIntervalSince(speechStartedAt!) >= 0.42 {
                    bargedIn = true; stopPlayback()
                }
            } else if let last = lastLoudAt, now.timeIntervalSince(last) >= 0.9 {
                finishSegment(send: last.timeIntervalSince(speechStartedAt!) >= 0.38)
                return
            }
        }
        if let seg = segmentStartedAt, now.timeIntervalSince(seg) >= 20 {
            finishSegment(send: speechStartedAt != nil)
        }
    }
    private func finishSegment(send: Bool) {
        speaking = false; voiceLevel = 0
        stopRecording(sendAudio: send)
        Task {
            try? await Task.sleep(nanoseconds: 240_000_000)
            if connected, listenMode == "hands_free", !handsFreePaused, vadTimer != nil {
                beginSegment()
            }
        }
    }
    // MARK: - 摄像头帧（5秒一帧由 CallView 定时调用）
    func sendCameraFrame(active: Bool, imageDataUrl: String?) {
        cameraActive = active
        var payload: [String: Any] = ["type": "call_frame", "active": active]
        if let imageDataUrl { payload["image"] = imageDataUrl }
        send(payload)
    }
    var isBotPlaying: Bool { player?.isPlaying == true || synthesizer.isSpeaking }

    private func send(_ payload: [String: Any]) {
        guard let task,
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return }
        task.send(.string(text)) { _ in }
    }
}

extension CallSession: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {}
}
