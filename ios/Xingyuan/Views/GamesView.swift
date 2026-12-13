import SwiftUI

/// 游戏牌堆：左右拖动切牌、点按开局、圆点+箭头分页，对齐安卓 buildGamesPage。
struct GamesView: View {
    @EnvironmentObject var app: AppState
    @State private var index = 0
    @State private var dragX: CGFloat = 0
    @State private var room: RoomPresentation?
    var games: [GameItem] { app.games }
    var current: GameItem? { games.isEmpty ? nil : games[min(index, games.count - 1)] }

    var body: some View {
        GeometryReader { geo in
            // 卡牌同时受宽度与高度约束（安卓：宽 72% 钳 230..360，高 = 宽*1.42 钳 56% 屏高）
            let maxW = min(max(geo.size.width * 0.72, 230), 360)
            let maxH = max(geo.size.height * 0.56, 280)
            let cardW = min(maxW, maxH / 1.42)
            let cardH = cardW * 1.42
            ScrollView {
                VStack(spacing: 0) {
                    // 标题略收一号：24 / 副标题 12 下距 10，左对齐（安卓 pageScaffold）
                    PageHeader(title: "一起玩", subtitle: "左右拖动切牌 · 点按卡牌开局",
                               titleSize: 24, subtitleSize: 12, subtitleBottom: 10)
                    if let game = current {
                        ZStack {
                            // 牌背槽位：depth1 scale.96 下移16 转-2.2° alpha.95；
                            // depth2 scale.92 下移30 转1.6° alpha.8（安卓 gameSlot）
                            if games.count > 2 {
                                cardBack(w: cardW, h: cardH)
                                    .scaleEffect(0.92).offset(y: 30)
                                    .rotationEffect(.degrees(1.6)).opacity(0.8)
                            }
                            if games.count > 1 {
                                cardBack(w: cardW, h: cardH)
                                    .scaleEffect(0.96).offset(y: 16)
                                    .rotationEffect(.degrees(-2.2)).opacity(0.95)
                            }
                            gameCard(game, w: cardW, h: cardH)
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
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: cardH + 50)
                        dots.padding(.top, 4)
                        pager(game: game, cardW: cardW, screenW: geo.size.width)
                            .padding(.top, 6)
                    } else {
                        emptyCard(w: cardW, h: cardH)
                            .frame(maxWidth: .infinity)
                            .frame(height: cardH + 50)
                    }
                    Text(statusText).font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 8).padding(.top, 8)
                }
                .padding(.horizontal, 22).padding(.top, 24).padding(.bottom, 132)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
        }
        .fullScreenCover(item: $room) { p in RoomHostView(presentation: p) }
    }

    /// 圆点窗口：最多 9 个跟随当前位滑动。安卓全量圆点靠父布局裁剪，
    /// iOS 全量 HStack 会把整页撑宽、连导航岛一起挤出屏幕，必须窗口化。
    var dots: some View {
        let count = games.count
        let window = 9
        let start = count <= window ? 0
            : min(max(index - window / 2, 0), count - window)
        return HStack(spacing: 6) {
            ForEach(start..<min(start + window, count), id: \.self) { i in
                Capsule()
                    .fill(i == index ? Theme.accentStrong
                          : Theme.textTertiary.opacity(90.0 / 255))
                    .frame(width: i == index ? 16 : 6, height: 6)
            }
        }.frame(height: 14)
    }

    func pager(game: GameItem, cardW: CGFloat, screenW: CGFloat) -> some View {
        HStack(spacing: 0) {
            GlassIconButton(systemImage: "chevron.left", label: "上一款游戏") { move(-1) }
            VStack(spacing: 2) {
                Text(game.label).font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.textPrimary).lineLimit(1)
                Text("\(index + 1) / \(games.count)").font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
            }.frame(maxWidth: .infinity)
            GlassIconButton(systemImage: "chevron.right", label: "下一款游戏") { move(1) }
        }
        // 整行宽度跟着卡牌走（安卓 pagerWidth = min(屏宽-44, 卡宽+104)）
        .frame(width: min(screenW - 44, cardW + 104))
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

    /// 牌背：accent alpha38→72 渐变 + alpha84 描边 + 内框 + 徽记（安卓 buildGameCardBack）
    func cardBack(w: CGFloat, h: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(LinearGradient(colors: [Theme.accent.opacity(38.0 / 255),
                                          Theme.accent.opacity(72.0 / 255)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: w, height: h)
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Theme.accent.opacity(84.0 / 255), lineWidth: 2))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Theme.accent.opacity(48.0 / 255), lineWidth: 1)
                .padding(8))
            .overlay(Image(systemName: "gamecontroller.fill")
                .font(.system(size: 56))
                .foregroundStyle(Theme.textTertiary.opacity(110.0 / 200)))
    }

    /// 空牌占位：保持卡牌尺寸（安卓 buildGameEmptyCard）
    func emptyCard(w: CGFloat, h: CGFloat) -> some View {
        VStack(spacing: 0) {
            Image(systemName: "gamecontroller.fill").font(.system(size: 52))
                .foregroundStyle(Theme.textTertiary.opacity(160.0 / 200))
            Text("还没有可用的游戏").font(.system(size: 17, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.top, 14).padding(.bottom, 4)
            Text("在电脑上启用游戏伴侣插件后，\n这里会出现可以开的牌。")
                .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center).lineSpacing(3.6)
        }
        .padding(24)
        .frame(width: w, height: h)
        .background(GlassSurfaceBackground())
    }

    func gameCard(_ game: GameItem, w: CGFloat, h: CGFloat) -> some View {
        let key = game.type.replacingOccurrences(of: "native_v2:", with: "")
        // 图标/配色/类别/编号对齐安卓 buildGameCard（图标复用动作图标，配色是压暗的双色）
        let meta: (String, String, String, [Color]) = switch key {
        case "xiangqi": ("棋盘", "Nº 02", "briefcase.fill",
                         [Theme.rgb(66, 52, 38), Theme.rgb(150, 102, 58)])
        case "tictactoe": ("棋盘", "Nº 03", "briefcase.fill",
                           [Theme.rgb(54, 66, 44), Theme.rgb(110, 138, 74)])
        case "turtle_soup": ("推理", "Nº 04", "play.rectangle.fill",
                             [Theme.rgb(30, 56, 70), Theme.rgb(54, 112, 120)])
        case "pig_dice": ("骰子", "Nº 05", "video.fill",
                          [Theme.rgb(70, 44, 64), Theme.rgb(140, 72, 100)])
        case "blackjack": ("牌局", "Nº 06", "link",
                           [Theme.rgb(48, 34, 40), Theme.rgb(126, 62, 70)])
        case "draw_guess": ("创作", "Nº 07", "briefcase.fill",
                            [Theme.rgb(42, 56, 80), Theme.rgb(66, 112, 144)])
        case "gomoku": ("棋盘", "Nº 01", "briefcase.fill",
                        [Theme.rgb(18, 58, 62), Theme.rgb(32, 128, 118)])
        default: ("游戏", "Nº 01", "gamecontroller.fill",
                  [Theme.rgb(18, 58, 62), Theme.rgb(32, 128, 118)])
        }
        let p = ThemeStore.shared.palette
        return ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: meta.3,
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            // 斜向高光扫过卡面
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(stops: [
                    .init(color: p.overlayRgb.opacity(0), location: 0),
                    .init(color: p.overlayRgb.opacity(14.0 / 255), location: 0.4),
                    .init(color: p.overlayRgb.opacity(46.0 / 255), location: 0.65),
                    .init(color: p.overlayRgb.opacity(8.0 / 255), location: 1),
                ], startPoint: .bottomLeading, endPoint: .topTrailing))
            // 双描边内框
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(p.strokeRgb.opacity(72.0 / 255), lineWidth: 1)
                .padding(8)
            VStack(spacing: 0) {
                HStack {
                    Text(meta.0).font(.system(size: 10, weight: .bold)).tracking(1)
                        .foregroundStyle(p.textPrimary)
                        .padding(.horizontal, 11).padding(.top, 4).padding(.bottom, 3)
                        .background(p.overlayRgb.opacity(52.0 / 255),
                                    in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(p.strokeRgb.opacity(64.0 / 255), lineWidth: 1))
                    Spacer()
                    Text(meta.1).font(.system(size: 10, weight: .bold)).tracking(1.4)
                        .foregroundStyle(p.textSecondary)
                }
                // 中央画面区：水印 + 光环 + 主图标
                ZStack {
                    Image(systemName: meta.2).font(.system(size: 170))
                        .foregroundStyle(p.overlayRgb.opacity(26.0 / 255))
                    Circle().fill(p.overlayRgb.opacity(24.0 / 255))
                        .overlay(Circle().strokeBorder(p.strokeRgb.opacity(58.0 / 255), lineWidth: 1))
                        .frame(width: 146, height: 146)
                    Image(systemName: meta.2).font(.system(size: 84))
                        .foregroundStyle(p.textPrimary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                Rectangle().fill(p.strokeRgb.opacity(64.0 / 255))
                    .frame(width: 64, height: 1)
                Text(game.label).font(.system(size: 22, weight: .bold)).tracking(0.44)
                    .foregroundStyle(p.textPrimary).lineLimit(1)
                    .padding(.top, 11)
                Text(game.description.isEmpty ? "和 Bot 开始一局游戏" : game.description)
                    .font(.system(size: 12)).foregroundStyle(p.textSecondary)
                    .multilineTextAlignment(.center).lineLimit(2).lineSpacing(2.4)
                    .padding(.top, 5)
                HStack {
                    Circle().fill(game.enabled ? Theme.accentStrong : p.textTertiary)
                        .frame(width: 6, height: 6)
                    Text(game.enabled ? "准备开始" : "暂不可用")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(game.enabled ? p.textPrimary : p.textTertiary)
                        .padding(.leading, 6)
                    Spacer()
                    if game.enabled {
                        Text("开始 →").font(.system(size: 11, weight: .bold))
                            .foregroundStyle(p.onAccent)
                            .padding(.horizontal, 11).padding(.vertical, 5)
                            .background(p.accent,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else {
                        Text("等待服务").font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(p.textTertiary)
                    }
                }.padding(.top, 12)
            }
            .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 16)
            if !game.enabled {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(p.strongSurfaceTint(strength: ThemeStore.shared.glassStrength))
            }
        }
        .frame(width: w, height: h)
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .strokeBorder(p.strokeRgb.opacity(150.0 / 255), lineWidth: 2))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
        .accessibilityLabel("\(game.label)，\(game.description.isEmpty ? "和 Bot 开始一局游戏" : game.description)")
    }
}
