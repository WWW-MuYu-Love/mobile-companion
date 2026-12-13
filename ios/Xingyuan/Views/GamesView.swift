import SwiftUI

/// 游戏牌堆：左右拖动切牌、点按开局、圆点+箭头分页，对齐安卓游戏页。
struct GamesView: View {
    @EnvironmentObject var app: AppState
    @State private var index = 0
    @State private var dragX: CGFloat = 0
    @State private var room: RoomPresentation?
    var games: [GameItem] { app.games }
    var current: GameItem? { games.isEmpty ? nil : games[min(index, games.count - 1)] }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text("一起玩").font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.textPrimary)
                Text("左右拖动切牌 · 点按卡牌开局").font(.footnote).foregroundStyle(Theme.textSecondary)
            }
            if let game = current {
                ZStack {
                    ForEach(1...2, id: \.self) { depth in
                        if games.count > depth {
                            cardBack.offset(y: CGFloat(depth) * 14)
                                .scaleEffect(1 - CGFloat(depth) * 0.05)
                                .opacity(1 - Double(depth) * 0.25)
                                .rotationEffect(.degrees(Double(depth) * 2))
                        }
                    }
                    gameCard(game)
                        .offset(x: dragX).rotationEffect(.degrees(Double(dragX) / 18))
                        .gesture(DragGesture(minimumDistance: 12)
                            .onChanged { dragX = $0.translation.width }
                            .onEnded { v in
                                if abs(v.translation.width) > 64 || abs(v.predictedEndTranslation.width) > 220 {
                                    move(v.translation.width < 0 ? 1 : -1)
                                }
                                withAnimation(.spring()) { dragX = 0 }
                            })
                        .onTapGesture { start(game) }
                }.frame(height: 430)
                HStack(spacing: 6) {
                    ForEach(games.indices, id: \.self) { i in
                        Capsule().fill(i == index ? Theme.accent : Color.white.opacity(0.3))
                            .frame(width: i == index ? 16 : 6, height: 6)
                    }
                }
                HStack {
                    Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                        .accessibilityLabel("上一款游戏")
                    Spacer()
                    VStack(spacing: 2) {
                        Text(game.label).font(.headline).foregroundStyle(Theme.textPrimary)
                        Text("\(index + 1) / \(games.count)").font(.footnote).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                        .accessibilityLabel("下一款游戏")
                }.foregroundStyle(Theme.textPrimary).padding(.horizontal, 30)
            } else {
                GlassCard {
                    VStack(spacing: 12) {
                        Image(systemName: "gamecontroller.fill").font(.system(size: 44)).foregroundStyle(Theme.accent)
                        Text("还没有可用的游戏").font(.headline).foregroundStyle(Theme.textPrimary)
                        Text("在电脑上启用游戏伴侣插件后，\n这里会出现可以开的牌。")
                            .multilineTextAlignment(.center).foregroundStyle(Theme.textSecondary)
                    }.frame(maxWidth: .infinity).padding(.vertical, 40)
                }.padding(.horizontal, 22)
            }
            Text(statusText).font(.footnote).foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center).padding(.horizontal, 22)
            Spacer()
        }.padding(.top, 24)
        .fullScreenCover(item: $room) { p in RoomHostView(presentation: p) }
    }
    var statusText: String {
        if !app.paired { return "配对后加载游戏目录" }
        if games.isEmpty { return app.gameBlocker.isEmpty ? "暂无可用游戏，请检查游戏伴侣插件" : app.gameBlocker }
        return app.gamesReady ? "已连接 · 左右切牌，点按卡牌开局"
            : app.gameBlocker.isEmpty ? "游戏房间暂未就绪" : app.gameBlocker
    }
    func move(_ d: Int) {
        guard !games.isEmpty else { return }
        withAnimation(.spring()) { index = (index + d + games.count) % games.count }
    }
    func start(_ game: GameItem) {
        guard game.enabled else { if !app.paired { app.showToast("请先完成配对") }; return }
        Task { if let url = await app.createGameRoom(game) {
            room = RoomPresentation(url: url, mode: "game") } }
    }
    var cardBack: some View {
        RoundedRectangle(cornerRadius: 24)
            .fill(LinearGradient(colors: [Theme.accent.opacity(0.5), Theme.accent.opacity(0.2)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 270, height: 384)
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.white.opacity(0.35)).padding(12))
            .overlay(Image(systemName: "gamecontroller.fill").font(.system(size: 44)).foregroundStyle(.white.opacity(0.7)))
    }
    func gameCard(_ game: GameItem) -> some View {
        let key = game.type.replacingOccurrences(of: "native_v2:", with: "")
        let meta: (String, String, String, [Color]) = switch key {
        case "gomoku": ("棋盘", "Nº 01", "circle.grid.3x3.fill", [.green, .teal])
        case "xiangqi": ("棋盘", "Nº 02", "crown.fill", [.red, .orange])
        case "tictactoe": ("棋盘", "Nº 03", "xmark.circle.fill", [.blue, .purple])
        case "turtle_soup": ("推理", "Nº 04", "magnifyingglass", [.purple, .indigo])
        case "pig_dice": ("骰子", "Nº 05", "die.face.5.fill", [.pink, .orange])
        case "blackjack": ("牌局", "Nº 06", "suit.spade.fill", [.black, .gray])
        case "draw_guess": ("创作", "Nº 07", "paintbrush.fill", [.orange, .yellow])
        default: ("游戏", "Nº 01", "gamecontroller.fill", [.blue, .cyan])
        }
        return ZStack {
            RoundedRectangle(cornerRadius: 24)
                .fill(LinearGradient(colors: meta.3.map { $0.opacity(0.75) },
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            VStack(spacing: 14) {
                HStack {
                    Text(meta.0).font(.footnote.bold()).padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color.white.opacity(0.25), in: Capsule())
                    Spacer(); Text(meta.1).font(.footnote).foregroundStyle(.white.opacity(0.8))
                }
                Spacer()
                Image(systemName: meta.2).font(.system(size: 84)).foregroundStyle(.white)
                    .shadow(radius: 12)
                Spacer()
                VStack(spacing: 6) {
                    Text(game.label).font(.system(size: 22, weight: .bold))
                    Text(game.description.isEmpty ? "和 Bot 开始一局游戏" : game.description)
                        .font(.footnote).foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center).lineLimit(3)
                }
                HStack {
                    Circle().fill(game.enabled ? Theme.ok : Color.gray).frame(width: 8, height: 8)
                    Text(game.enabled ? "准备开始" : "暂不可用").font(.footnote)
                    Spacer()
                    Text(game.enabled ? "开始 →" : "等待服务").font(.footnote.bold())
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color.white.opacity(0.25), in: Capsule())
                }
            }.padding(20).foregroundStyle(.white)
            if !game.enabled { RoundedRectangle(cornerRadius: 24).fill(Color.black.opacity(0.35)) }
        }.frame(width: 270, height: 384)
            .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Color.white.opacity(0.4)))
            .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
    }
}
