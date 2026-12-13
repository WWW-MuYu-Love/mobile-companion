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
            // 安卓 pageScaffold：左右 22、上 24、下 132
            VStack(spacing: 0) {
                PageHeader(title: "一起", subtitle: "视频通话与共同观看")
                Text(app.roomText).font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 12)
                // 三种共处模式各配主题色，与游戏卡牌的配色语言一致（安卓 accentTint）
                card("call", "video.fill", "视频通话", "内置通话页 · 摄像头和麦克风按需授权",
                     tint: Theme.accentStrong)
                card("watch", "play.rectangle.fill", "一起看", "原生播放器 · 链接解析、进度同步与断线恢复",
                     tint: Theme.rgb(120, 170, 224)).padding(.top, 12)
                card("novel", "book.fill", "一起读", "小说阅读器 · 左滑一起聊 · 无剧透护栏",
                     tint: Theme.rgb(158, 122, 196)).padding(.top, 12)
                card("work", "briefcase.fill", "工作协同", "和 Bot 共处一室专注做事",
                     tint: Theme.rgb(214, 158, 106)).padding(.top, 12)
                Text("同一时间保持一个房间 · 关闭页面即离开")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary.opacity(190.0 / 255))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 14)
            }
            .padding(.horizontal, 22).padding(.top, 24).padding(.bottom, 132)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .fullScreenCover(item: $room) { p in RoomHostView(presentation: p) }
    }
    func card(_ mode: String, _ icon: String, _ title: String, _ desc: String,
              tint: Color) -> some View {
        ActionCard(icon: icon, title: title, subtitle: desc, accentTint: tint,
                   enabled: app.capabilities[mode] == true || !app.paired) {
            Task { if let url = await app.createRoom(mode: mode) {
                room = RoomPresentation(url: url, mode: mode) } }
        }
    }
}
