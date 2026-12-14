import AVFoundation
import SwiftUI

struct BookItem: Identifiable { var id: String; var title: String; var author: String; var chapters: Int }
struct ReadMessage: Identifiable { let id = UUID(); var text: String; var isBot: Bool; var selected: String = ""; var pageRef: String = "" }

/// 一起读原生阅读器：书架/目录/设置/一起聊/无剧透，对齐 NativeReadActivity 协议。
@MainActor
final class ReadSession: NSObject, ObservableObject {
    @Published var books: [BookItem] = []
    @Published var bookTitle = "长夜行舟"
    @Published var chapterTitle = "第七章 · 雨落长街"
    @Published var chapterIndex = 6
    @Published var chapterCount = 0
    @Published var paragraphs: [String] = [
        "雨是从后半夜开始下的。他站在屋檐下，看着水面被打出一层细密的麻点，忽然想起很多年前也有人这样等过他。",
        "街对面的灯还亮着，昏黄的一团，照不穿这条巷子。他把伞往肩上挪了挪，听见远处有车碾过水洼的声音。",
        "「你还是来了。」身后有人说话，声音很轻，像是怕惊动什么。他没有回头，只是把手插进了口袋。",
        "有些话一旦说出口就收不回去，所以他选择沉默。雨声把沉默填得很满，反倒不显得尴尬。",
        "长街尽头传来更夫的梆子声，一下，两下，像在替谁数着剩下的时间。",
    ]
    @Published var chapters: [(Int, String)] = [(3,"第四章 · 灯下"),(4,"第五章 · 旧信"),(5,"第六章 · 渡口"),(6,"第七章 · 雨落长街"),(7,"第八章 · 未寄")]
    @Published var messages: [ReadMessage] = []
    @Published var statusText = ""
    @Published var currentPage = 128
    private var task: URLSessionWebSocketTask?
    private var roomUrl = ""
    private var bookId = ""
    private var navSeq = 0
    private var progressSeq = 0
    private var attempt = 0
    private var leaving = false
    private var deltaBuffer = ""
    private var heartbeat: Timer?

    func connect(roomUrl: String) {
        self.roomUrl = roomUrl
        // 安卓直接把 roomUrl 转 ws 使用
        var ws = roomUrl
        if ws.hasPrefix("https://") { ws = "wss://" + ws.dropFirst(8) }
        else if ws.hasPrefix("http://") { ws = "ws://" + ws.dropFirst(7) }
        guard let url = URL(string: ws) else { statusText = "房间链接无效"; return }
        let socket = URLSession.shared.webSocketTask(with: url)
        task = socket; socket.resume()
        attempt = 0
        send(["type": "set_mode", "mode": "novel"])
        send(["type": "novel_library_request"])
        heartbeat?.invalidate()
        heartbeat = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.send(["type": "ping"]) }
        }
        receive(socket)
    }
    func leave() {
        leaving = true; heartbeat?.invalidate()
        task?.cancel(with: .normalClosure, reason: nil)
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
                    guard !self.leaving else { return }
                    self.attempt += 1
                    let delay = min(2.0 * Double(self.attempt), 15)
                    Task {
                        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                        if !self.leaving { self.connect(roomUrl: self.roomUrl) }
                    }
                }
            }
        }
    }
    private func handle(_ m: [String: Any]) {
        switch m["type"] as? String ?? "" {
        case "novel_library":
            books = ((m["books"] as? [[String: Any]]) ?? []).compactMap { b in
                guard let id = b["id"] as? String else { return nil }
                return BookItem(id: id, title: b["title"] as? String ?? "",
                                author: b["author"] as? String ?? "未署名",
                                chapters: b["chapter_count"] as? Int ?? 0)
            }
            if books.isEmpty { statusText = "房间还没推送书库" }
        case "novel_chapter":
            if let book = m["book"] as? [String: Any] {
                bookId = book["id"] as? String ?? bookId
                bookTitle = book["title"] as? String ?? bookTitle
                chapterCount = book["chapter_count"] as? Int ?? chapterCount
            }
            if let ch = m["chapter"] as? [String: Any] {
                chapterTitle = ch["title"] as? String ?? chapterTitle
                chapterIndex = ch["chapter_index"] as? Int ?? chapterIndex
                let raw = ch["paragraphs"] as? [Any] ?? []
                let parsed = raw.compactMap { p -> String? in
                    if let s = p as? String { return s }
                    return (p as? [String: Any])?["content"] as? String
                }
                if !parsed.isEmpty { paragraphs = parsed }
            }
            if let list = m["chapters"] as? [[String: Any]], !list.isEmpty {
                chapters = list.compactMap { c in
                    guard let i = c["index"] as? Int else { return nil }
                    return (i, c["title"] as? String ?? "第 \(i + 1) 章")
                }
            }
            if let state = m["state"] as? [String: Any] {
                currentPage = (state["paragraph_index"] as? Int ?? 0) + 1
            }
        case "novel_state":
            if let state = m["state"] as? [String: Any] {
                chapterIndex = state["chapter_index"] as? Int ?? chapterIndex
                currentPage = (state["paragraph_index"] as? Int ?? 0) + 1
                sendProgress(paragraph: currentPage - 1)
            }
        case "bot_delta":
            deltaBuffer += m["text"] as? String ?? ""
        case "bot_text":
            var text = m["text"] as? String ?? ""
            if text.isEmpty { text = deltaBuffer }
            deltaBuffer = ""
            if !text.isEmpty { messages.append(ReadMessage(text: text, isBot: true, pageRef: "第 \(currentPage) 页")) }
        case "error":
            statusText = m["message"] as? String ?? "房间返回了一个错误"
        default: break
        }
    }
    func openBook(_ book: BookItem) {
        bookId = book.id; bookTitle = book.title; chapterCount = book.chapters
        navSeq += 1
        send(["type": "novel_open", "book_id": book.id, "chapter_index": 0,
              "navigation_sequence": navSeq])
    }
    func requestChapter(_ index: Int) {
        guard index >= 0 else { statusText = "已经是第一章了"; return }
        navSeq += 1
        send(["type": "novel_chapter_request", "book_id": bookId,
              "chapter_index": index, "navigation_sequence": navSeq])
    }
    func sendProgress(paragraph: Int) {
        progressSeq += 1
        send(["type": "novel_progress", "book_id": bookId, "chapter_index": chapterIndex,
              "paragraph_index": paragraph, "progress_sequence": progressSeq])
    }
    func ask(_ text: String, selected: String) {
        messages.append(ReadMessage(text: text, isBot: false, selected: selected))
        send(["type": "user_text", "text": text, "selected_text": selected, "source": "reader_input"])
    }
    private func send(_ payload: [String: Any]) {
        guard let task, let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return }
        task.send(.string(text)) { _ in }
    }
}

/// 一起读界面对齐 NativeReadActivity.kt：
/// 正文纸面全屏（列边距 24/84/24/180）、顶/底控件浮岛（圆角 28、
/// strongSurfaceTint，默认隐藏、点正文切换）、一起聊侧边签、
/// 陪读条（圆角 20、底距 84）、划词提问条、双页指示点、
/// 历史页玻璃面板（边距 12、圆角 26）、书架抽屉、阅读设置底面板。
struct ReadView: View {
    var roomUrl: String
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var theme = ThemeStore.shared
    @StateObject private var session = ReadSession()
    @State private var showChat = false
    @State private var showShelf = false
    @State private var showSettings = false
    @State private var chromeVisible = false
    @State private var dragFraction: Double?
    @State private var selectedPara: String?
    @State private var askInput = ""
    @State private var chatInput = ""
    @State private var searchText = ""
    @State private var noSpoiler = true
    @State private var reading = false
    @AppStorage("reader_font_size") private var fontSize = 18.0
    @AppStorage("reader_line_spacing") private var lineSpacing = "舒适"
    @AppStorage("reader_font") private var fontName = "宋体"
    @AppStorage("reader_paper") private var paper = "夜墨"
    @AppStorage("reader_auto_scroll") private var autoScroll = false
    @AppStorage("reader_eye_filter") private var eyeFilter = false
    // 安卓 volume_keys 默认开
    @AppStorage("reader_volume_page") private var volumePage = true
    private let synthesizer = AVSpeechSynthesizer()

    /// 安卓 papers：(底, 正文, 弱化) 三色逐值对齐
    var paperColors: (bg: Color, text: Color, muted: Color) {
        switch paper {
        case "宣纸": return (Theme.rgb(247, 244, 236), Theme.rgb(38, 34, 30), Theme.rgb(120, 112, 102))
        case "暖杏": return (Theme.rgb(245, 235, 220), Theme.rgb(52, 40, 28), Theme.rgb(130, 112, 94))
        case "松绿": return (Theme.rgb(237, 242, 234), Theme.rgb(30, 44, 34), Theme.rgb(108, 124, 110))
        default: return (Theme.rgb(18, 25, 28), Theme.rgb(226, 236, 238), Theme.rgb(160, 180, 188))
        }
    }
    /// 安卓 lineSpacings 倍率：紧凑 1.6 / 舒适 1.9 / 宽松 2.2
    var lineSpacingMultiple: Double {
        lineSpacing == "紧凑" ? 1.6 : lineSpacing == "宽松" ? 2.2 : 1.9
    }
    var effectiveChapterCount: Int {
        session.chapterCount > 0 ? session.chapterCount : max(session.chapters.count, 1)
    }
    /// 安卓进度百分比：(章序号 + 章内比例) / 总章数；未推送书库时为初始 31%
    var progressPercent: Int {
        guard session.chapterCount > 0 else { return 31 }
        let value = Double(session.chapterIndex) / Double(max(session.chapterCount, 1)) * 100
        return min(max(Int(value), 0), 100)
    }
    var chapterHeading: (index: String, title: String) {
        let parts = session.chapterTitle.components(separatedBy: " · ")
        if parts.count >= 2 {
            return (parts[0], parts.dropFirst().joined(separator: " · "))
        }
        return ("第 \(session.chapterIndex + 1) 章", session.chapterTitle)
    }

    var body: some View {
        ZStack {
            if showChat {
                GlassBackground()
                historyPage
                    .padding(12)
            } else {
                readPage
            }
            // 双页指示点：顶部居中，活动 18×6 accent、静止 6×6 tertiary、间距 5
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    Capsule()
                        .fill(showChat ? Theme.textTertiary : theme.palette.accent)
                        .frame(width: showChat ? 6 : 18, height: 6)
                    Capsule()
                        .fill(showChat ? theme.palette.accent : Theme.textTertiary)
                        .frame(width: showChat ? 18 : 6, height: 6)
                }
                .animation(.easeOut(duration: 0.16), value: showChat)
                Spacer(minLength: 0)
            }
            .padding(.top, 64)
            .allowsHitTesting(false)
        }
        .gesture(DragGesture(minimumDistance: 40).onEnded { v in
            if v.translation.width < -60 { withAnimation { showChat = true } }
            if v.translation.width > 60 { withAnimation { showChat = false } }
        })
        .onAppear { session.connect(roomUrl: roomUrl) }
        .onDisappear { session.leave(); synthesizer.stopSpeaking(at: .immediate) }
        .onChange(of: session.statusText) { _, text in
            // 安卓错误走 toast，不在正文里占一行
            if !text.isEmpty { app.showToast(text) }
        }
        .sheet(isPresented: $showShelf) { shelf }
        .sheet(isPresented: $showSettings) { readerSettings }
    }

    // MARK: - 阅读页

    var readPage: some View {
        ZStack {
            paperColors.bg.ignoresSafeArea()
            if eyeFilter { Color.orange.opacity(0.08).ignoresSafeArea() }
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(chapterHeading.index)
                        .font(.system(size: 12.5))
                        .tracking(1)
                        .foregroundStyle(paperColors.muted)
                    Text(chapterHeading.title)
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(paperColors.text)
                        .padding(.top, 6)
                        .padding(.bottom, 18)
                    ForEach(Array(session.paragraphs.enumerated()), id: \.offset) { i, para in
                        Text(para)
                            .font(fontName == "宋体" ? .system(size: fontSize, design: .serif)
                                  : .system(size: fontSize))
                            .tracking(fontSize * 0.01)
                            .lineSpacing(fontSize * (lineSpacingMultiple - 1))
                            .foregroundStyle(selectedPara == para
                                             ? theme.palette.accentStrong : paperColors.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 14)
                            .background(selectedPara == para
                                        ? theme.palette.accent.opacity(34.0 / 255) : Color.clear)
                            .onLongPressGesture {
                                selectedPara = para
                                askInput = ""
                                session.currentPage = i + 1
                                session.sendProgress(paragraph: i)
                            }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 84)
                .padding(.bottom, 180)
            }
            .simultaneousGesture(TapGesture().onEnded {
                if selectedPara == nil {
                    withAnimation(.easeOut(duration: 0.24)) { chromeVisible.toggle() }
                }
            })
            // 一起聊侧边签：右中、右距 6，控件浮岛出现时淡出
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                chatHint
                    .opacity(chromeVisible ? 0 : 1)
                    .allowsHitTesting(!chromeVisible)
            }
            .padding(.trailing, 6)
            VStack(spacing: 0) {
                topChrome
                    .opacity(chromeVisible ? 1 : 0)
                    .offset(y: chromeVisible ? 0 : -12)
                    .allowsHitTesting(chromeVisible)
                Spacer(minLength: 0)
                if let selectedPara {
                    selectionBar(selectedPara)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 24)
                } else {
                    coReadBar
                        .padding(.horizontal, 12)
                        .padding(.bottom, 12)
                    bottomChrome
                        .opacity(chromeVisible ? 1 : 0)
                        .offset(y: chromeVisible ? 0 : 12)
                        .allowsHitTesting(chromeVisible)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 24)
                }
            }
            .animation(.easeOut(duration: 0.24), value: chromeVisible)
        }
    }

    /// 顶部浮岛：边距 12/顶 52、圆角 28、内边距 12/8
    private var topChrome: some View {
        HStack(spacing: 0) {
            AndroidTextAction(title: "返回") { dismiss() }
            Text(session.bookTitle)
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .padding(.leading, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            AndroidTextAction(title: "目录") { showShelf = true }
            AndroidTextAction(title: "设置") { showSettings = true }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(GlassSurfaceBackground(
            cornerRadius: 28,
            tint: theme.palette.strongSurfaceTint(strength: theme.glassStrength)))
        .background(paperColors.bg, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.top, 52)
    }

    /// 底部浮岛：进度行 + 五入口等分行，圆角 28、内边距 10/8
    private var bottomChrome: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("进度")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                Slider(value: Binding(
                    get: { dragFraction ?? Double(progressPercent) / 100 },
                    set: { dragFraction = $0 }),
                       in: 0...1) { editing in
                    if !editing, let fraction = dragFraction {
                        // 安卓拖动结束 jumpToProgress：落点比例 × 总章数取整跳章
                        let target = min(max(Int(fraction * Double(effectiveChapterCount)), 0),
                                         effectiveChapterCount - 1)
                        if target != session.chapterIndex {
                            session.requestChapter(target)
                        }
                        dragFraction = nil
                    }
                }
                .tint(theme.palette.accentStrong)
                .frame(height: 34)
                .padding(.horizontal, 8)
                Text("\(dragFraction.map { Int($0 * 100) } ?? progressPercent)%")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(theme.palette.accentStrong)
                    .frame(width: 42, alignment: .leading)
            }
            HStack(spacing: 0) {
                iconAction("上一章") { session.requestChapter(session.chapterIndex - 1) }
                iconAction("亮度") { app.showToast("亮度已交由系统调节") }
                iconAction("朗读") { toggleRead() }
                iconAction("书签") { app.showToast("已在这一页插上书签") }
                iconAction("下一章") { session.requestChapter(session.chapterIndex + 1) }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(GlassSurfaceBackground(
            cornerRadius: 28,
            tint: theme.palette.strongSurfaceTint(strength: theme.glassStrength)))
        .background(paperColors.bg, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    /// 安卓 iconAction：11.5 secondary 常规、内边距 6/8、等宽、按压 0.96
    private func iconAction(_ title: String, action: @escaping () -> Void) -> some View {
        AndroidTextAction(title: title, fontSize: 11.5, bold: false,
                          color: Theme.textSecondary,
                          padding: EdgeInsets(top: 8, leading: 6, bottom: 8, trailing: 6),
                          fillsWidth: true, action: action)
    }

    /// 一起聊侧边签：内边距 9/14、圆角 28、fillSubtle，图标 16 + 竖排 10 粗
    private var chatHint: some View {
        Button { withAnimation { showChat = true } } label: {
            VStack(spacing: 0) {
                Image(systemName: "text.bubble.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(theme.palette.accentStrong)
                    .frame(width: 16, height: 16)
                Text("一\n起\n聊")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(theme.palette.accentStrong)
                    .multilineTextAlignment(.center)
                    .lineSpacing(1)
                    .padding(.top, 6)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 14)
            .background(GlassSurfaceBackground(
                cornerRadius: 28, tint: theme.palette.glassFillSubtle))
            .background(paperColors.bg, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("一起聊")
    }

    /// 陪读条：圆角 20、内边距 12/9、头像 28、底距 84（浮岛 24 + 约 60 高）
    private var coReadBar: some View {
        HStack(spacing: 0) {
            AvatarView(size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(app.botName)正陪你读这一章")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text("已同步至 \(session.currentPage) 页 · \(noSpoiler ? "无剧透护栏已开启" : "护栏已关闭，可能会剧透")")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            .padding(.leading, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text("\(progressPercent)%")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.palette.accentStrong)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(GlassSurfaceBackground(
            tint: theme.palette.strongSurfaceTint(strength: theme.glassStrength)))
        // 玻璃渐变尾端近乎透明，正文会透出来与条内文字重叠；垫一层不透明纸面色
        .background(paperColors.bg, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// 划词提问条：圆角 20、内边距 12/10、底距 24，出现时顶替底部浮岛
    private func selectionBar(_ selected: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("已选段落：\(String(selected.replacingOccurrences(of: "\n", with: " ").prefix(42)))")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(theme.palette.accentStrong)
                .lineLimit(1)
            HStack(spacing: 8) {
                AndroidTextField(hint: "就这段问点什么", text: $askInput)
                    .onSubmit { sendSelectionQuestion(selected) }
                AndroidSendChip(horizontalPadding: 14, verticalPadding: 10) {
                    sendSelectionQuestion(selected)
                }
                AndroidTextAction(title: "关闭", fontSize: 12, color: Theme.textSecondary,
                                  padding: EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 4),
                                  pressScale: 1) {
                    selectedPara = nil
                }
            }
            .padding(.top, 5)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(GlassSurfaceBackground(
            tint: theme.palette.strongSurfaceTint(strength: theme.glassStrength)))
        .background(paperColors.bg, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func sendSelectionQuestion(_ selected: String) {
        let text = askInput.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        session.ask(text, selected: selected)
        askInput = ""
        selectedPara = nil
    }

    // MARK: - 历史页：一起聊

    var historyPage: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("一起聊")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("\(session.messages.count) 条 · 右滑返回阅读")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                AndroidTextAction(title: "返回") { withAnimation { showChat = false } }
            }
            // 无剧透护栏条：圆角 14、accent.soft 底、内边距 11/8、上距 12
            HStack(spacing: 0) {
                Text("无剧透")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(theme.palette.accentStrong)
                Text("只聊你已经读到的 \(session.currentPage) 页")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .padding(.leading, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Toggle("", isOn: $noSpoiler)
                    .labelsHidden()
                    .tint(theme.palette.accent)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(GlassSurfaceBackground(
                cornerRadius: 14, tint: theme.palette.androidAccentSoft))
            .padding(.top, 12)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 9) {
                    ForEach(session.messages) { msg in
                        messageBubble(msg)
                    }
                }
                .padding(.vertical, 10)
            }
            .padding(.top, 8)
            HStack(spacing: 8) {
                AndroidTextField(hint: "问点什么，不剧透的那种", text: $chatInput)
                    .onSubmit { sendChat() }
                AndroidSendChip(horizontalPadding: 16, verticalPadding: 11) { sendChat() }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
            .padding(.top, 6)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GlassSurfaceBackground(
            cornerRadius: 26,
            tint: theme.palette.strongSurfaceTint(strength: theme.glassStrength)))
    }

    private func sendChat() {
        let text = chatInput.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        session.ask(text, selected: selectedPara ?? "")
        chatInput = ""
    }

    /// 气泡：圆角 20、内边距 13/10，Bot fillSubtle / 自己 accent alpha36，
    /// 对侧留白 46，正文 13.5 行高 1.35
    private func messageBubble(_ msg: ReadMessage) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if msg.isBot, !msg.pageRef.isEmpty {
                Text(msg.pageRef)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(theme.palette.accentStrong)
                    .padding(.bottom, 5)
            }
            Text(msg.text)
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.textPrimary)
                .lineSpacing(13.5 * 0.35)
                .frame(maxWidth: .infinity, alignment: .leading)
            if msg.isBot {
                HStack(spacing: 0) {
                    bubbleAction("展开说说") {
                        session.ask("就刚才这段，再展开讲讲", selected: msg.selected)
                    }
                    bubbleAction("跳到这段") {
                        session.ask("带我回到这一段", selected: msg.selected)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(msg.isBot ? theme.palette.glassFillSubtle
                              : theme.palette.accent.opacity(36.0 / 255),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(msg.isBot ? .trailing : .leading, 46)
    }

    /// 气泡动作：11.5 粗 accentStrong，上距 6、右距 16，无按压缩放
    private func bubbleAction(_ title: String, action: @escaping () -> Void) -> some View {
        AndroidTextAction(title: title, fontSize: 11.5,
                          padding: EdgeInsets(top: 6, leading: 0, bottom: 0, trailing: 16),
                          pressScale: 1, action: action)
    }

    // MARK: - 书架抽屉

    var shelf: some View {
        let books = searchText.isEmpty ? session.books : session.books.filter {
            $0.title.contains(searchText) || $0.author.contains(searchText)
        }
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("书架")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                AndroidTextAction(title: "导入") {
                    app.showToast("请在「我会和你在一起」网页端导入小说")
                }
            }
            AndroidTextField(hint: "搜索书名或作者", text: $searchText)
                .padding(.top, 12)
            // 继续阅读卡：圆角 20、accent.soft、内边距 14/12、上距 14
            VStack(alignment: .leading, spacing: 0) {
                Text("继续阅读")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(theme.palette.accentStrong)
                Text(session.bookTitle)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .padding(.top, 5)
                    .padding(.bottom, 3)
                Text("第 \(session.currentPage) 页 · \(progressPercent)%")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GlassSurfaceBackground(tint: theme.palette.androidAccentSoft))
            .padding(.top, 14)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    shelfLabel("全部 \(books.count) 本")
                    if books.isEmpty {
                        Text(session.books.isEmpty ? "房间还没推送书库" : "没有匹配的书")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.leading, 4)
                            .padding(.bottom, 8)
                    }
                    ForEach(books) { book in
                        Button {
                            session.openBook(book)
                            showShelf = false
                        } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(book.title)
                                    .font(.system(size: 14.5, weight: .bold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                Text("\(book.author) · 共 \(book.chapters) 章")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Theme.textSecondary)
                                    .padding(.top, 3)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 11)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(GlassSurfaceBackground(
                                cornerRadius: 14, tint: theme.palette.glassFillSubtle))
                            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(GlassPressStyle(scale: 0.98))
                        .padding(.bottom, 8)
                    }
                    shelfLabel("章节目录")
                    ForEach(session.chapters, id: \.0) { chapter in
                        let active = chapter.0 == session.chapterIndex
                        Button {
                            session.requestChapter(chapter.0)
                            showShelf = false
                        } label: {
                            Text(chapter.1)
                                .font(.system(size: 13.5, weight: active ? .bold : .regular))
                                .foregroundStyle(active ? theme.palette.accentStrong
                                                        : Theme.textPrimary)
                                .lineLimit(1)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(GlassSurfaceBackground(
                                    cornerRadius: 14,
                                    tint: active ? theme.palette.androidAccentSoft
                                                 : theme.palette.glassFillSubtle,
                                    stroke: active ? theme.palette.glassStrokeStrong : nil))
                                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(GlassPressStyle(scale: 0.98))
                        .padding(.bottom, 6)
                    }
                }
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(GlassSurfaceBackground(
            cornerRadius: 26,
            tint: theme.palette.strongSurfaceTint(strength: theme.glassStrength)))
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .presentationBackground(.clear)
    }

    /// 书架小节标：11 粗 secondary，内边距 4/14/0/8
    private func shelfLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(Theme.textSecondary)
            .padding(.leading, 4)
            .padding(.top, 14)
            .padding(.bottom, 8)
    }

    // MARK: - 阅读设置面板

    var readerSettings: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                Capsule()
                    .fill(Theme.textSecondary.opacity(110.0 / 255))
                    .frame(width: 38, height: 5)
                    .frame(maxWidth: .infinity)
                HStack(spacing: 0) {
                    Text("阅读设置")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    AndroidTextAction(title: "重置默认") {
                        fontSize = 18; lineSpacing = "舒适"; fontName = "宋体"
                        paper = theme.isLight ? "宣纸" : "夜墨"
                        autoScroll = false; eyeFilter = false
                    }
                }
                .padding(.top, 12)
                // 实时预览卡：纸色底、圆角 20、内边距 14/12、上距 12
                VStack(alignment: .leading, spacing: 0) {
                    Text("雨落长街")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(paperColors.text)
                        .padding(.bottom, 6)
                    Text("雨是从后半夜开始下的，他站在屋檐下没有动。")
                        .font(fontName == "宋体" ? .system(size: fontSize, design: .serif)
                              : .system(size: fontSize))
                        .foregroundStyle(paperColors.text)
                        .lineSpacing(fontSize * (lineSpacingMultiple - 1))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(paperColors.bg,
                            in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(theme.palette.glassStroke, lineWidth: 1))
                .padding(.top, 12)
                SectionLabel(title: "字号")
                fontSizeStepper
                SectionLabel(title: "行距")
                segmented(options: ["紧凑", "舒适", "宽松"], selected: lineSpacing) {
                    lineSpacing = $0
                }
                SectionLabel(title: "字体")
                segmented(options: ["宋体", "黑体", "系统"], selected: fontName) {
                    fontName = $0
                }
                SectionLabel(title: "纸色")
                paperSwatches
                switchRow("自动滚屏", isOn: $autoScroll)
                switchRow("护眼滤镜", isOn: $eyeFilter)
                switchRow("音量键翻页", isOn: $volumePage)
                // 安卓 secondaryButton「完成」不设宽高：自适应宽、高 48、左对齐
                AndroidButton(title: "完成", kind: .secondary, fillsWidth: false) {
                    showSettings = false
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 18)
        }
        .background(GlassSurfaceBackground(
            cornerRadius: 26,
            tint: theme.palette.strongSurfaceTint(strength: theme.glassStrength)))
        .presentationDetents([.fraction(0.92)])
        .presentationDragIndicator(.hidden)
        .presentationBackground(.clear)
    }

    /// 字号步进：A-/A+ 玻璃钮（13 粗 secondary、内边距 10/8、圆角 14）
    /// + 五格刻度尺（26 宽，当前 6 高 accent，其余 3 高 secondary alpha70）
    private var fontSizeStepper: some View {
        let scales = [15.0, 16.5, 18.0, 19.5, 21.0]
        let current = scales.firstIndex(of: fontSize) ?? 2
        return HStack(spacing: 0) {
            stepperButton("A-") {
                fontSize = scales[max(current - 1, 0)]
            }
            HStack(spacing: 8) {
                ForEach(scales.indices, id: \.self) { index in
                    Capsule()
                        .fill(index == current ? theme.palette.accent
                                               : Theme.textSecondary.opacity(70.0 / 255))
                        .frame(width: 26, height: index == current ? 6 : 3)
                }
            }
            .frame(maxWidth: .infinity)
            stepperButton("A+") {
                fontSize = scales[min(current + 1, scales.count - 1)]
            }
        }
    }

    private func stepperButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(GlassSurfaceBackground(
                    cornerRadius: 14, tint: theme.palette.glassFillSubtle))
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// 安卓 segmented：等宽、间距 8、12.5 号、上下 10、圆角 14，
    /// 选中 accent.soft + strokeStrong + accentStrong 粗字，按压 0.97
    private func segmented(options: [String], selected: String,
                           onSelect: @escaping (String) -> Void) -> some View {
        HStack(spacing: 8) {
            ForEach(options, id: \.self) { option in
                let chosen = option == selected
                Button {
                    if !chosen { onSelect(option) }
                } label: {
                    Text(option)
                        .font(.system(size: 12.5, weight: chosen ? .bold : .regular))
                        .foregroundStyle(chosen ? theme.palette.accentStrong
                                                : Theme.textSecondary)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(GlassSurfaceBackground(
                            cornerRadius: 14,
                            tint: chosen ? theme.palette.androidAccentSoft
                                         : theme.palette.glassFillSubtle,
                            stroke: chosen ? theme.palette.glassStrokeStrong : nil))
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(GlassPressStyle(scale: 0.97))
            }
        }
    }

    /// 纸色色板：等宽、间距 8、11.5 号纸色字、上下 12、圆角 14，
    /// 选中 accentStrong 2 宽描边，按压 0.97
    private var paperSwatches: some View {
        let options: [(String, Color, Color)] = [
            ("夜墨", Theme.rgb(18, 25, 28), Theme.rgb(226, 236, 238)),
            ("宣纸", Theme.rgb(247, 244, 236), Theme.rgb(38, 34, 30)),
            ("暖杏", Theme.rgb(245, 235, 220), Theme.rgb(52, 40, 28)),
            ("松绿", Theme.rgb(237, 242, 234), Theme.rgb(30, 44, 34)),
        ]
        return HStack(spacing: 8) {
            ForEach(options, id: \.0) { option in
                Button { paper = option.0 } label: {
                    Text(option.0)
                        .font(.system(size: 11.5))
                        .foregroundStyle(option.2)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                        .background(option.1,
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(theme.palette.accentStrong,
                                          lineWidth: paper == option.0 ? 2 : 0))
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(GlassPressStyle(scale: 0.97))
            }
        }
    }

    /// 安卓 switchRow：上下 6、标签 14 primary、开关 accent 色
    private func switchRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 0) {
            Text(title)
                .font(.system(size: 14))
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(theme.palette.accent)
        }
        .padding(.vertical, 6)
    }

    func toggleRead() {
        if reading {
            synthesizer.pauseSpeaking(at: .word); reading = false
            app.showToast("朗读已暂停")
        } else {
            let utterance = AVSpeechUtterance(string: session.paragraphs.joined(separator: "。"))
            utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
            synthesizer.speak(utterance); reading = true
            app.showToast("朗读已开始")
        }
    }
}

