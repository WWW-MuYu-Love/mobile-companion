import SwiftUI

/// 通话页对齐安卓 NativeCallActivity：顶栏/对话卡/五键坞/双页历史/摄像头/持续聆听。
struct CallView: View {
    var roomUrl: String
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session = CallSession()
    @StateObject private var camera = CameraController()
    @State private var input = ""
    @State private var showHistory = false
    @State private var showListenSheet = false
    @State private var showCameraBar = false
    @State private var frameTimer: Timer?

    var body: some View {
        ZStack {
            // Background edge-to-edge; call content below stays in safe area.
            GlassBackground().ignoresSafeArea()
            if camera.running {
                // No pinch / double-tap zoom on the call page (cancelled at
                // the user's request); zoom is slider-only in cameraBar.
                // These no-op gestures swallow both on the preview layer.
                CameraPreview(session: camera.session).ignoresSafeArea()
                    .gesture(MagnificationGesture().onChanged { _ in })
                    .simultaneousGesture(TapGesture(count: 2).onEnded { })
                Color.black.opacity(0.25).ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            if showHistory { historyPage } else { callPage }
            VStack {
                Spacer()
                HStack(spacing: 6) {
                    Capsule().fill(showHistory ? Color.white.opacity(0.35) : Theme.accent)
                        .frame(width: showHistory ? 6 : 16, height: 6)
                    Capsule().fill(showHistory ? Theme.accent : Color.white.opacity(0.35))
                        .frame(width: showHistory ? 16 : 6, height: 6)
                }.padding(.bottom, 6)
            }
        }
        .gesture(DragGesture(minimumDistance: 40).onEnded { v in
            if v.translation.width < -60 { withAnimation { showHistory = true } }
            if v.translation.width > 60 { withAnimation { showHistory = false } }
        })
        .onAppear {
            session.connect(roomUrl: roomUrl)
            session.cameraFrameProvider = { nil }
        }
        .onDisappear {
            frameTimer?.invalidate()
            camera.stop()
            session.hangup()
        }
        .sheet(isPresented: $showListenSheet) { listenSheet }
    }

    var callPage: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                AvatarView(size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("视频通话").font(.headline).foregroundStyle(Theme.textPrimary)
                    HStack(spacing: 6) {
                        Circle().fill(session.connected ? Theme.ok : Color.gray).frame(width: 8, height: 8)
                        Text(session.statusText).font(.footnote).foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer()
                Text(session.botName).font(.subheadline).foregroundStyle(Theme.textSecondary)
                Button("结束") { dismiss() }
                    .padding(.horizontal, 16).padding(.vertical, 8).foregroundStyle(.white)
                    .background(Color.red.opacity(0.55), in: Capsule())
            }
            if camera.running && showCameraBar { cameraBar }
            if !camera.running {
                VStack(spacing: 10) {
                    AvatarView(size: 96)
                    Text("点下方「镜头」可以打开视频").font(.footnote).foregroundStyle(Theme.textSecondary)
                }.padding(.vertical, 18)
            } else { Spacer().frame(height: 60) }
            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("实时对话").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textPrimary)
                        VoiceLevelView(level: session.voiceLevel)
                        Spacer()
                        Button { showListenSheet = true } label: {
                            Text(listenChip).font(.caption)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Theme.accent.opacity(0.2), in: Capsule())
                                .foregroundStyle(Theme.textPrimary)
                        }
                    }
                    if !session.userLine.isEmpty {
                        Text(session.userLine).font(.footnote).foregroundStyle(Theme.textSecondary).lineLimit(2)
                    }
                    Text(session.subtitle.isEmpty ? "我在听" : session.subtitle)
                        .font(.body).foregroundStyle(Theme.textPrimary).lineLimit(4)
                }
            }
            HStack(spacing: 10) {
                TextField("也可以输入文字", text: $input).glassField().onSubmit(sendInput)
                Button("发送", action: sendInput).foregroundStyle(Theme.accent)
                    .disabled(!session.connected || input.isEmpty)
            }
            HStack {
                Button { withAnimation { showHistory = true } } label: {
                    Text("记录").font(.footnote)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.ultraThinMaterial.opacity(0.5), in: Capsule())
                        .foregroundStyle(Theme.textPrimary)
                }
                Spacer()
            }
            dock
        }.padding(20)
    }
    var listenChip: String {
        if session.listenMode != "hands_free" { return "按住说话 · 切换" }
        return session.handsFreePaused ? "聆听已暂停 · 切换" : "持续聆听 · 切换"
    }
    var cameraBar: some View {
        GlassCard {
            HStack(spacing: 14) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.textSecondary)
                Slider(value: Binding(get: { Double(camera.zoom) },
                                      set: { camera.setZoom(CGFloat($0)) }), in: 1...4)
                Button { camera.stepExposure(-0.5) } label: { Image(systemName: "sun.min") }
                Button { camera.stepExposure(0.5) } label: { Image(systemName: "sun.max") }
                Button { camera.setTorch(!camera.torchOn) } label: {
                    Image(systemName: camera.torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                }.accessibilityLabel(camera.torchOn ? "关闭手电筒" : "打开手电筒")
            }.foregroundStyle(Theme.textPrimary)
        }
    }
    var dock: some View {
        HStack(spacing: 10) {
            dockButton(camera.running ? "video.slash.fill" : "video.fill",
                       camera.running ? "关闭镜头" : "镜头") { toggleCamera() }
            dockButton("arrow.triangle.2.circlepath.camera.fill", "切换") { camera.switchCamera() }
                .disabled(!camera.running).opacity(camera.running ? 1 : 0.4)
            talkButton
            dockButton(session.muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                       session.muted ? "已静音" : "静音") { session.toggleMute() }
                .disabled(!session.connected).opacity(session.connected ? 1 : 0.4)
            dockButton("phone.down.fill", "挂断", red: true) { dismiss() }
        }
    }
    func dockButton(_ icon: String, _ label: String, red: Bool = false,
                    action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 18))
                Text(label).font(.caption2)
            }.frame(maxWidth: .infinity).padding(.vertical, 10)
                .foregroundStyle(.white)
                .background(red ? Color.red.opacity(0.55) : Color.white.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 16))
        }
    }
    var talkButton: some View {
        let handsFree = session.listenMode == "hands_free"
        let label = handsFree
            ? (session.handsFreePaused ? "继续聆听" : session.speaking ? "正在听你说" : "聆听中")
            : (session.recording ? "松开发送" : "按住说话")
        return Text(label).font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity).padding(.vertical, 16)
            .foregroundStyle(.white)
            .background(Theme.accent.opacity(session.recording || session.speaking ? 0.85 : 0.5),
                        in: RoundedRectangle(cornerRadius: 16))
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !handsFree && !session.recording { session.startRecording() }
                }
                .onEnded { _ in
                    if handsFree { session.toggleHandsFreePause() }
                    else if session.recording { session.stopRecording(sendAudio: true) }
                })
            .accessibilityLabel(handsFree ? "持续聆听已开启，点按暂停" : "按住说话，松开发送")
    }
    var historyPage: some View {
        VStack(spacing: 12) {
            HStack {
                Button("返回通话") { withAnimation { showHistory = false } }
                    .foregroundStyle(Theme.accent)
                Spacer()
                Text("聊天记录").font(.headline).foregroundStyle(Theme.textPrimary)
                Text("\(session.transcript.count) 条").font(.footnote).foregroundStyle(Theme.textSecondary)
                Spacer()
                Text("右滑返回通话").font(.caption).foregroundStyle(Theme.textSecondary)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(session.transcript) { line in
                            HStack {
                                if line.isBot { bubble(line); Spacer(minLength: 56) }
                                else { Spacer(minLength: 56); bubble(line) }
                            }.id(line.id)
                        }
                    }
                }.onChange(of: session.transcript.count) { _, _ in
                    if let last = session.transcript.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
        }.padding(20)
    }
    func bubble(_ line: TranscriptLine) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(line.speaker).font(.caption2).foregroundStyle(Theme.textSecondary)
            Text(line.text).foregroundStyle(Theme.textPrimary)
        }.padding(12)
            .background(line.isBot ? Color.white.opacity(0.1) : Theme.accent.opacity(0.3),
                        in: RoundedRectangle(cornerRadius: 16))
    }
    var listenSheet: some View {
        ZStack { GlassBackground()
            VStack(alignment: .leading, spacing: 14) {
                Text("说话方式").font(.title3.bold()).foregroundStyle(Theme.textPrimary)
                Text("切换会立即生效，并记住到下一次通话。持续聆听需要麦克风权限。")
                    .font(.footnote).foregroundStyle(Theme.textSecondary)
                listenOption("push_to_talk", "按住说话",
                             "按住麦克风时录音，松开发送。安静环境或想精确控制每一句时更可靠。")
                listenOption("hands_free", "持续聆听",
                             "自动判断你什么时候开口、什么时候说完，分段发送；Bot 说话时你开口会立刻打断播放。")
                Text("持续聆听用手机自己的录音电平判断说话起止；嘈杂环境可能把背景声当成一句话，可以随时切回按住说话。")
                    .font(.caption).foregroundStyle(Theme.textSecondary)
                GlassButton(title: "关闭") { showListenSheet = false }
                Spacer()
            }.padding(22)
        }
    }
    func listenOption(_ mode: String, _ title: String, _ desc: String) -> some View {
        Button {
            session.setListenMode(mode); showListenSheet = false
        } label: {
            GlassCard { HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(Theme.textPrimary)
                    Text(desc).font(.footnote).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                if session.listenMode == mode {
                    Circle().fill(Theme.accent).frame(width: 12, height: 12)
                }
            } }
        }
    }
    func sendInput() {
        session.sendText(input); input = ""
    }
    func toggleCamera() {
        if camera.running {
            frameTimer?.invalidate(); frameTimer = nil
            camera.stop()
            session.sendCameraFrame(active: false, imageDataUrl: nil)
            showCameraBar = false
        } else {
            camera.start()
            session.sendCameraFrame(active: true, imageDataUrl: nil)
            showCameraBar = true
            Task {
                try? await Task.sleep(nanoseconds: 2_600_000_000)
                showCameraBar = false
            }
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
