import SwiftUI

struct HomeView: View {
    @EnvironmentObject var app: AppState
    @Binding var tab: Int

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                PageHeader(title: "陪伴", subtitle: "和\(app.botName)在一起")
                GlassCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(app.connected ? Theme.ok : Theme.textSecondary)
                                .frame(width: 9, height: 9)
                            Text(app.connectionText)
                                .foregroundStyle(Theme.textPrimary)
                                .fontWeight(.semibold)
                        }
                        if !app.locationSyncedText.isEmpty {
                            Text(app.locationSyncedText)
                                .font(.footnote).foregroundStyle(Theme.textSecondary)
                        }
                        if !app.paired {
                            GlassButton(title: "去设置配对", systemImage: "link") { tab = 4 }
                        }
                    }
                }
                GlassCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("快捷入口").font(.headline).foregroundStyle(Theme.textPrimary)
                        GlassButton(title: "视频通话", systemImage: "video.fill",
                                    enabled: app.capabilities["call"] == true) { tab = 1 }
                        GlassButton(title: "一起玩", systemImage: "gamecontroller.fill",
                                    enabled: app.gamesReady) { tab = 2 }
                        GlassButton(title: "共享位置", systemImage: "location.fill",
                                    enabled: app.paired) { tab = 3 }
                    }
                }
            }
            .padding(20)
        }
    }
}
