import SwiftUI

struct RoomPresentation: Identifiable {
    let id = UUID()
    var url: String
    var mode: String
}

struct TogetherView: View {
    @EnvironmentObject var app: AppState
    @State private var creating: String?
    @State private var room: RoomPresentation?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                PageHeader(title: "一起", subtitle: "创建一次性共同房间")
                if !app.roomReady && !app.roomBlocker.isEmpty {
                    GlassCard {
                        Text(app.roomBlocker)
                            .foregroundStyle(Theme.error).font(.subheadline)
                    }
                }
                modeCard(mode: "call", title: "视频通话", icon: "video.fill",
                         desc: "原生通话页：按住说话、字幕与语音回复")
                modeCard(mode: "watch", title: "一起看", icon: "play.rectangle.fill",
                         desc: "在房间网页里一起看视频")
                modeCard(mode: "novel", title: "一起读", icon: "book.fill",
                         desc: "在房间网页里一起读")
                modeCard(mode: "work", title: "工作协同", icon: "briefcase.fill",
                         desc: "在房间网页里协同")
            }
            .padding(20)
        }
        .fullScreenCover(item: $room) { presentation in
            if presentation.mode == "call" {
                CallView(roomUrl: presentation.url)
            } else {
                WebRoomView(urlString: presentation.url, title: modeLabel(presentation.mode))
            }
        }
    }

    private func modeLabel(_ mode: String) -> String {
        ["call": "视频通话", "watch": "一起看", "novel": "一起读", "work": "工作协同"][mode] ?? mode
    }

    private func modeCard(mode: String, title: String, icon: String, desc: String) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: icon).foregroundStyle(Theme.accent)
                    Text(title).font(.headline).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    if creating == mode { ProgressView().tint(.white) }
                }
                Text(desc).font(.footnote).foregroundStyle(Theme.textSecondary)
                GlassButton(title: creating == mode ? "正在准备…" : "开始",
                            enabled: app.paired && creating == nil
                                && app.capabilities[mode] == true) {
                    create(mode: mode)
                }
            }
        }
    }

    private func create(mode: String) {
        creating = mode
        Task {
            let gateway = GatewayClient.shared
            let requestId = gateway.stableRequestId(kind: "room", key: mode)
            let result = await gateway.createRoom(mode: mode, requestId: requestId)
            creating = nil
            guard result.success, let url = result.data?["url"] as? String, !url.isEmpty else {
                let uncertain = (result.body?["uncertain"] as? Bool) == true
                if !uncertain, (400...499).contains(result.statusCode),
                   ![408, 409, 429].contains(result.statusCode) {
                    gateway.clearRequestId(kind: "room", key: mode)
                }
                app.showToast(result.message.isEmpty ? "房间没有返回可用链接" : result.message)
                return
            }
            gateway.clearRequestId(kind: "room", key: mode)
            room = RoomPresentation(url: url, mode: mode)
        }
    }
}
