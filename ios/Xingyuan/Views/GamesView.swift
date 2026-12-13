import SwiftUI

struct GamesView: View {
    @EnvironmentObject var app: AppState
    @State private var creating: String?
    @State private var room: RoomPresentation?
    @State private var index = 0

    var body: some View {
        VStack(spacing: 16) {
            PageHeader(title: "一起玩", subtitle: "左右拖动切牌 · 点按卡牌开局")
                .padding(.horizontal, 20)
            if app.games.isEmpty {
                GlassCard {
                    VStack(spacing: 10) {
                        Image(systemName: "gamecontroller")
                            .font(.largeTitle).foregroundStyle(Theme.textSecondary)
                        Text("还没有可用的游戏")
                            .font(.headline).foregroundStyle(Theme.textPrimary)
                        Text(app.gameBlocker.isEmpty
                             ? "游戏房间未启用或此私聊目标尚未授权可用游戏"
                             : app.gameBlocker)
                            .font(.footnote).foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 20)
            } else {
                TabView(selection: $index) {
                    ForEach(Array(app.games.enumerated()), id: \.element.id) { offset, game in
                        gameCard(game).tag(offset)
                            .padding(.horizontal, 28)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                if app.games.indices.contains(index) {
                    Text("\(app.games[index].label) \(index + 1) / \(app.games.count)")
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer()
        }
        .padding(.top, 20)
        .fullScreenCover(item: $room) { presentation in
            WebRoomView(urlString: presentation.url, title: "一起玩")
        }
    }

    private func gameCard(_ game: GameItem) -> some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: icon(for: game.type))
                .font(.system(size: 54)).foregroundStyle(Theme.accent)
            Text(game.label).font(.title.bold()).foregroundStyle(Theme.textPrimary)
            Text(game.description.isEmpty ? "陪伴游戏房间" : game.description)
                .font(.subheadline).foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
            Spacer()
            HStack {
                HStack(spacing: 6) {
                    Circle().fill(game.enabled ? Theme.ok : Theme.textSecondary)
                        .frame(width: 8, height: 8)
                    Text(game.enabled ? "准备开始" : "暂不可用")
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button {
                    create(game)
                } label: {
                    if creating == game.type {
                        ProgressView().tint(.white)
                    } else {
                        Text("开始 →").fontWeight(.semibold)
                    }
                }
                .padding(.horizontal, 18).padding(.vertical, 10)
                .foregroundStyle(.white)
                .background(Theme.accent.opacity(game.enabled ? 0.55 : 0.2), in: Capsule())
                .disabled(!game.enabled || creating != nil)
            }
        }
        .padding(24)
        .frame(maxHeight: .infinity)
        .background(.ultraThinMaterial.opacity(0.5),
                    in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous)
            .strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
        .padding(.vertical, 8)
    }

    private func icon(for type: String) -> String {
        let bare = type.hasPrefix("native_v2:") ? String(type.dropFirst("native_v2:".count)) : type
        switch bare {
        case "xiangqi": return "crown.fill"
        case "gomoku": return "circle.grid.3x3.fill"
        case "tictactoe": return "number.square.fill"
        case "blackjack": return "suit.spade.fill"
        case "pig_dice": return "die.face.5.fill"
        case "turtle_soup": return "tortoise.fill"
        case "draw_guess": return "pencil.and.outline"
        default: return "gamecontroller.fill"
        }
    }

    private func create(_ game: GameItem) {
        creating = game.type
        Task {
            let gateway = GatewayClient.shared
            let requestId = gateway.stableRequestId(kind: "game", key: game.type)
            let result = await gateway.createGameRoom(gameType: game.type, requestId: requestId)
            creating = nil
            guard result.success, let url = result.data?["url"] as? String, !url.isEmpty else {
                let uncertain = (result.body?["uncertain"] as? Bool) == true
                if !uncertain, (400...499).contains(result.statusCode),
                   ![408, 409, 429].contains(result.statusCode) {
                    gateway.clearRequestId(kind: "game", key: game.type)
                }
                app.showToast(result.message.isEmpty ? "游戏房间没有返回可用链接" : result.message)
                await app.refreshStatus()
                return
            }
            gateway.clearRequestId(kind: "game", key: game.type)
            room = RoomPresentation(url: url, mode: "game")
        }
    }
}
