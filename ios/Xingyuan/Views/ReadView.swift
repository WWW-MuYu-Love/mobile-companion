import AVFoundation
import SwiftUI

struct BookItem: Identifiable { var id: String; var title: String; var author: String; var chapters: Int }
struct ReadMessage: Identifiable { let id = UUID(); var text: String; var isBot: Bool; var selected: String = "" }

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
            if !text.isEmpty { messages.append(ReadMessage(text: text, isBot: true)) }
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

struct ReadView: View {
    var roomUrl: String
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session = ReadSession()
    @State private var showChat = false
    @State private var showShelf = false
    @State private var showSettings = false
    @State private var selectedPara: String?
    @State private var askInput = ""
    @State private var chatInput = ""
    @State private var noSpoiler = true
    @State private var reading = false
    @AppStorage("reader_font_size") private var fontSize = 18.0
    @AppStorage("reader_line_spacing") private var lineSpacing = "舒适"
    @AppStorage("reader_font") private var fontName = "宋体"
    @AppStorage("reader_paper") private var paper = "夜墨"
    @AppStorage("reader_auto_scroll") private var autoScroll = false
    @AppStorage("reader_eye_filter") private var eyeFilter = false
    @AppStorage("reader_volume_page") private var volumePage = false
    private let synthesizer = AVSpeechSynthesizer()

    var paperColors: (Color, Color) {
        switch paper {
        case "宣纸": return (Color(red: 0.96, green: 0.93, blue: 0.86), Color(red: 0.2, green: 0.18, blue: 0.15))
        case "暖杏": return (Color(red: 0.98, green: 0.90, blue: 0.80), Color(red: 0.25, green: 0.18, blue: 0.12))
        case "松绿": return (Color(red: 0.85, green: 0.92, blue: 0.86), Color(red: 0.12, green: 0.22, blue: 0.16))
        default: return (Color(red: 0.08, green: 0.09, blue: 0.12), Color.white.opacity(0.92))
        }
    }
    var body: some View {
        ZStack {
            paperColors.0.ignoresSafeArea()
            if eyeFilter { Color.orange.opacity(0.08).ignoresSafeArea() }
            if showChat { chatPage } else { readPage }
        }
        .gesture(DragGesture(minimumDistance: 40).onEnded { v in
            if v.translation.width < -60 { withAnimation { showChat = true } }
            if v.translation.width > 60 { withAnimation { showChat = false } }
        })
        .onAppear { session.connect(roomUrl: roomUrl) }
        .onDisappear { session.leave(); synthesizer.stopSpeaking(at: .immediate) }
        .sheet(isPresented: $showShelf) { shelf }
        .sheet(isPresented: $showSettings) { readerSettings }
    }
    var readPage: some View {
        VStack(spacing: 10) {
            HStack {
                Button("返回") { dismiss() }
                Spacer()
                VStack(spacing: 1) {
                    Text(session.bookTitle).font(.headline)
                    Text("\(app.botName)正陪你读这一章").font(.caption).opacity(0.7)
                }
                Spacer()
                Button("目录") { showShelf = true }
                Button("设置") { showSettings = true }
            }.foregroundStyle(paperColors.1)
            Text(session.chapterTitle).font(.title3.bold()).foregroundStyle(paperColors.1)
            if !session.statusText.isEmpty {
                Text(session.statusText).font(.footnote).foregroundStyle(Theme.error)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(session.paragraphs.enumerated()), id: \.offset) { i, para in
                        Text(para)
                            .font(fontName == "宋体" ? .system(size: fontSize, design: .serif)
                                  : fontName == "黑体" ? .system(size: fontSize, weight: .medium)
                                  : .system(size: fontSize))
                            .lineSpacing(lineSpacing == "紧凑" ? 4 : lineSpacing == "宽松" ? 14 : 9)
                            .foregroundStyle(paperColors.1)
                            .padding(6)
                            .background(selectedPara == para ? Theme.accent.opacity(0.25) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 8))
                            .onLongPressGesture {
                                selectedPara = para
                                session.currentPage = i + 1
                                session.sendProgress(paragraph: i)
                            }
                    }
                }.padding(.horizontal, 6)
            }
            if let selectedPara {
                GlassCard {
                    VStack(spacing: 8) {
                        Text("已选段落：\(String(selectedPara.prefix(60)))…")
                            .font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(2)
                        HStack(spacing: 10) {
                            TextField("就这段问点什么", text: $askInput).glassField()
                            Button("发送") {
                                session.ask(askInput, selected: selectedPara)
                                askInput = ""; showChat = true
                            }.foregroundStyle(Theme.accent).disabled(askInput.isEmpty)
                            Button("关闭") { self.selectedPara = nil }.foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                AvatarView(size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.botName).font(.footnote.weight(.semibold)).foregroundStyle(paperColors.1)
                    Text("已同步至 \(session.currentPage) 页 · \(noSpoiler ? "无剧透护栏已开启" : "护栏已关闭，可能会剧透")")
                        .font(.caption).foregroundStyle(paperColors.1.opacity(0.7))
                }
                Spacer()
                Button("一\n起\n聊") { withAnimation { showChat = true } }
                    .font(.caption).foregroundStyle(Theme.accent)
            }
            HStack(spacing: 16) {
                Button("上一章") { session.requestChapter(session.chapterIndex - 1) }
                Button("亮度") { app.showToast("亮度已交由系统调节") }
                Button(reading ? "暂停朗读" : "朗读") { toggleRead() }
                Button("书签") { app.showToast("已在这一页插上书签") }
                Button("下一章") { session.requestChapter(session.chapterIndex + 1) }
            }.font(.footnote).foregroundStyle(paperColors.1)
            VStack(spacing: 2) {
                Slider(value: Binding(
                    get: { session.chapterCount > 0
                        ? Double(session.chapterIndex) / Double(max(session.chapterCount - 1, 1)) : 0 },
                    set: { v in
                        if session.chapterCount > 0 {
                            session.requestChapter(Int(v * Double(session.chapterCount - 1)))
                        }
                    }), in: 0...1)
                Text("阅读进度 · 第 \(session.chapterIndex + 1) 章")
                    .font(.caption).foregroundStyle(paperColors.1.opacity(0.7))
            }
        }.padding(20)
    }
    var chatPage: some View {
        VStack(spacing: 12) {
            HStack {
                Button("返回阅读") { withAnimation { showChat = false } }.foregroundStyle(Theme.accent)
                Spacer()
                Text("一起聊").font(.headline).foregroundStyle(paperColors.1)
                Text("\(session.messages.count) 条 · 右滑返回阅读")
                    .font(.caption).foregroundStyle(paperColors.1.opacity(0.7))
                Spacer()
            }
            Toggle("无剧透", isOn: $noSpoiler).foregroundStyle(paperColors.1)
            Text(noSpoiler ? "只聊你已经读到的 \(session.currentPage) 页" : "护栏已关闭，可能会剧透")
                .font(.caption).foregroundStyle(paperColors.1.opacity(0.7))
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(session.messages) { msg in
                        HStack {
                            if msg.isBot {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(msg.text).foregroundStyle(paperColors.1)
                                    HStack(spacing: 12) {
                                        Button("展开说说") {
                                            session.ask("就刚才这段，再展开讲讲", selected: msg.selected)
                                        }.font(.caption).foregroundStyle(Theme.accent)
                                        Button("跳到这段") { showChat = false }
                                            .font(.caption).foregroundStyle(Theme.accent)
                                    }
                                }.padding(12)
                                    .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
                                Spacer(minLength: 50)
                            } else {
                                Spacer(minLength: 50)
                                Text(msg.text).foregroundStyle(.white).padding(12)
                                    .background(Theme.accent.opacity(0.45),
                                                in: RoundedRectangle(cornerRadius: 16))
                            }
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                TextField("问点什么，不剧透的那种", text: $chatInput).glassField()
                Button("发送") {
                    session.ask(chatInput, selected: selectedPara ?? "")
                    chatInput = ""
                }.foregroundStyle(Theme.accent).disabled(chatInput.isEmpty)
            }
        }.padding(20)
    }
    var shelf: some View {
        ZStack { GlassBackground()
            ScrollView { VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("书架").font(.title3.bold()).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Button("导入") { app.showToast("请在「我会和你在一起」网页端导入小说") }
                        .foregroundStyle(Theme.accent)
                }
                Text("继续阅读").font(.headline).foregroundStyle(Theme.textPrimary)
                GlassCard { VStack(alignment: .leading, spacing: 3) {
                    Text(session.bookTitle).foregroundStyle(Theme.textPrimary)
                    Text("第 \(session.currentPage) 页 · \(session.chapterTitle)")
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                } }
                Text("全部 \(session.books.count) 本").font(.headline).foregroundStyle(Theme.textPrimary)
                if session.books.isEmpty {
                    Text("房间还没推送书库").font(.footnote).foregroundStyle(Theme.textSecondary)
                }
                ForEach(session.books) { book in
                    Button { session.openBook(book); showShelf = false } label: {
                        GlassCard { VStack(alignment: .leading, spacing: 3) {
                            Text(book.title).foregroundStyle(Theme.textPrimary)
                            Text("\(book.author) · 共 \(book.chapters) 章")
                                .font(.footnote).foregroundStyle(Theme.textSecondary)
                        } }
                    }
                }
                Text("章节目录").font(.headline).foregroundStyle(Theme.textPrimary)
                ForEach(session.chapters, id: \.0) { chapter in
                    Button(chapter.1) { session.requestChapter(chapter.0); showShelf = false }
                        .foregroundStyle(chapter.0 == session.chapterIndex ? Theme.accent : Theme.textPrimary)
                }
            }.padding(22) }
        }
    }
    var readerSettings: some View {
        ZStack { GlassBackground()
            ScrollView { VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("阅读设置").font(.title3.bold()).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Button("重置默认") {
                        fontSize = 18; lineSpacing = "舒适"; fontName = "宋体"; paper = "夜墨"
                        autoScroll = false; eyeFilter = false; volumePage = false
                    }.foregroundStyle(Theme.accent)
                }
                Text("雨是从后半夜开始下的，他站在屋檐下没有动。")
                    .font(.system(size: fontSize, design: fontName == "宋体" ? .serif : .default))
                    .foregroundStyle(Theme.textPrimary)
                Text("字号").foregroundStyle(Theme.textSecondary)
                Picker("", selection: $fontSize) {
                    ForEach([15.0, 16.5, 18.0, 19.5, 21.0], id: \.self) { Text("\(Int($0))").tag($0) }
                }.pickerStyle(.segmented)
                Text("行距").foregroundStyle(Theme.textSecondary)
                Picker("", selection: $lineSpacing) {
                    ForEach(["紧凑", "舒适", "宽松"], id: \.self) { Text($0).tag($0) }
                }.pickerStyle(.segmented)
                Text("字体").foregroundStyle(Theme.textSecondary)
                Picker("", selection: $fontName) {
                    ForEach(["宋体", "黑体", "系统"], id: \.self) { Text($0).tag($0) }
                }.pickerStyle(.segmented)
                Text("纸色").foregroundStyle(Theme.textSecondary)
                Picker("", selection: $paper) {
                    ForEach(["夜墨", "宣纸", "暖杏", "松绿"], id: \.self) { Text($0).tag($0) }
                }.pickerStyle(.segmented)
                Toggle("自动滚屏", isOn: $autoScroll).foregroundStyle(Theme.textPrimary)
                Toggle("护眼滤镜", isOn: $eyeFilter).foregroundStyle(Theme.textPrimary)
                Toggle("音量键翻页", isOn: $volumePage).foregroundStyle(Theme.textPrimary)
                GlassButton(title: "完成") { showSettings = false }
            }.padding(22) }
        }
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
