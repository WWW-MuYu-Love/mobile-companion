import SwiftUI

struct RoomPresentation: Identifiable {
    let id = UUID()
    var url: String
    var mode: String
}

struct TogetherView: View {
    @EnvironmentObject var app: AppState
    @State private var room: RoomPresentation?
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                PageHeader(title: "一起", subtitle: "视频通话与共同观看")
                Text(app.roomText).font(.footnote).foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                card("call", "video.fill", "视频通话", "内置通话页 · 摄像头和麦克风按需授权")
                card("watch", "play.rectangle.fill", "一起看", "原生播放器 · 链接解析、进度同步与断线恢复")
                card("novel", "book.fill", "一起读", "小说阅读器 · 左滑一起聊 · 无剧透护栏")
                card("work", "briefcase.fill", "工作协同", "和 Bot 共处一室专注做事")
                Text("同一时间保持一个房间 · 关闭页面即离开")
                    .font(.footnote).foregroundStyle(Theme.textSecondary)
            }.padding(22)
        }
        .fullScreenCover(item: $room) { p in RoomHostView(presentation: p) }
    }
    func card(_ mode: String, _ icon: String, _ title: String, _ desc: String) -> some View {
        ActionCard(icon: icon, title: title, subtitle: desc,
                   enabled: app.capabilities[mode] == true || !app.paired) {
            Task { if let url = await app.createRoom(mode: mode) {
                room = RoomPresentation(url: url, mode: mode) } }
        }
    }
}
