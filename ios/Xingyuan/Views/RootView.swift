import SwiftUI

struct RootView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            GlassBackground()
            Group {
                switch tab {
                case 0: HomeView(tab: $tab)
                case 1: TogetherView()
                case 2: GamesView()
                case 3: LocationView()
                default: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 86)

            HStack(spacing: 4) {
                tabItem(0, "陪伴", "heart.fill")
                tabItem(1, "一起", "person.2.fill")
                tabItem(2, "游戏", "gamecontroller.fill")
                tabItem(3, "位置", "location.fill")
                tabItem(4, "设置", "gearshape.fill")
            }
            .padding(8)
            .background(.ultraThinMaterial.opacity(0.7), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
            .shadow(color: .black.opacity(0.3), radius: 16, y: 6)
            .padding(.horizontal, 18)
            .padding(.bottom, 10)

            if !app.toast.isEmpty {
                Text(app.toast)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .background(.ultraThinMaterial.opacity(0.85), in: Capsule())
                    .padding(.bottom, 96)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: app.toast)
        .preferredColorScheme(.dark)
        .onAppear {
            app.startPolling()
            app.reportDeviceStatus(appState: "foreground")
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                app.reportDeviceStatus(appState: "foreground")
                Task { await app.refreshStatus() }
            case .background:
                app.reportDeviceStatus(appState: "background")
            default:
                break
            }
        }
    }

    private func tabItem(_ index: Int, _ title: String, _ icon: String) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { tab = index }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 17))
                Text(title).font(.caption2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .foregroundStyle(tab == index ? Color.white : Theme.textSecondary)
            .background(tab == index ? Theme.accent.opacity(0.4) : Color.clear,
                        in: Capsule())
        }
    }
}

struct PageHeader: View {
    var title: String
    var subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.largeTitle.bold()).foregroundStyle(Theme.textPrimary)
            Text(subtitle).font(.subheadline).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
