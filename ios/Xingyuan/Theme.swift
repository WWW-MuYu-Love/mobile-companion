import SwiftUI

/// 主题对齐安卓 ThemeSettings.kt：7 风格、明暗、玻璃强度、自定义背景。
/// 语义色与安卓 ThemeTokens 一一对应，组件只消费语义名，不写死色值。
final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()
    @Published var style: String { didSet { UserDefaults.standard.set(style, forKey: "theme_style") } }
    @Published var mode: String { didSet { UserDefaults.standard.set(mode, forKey: "theme_mode") } }
    @Published var glassStrength: Double { didSet { UserDefaults.standard.set(glassStrength, forKey: "glass_strength") } }
    @Published var wallpaperLight: Data? { didSet { UserDefaults.standard.set(wallpaperLight, forKey: "bg_light") } }
    @Published var wallpaperDark: Data? { didSet { UserDefaults.standard.set(wallpaperDark, forKey: "bg_dark") } }
    @Published var avatarData: Data? { didSet { UserDefaults.standard.set(avatarData, forKey: "avatar_png") } }
    /// 网关 /avatar 同步的 Bot 头像（本机未换头像时显示；与本机自定义分开存）
    @Published var remoteAvatarData: Data? { didSet { UserDefaults.standard.set(remoteAvatarData, forKey: "remote_avatar") } }
    var effectiveAvatarData: Data? { avatarData ?? remoteAvatarData }
    private init() {
        let d = UserDefaults.standard
        // 安卓默认风格 aurora（极光薄荷），不是 ocean
        style = d.string(forKey: "theme_style") ?? "aurora"
        mode = d.string(forKey: "theme_mode") ?? "dark"
        glassStrength = d.object(forKey: "glass_strength") as? Double ?? 52
        wallpaperLight = d.data(forKey: "bg_light")
        wallpaperDark = d.data(forKey: "bg_dark")
        avatarData = d.data(forKey: "avatar_png")
        remoteAvatarData = d.data(forKey: "remote_avatar")
    }
    var isLight: Bool { mode == "light" && Theme.lightCapable.contains(style) }
    var palette: Theme.Palette { Theme.palette(style: style, light: isLight) }
}

enum Theme {
    struct Palette {
        var bg: [Color]; var accent: Color; var accentStrong: Color
        var textPrimary: Color; var textSecondary: Color; var textTertiary: Color
        var onAccent: Color; var accentGradientEnd: Color; var isLight: Bool
        // 玻璃 token（安卓 glass.*）：深色 accent 染色，浅色近白微染
        var glassFillEnd: Color { isLight ? rgbA(244, 248, 246, 176) : rgbA(184, 205, 223, 36) }
        var glassFillStrong: Color { isLight ? rgbA(255, 255, 255, 212) : rgbA(9, 22, 26, 168) }
        var glassFillSubtle: Color { isLight ? rgbA(255, 255, 255, 120) : rgbA(222, 250, 248, 34) }
        var glassStroke: Color { isLight ? textPrimary.opacity(24.0 / 255) : rgbA(234, 255, 252, 85) }
        var glassStrokeStrong: Color { accentStrong.opacity(isLight ? 130.0 / 255 : 210.0 / 255) }
        var glassHighlight: Color { Color.white.opacity(isLight ? 200.0 / 255 : 72.0 / 255) }
        /// 按钮禁用底（安卓 glass.disabledFill）：深色 argb(42,139,160,157)，浅色 secondary alpha34
        var glassDisabledFill: Color { isLight ? textSecondary.opacity(34.0 / 255) : rgbA(139, 160, 157, 42) }
        /// 按压涟漪色（安卓 glass.ripple）
        var glassRipple: Color { isLight ? accentStrong.opacity(40.0 / 255) : Color.white.opacity(58.0 / 255) }
        var overlayRgb: Color { isLight ? textPrimary : Color.white }
        var strokeRgb: Color { isLight ? textPrimary : Theme.rgb(234, 255, 252) }
        /// 表面底色：alpha 由玻璃强度驱动（安卓 surfaceTint）
        func surfaceTint(strength: Double) -> Color {
            if isLight {
                let alpha = min(max(72 + (strength - 28) * 26 / 54, 72), 98)
                return mixWhite(bg[1], 0.25).opacity(alpha / 255)
            }
            return accent.opacity(strength / 255)
        }
        /// 大面积面板底色（安卓 strongSurfaceTint）
        func strongSurfaceTint(strength: Double) -> Color {
            let scale = 0.60 + (strength - 28) * 0.40 / 54
            let baseAlpha = isLight ? 212.0 : 168.0
            return (isLight ? Color.white : Theme.rgb(9, 22, 26)).opacity(baseAlpha * scale / 255)
        }
    }
    static let styleKeys = ["aurora","ocean","rose","sunset","forest","lilac","silver"]
    static let styleLabels = ["极光薄荷","深海蓝","暮色玫瑰","日落珊瑚","森林青绿","雾紫丁香","月光银灰"]
    static let lightCapable: Set<String> = ["aurora","ocean","rose","forest"]
    static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r/255, green: g/255, blue: b/255)
    }
    static func palette(style: String, light: Bool) -> Palette {
        if light {
            switch style {
            case "aurora": return lightPalette(bg:[rgb(242,246,244),rgb(228,240,236),rgb(237,234,242)], accent:rgb(30,140,116), strong:rgb(18,112,92), primary:rgb(30,42,38), secondary:rgb(94,110,104))
            case "rose": return lightPalette(bg:[rgb(248,242,245),rgb(245,228,236),rgb(235,230,242)], accent:rgb(178,86,127), strong:rgb(148,70,106), primary:rgb(46,34,42), secondary:rgb(114,98,108))
            case "forest": return lightPalette(bg:[rgb(242,246,242),rgb(227,240,230),rgb(229,237,234)], accent:rgb(46,125,79), strong:rgb(31,100,60), primary:rgb(28,42,34), secondary:rgb(98,112,102))
            default: return lightPalette(bg:[rgb(241,245,248),rgb(226,237,244),rgb(232,234,244)], accent:rgb(28,106,148), strong:rgb(20,87,126), primary:rgb(28,40,52), secondary:rgb(94,110,122))
            }
        }
        let dark: [String: ([Color], Color)] = [
            "aurora": ([rgb(11,19,22),rgb(20,47,42),rgb(40,34,39)], rgb(139,227,209)),
            "ocean": ([rgb(8,19,31),rgb(17,48,69),rgb(30,36,67)], rgb(119,202,245)),
            "rose": ([rgb(27,14,25),rgb(62,29,52),rgb(43,35,62)], rgb(245,166,203)),
            "sunset": ([rgb(36,19,22),rgb(91,45,47),rgb(57,43,69)], rgb(255,191,126)),
            "forest": ([rgb(10,27,22),rgb(20,63,46),rgb(25,49,56)], rgb(154,230,159)),
            "lilac": ([rgb(25,22,43),rgb(56,42,83),rgb(42,58,88)], rgb(203,183,255)),
            "silver": ([rgb(23,29,35),rgb(56,69,79),rgb(38,49,60)], rgb(201,221,229)),
        ]
        let p = dark[style] ?? dark["aurora"]!
        let muted = rgb(163, 181, 193)
        return .init(bg: p.0, accent: p.1, accentStrong: p.1,
                     textPrimary: rgb(232, 244, 247), textSecondary: muted,
                     textTertiary: muted.opacity(200.0 / 255),
                     onAccent: rgb(12, 25, 29),
                     accentGradientEnd: mixWhite(p.1, 0.55), isLight: false)
    }
    private static func lightPalette(bg: [Color], accent: Color, strong: Color,
                                     primary: Color, secondary: Color) -> Palette {
        .init(bg: bg, accent: accent, accentStrong: strong,
              textPrimary: primary, textSecondary: secondary,
              textTertiary: secondary.opacity(210.0 / 255),
              onAccent: .white, accentGradientEnd: mixWhite(accent, 0.28), isLight: true)
    }
    // 兼容旧引用，动态取当前主题
    static var accent: Color { ThemeStore.shared.palette.accent }
    static var accentStrong: Color { ThemeStore.shared.palette.accentStrong }
    static var textPrimary: Color { ThemeStore.shared.palette.textPrimary }
    static var textSecondary: Color { ThemeStore.shared.palette.textSecondary }
    static var textTertiary: Color { ThemeStore.shared.palette.textTertiary }
    // 状态色（安卓 status.*，深色口径；浅色由 statusToneColors 处理）
    static var ok: Color { statusToneColors(2).text }
    static var error: Color { statusToneColors(3).text }
    /// 首页状态药丸配色：0 neutral / 1 busy / 2 ok / 3 error（安卓 toneColors）
    static func statusToneColors(_ tone: Int) -> (bg: Color, text: Color) {
        let p = ThemeStore.shared.palette
        if p.isLight {
            switch tone {
            case 2: return (p.accent.opacity(34.0 / 255), p.accentStrong)
            case 1: return (rgbA(28, 110, 150, 34), rgb(27, 94, 130))
            case 3: return (rgbA(190, 70, 80, 32), rgb(176, 48, 60))
            default: return (rgbA(180, 130, 40, 38), rgb(138, 90, 16))
            }
        }
        switch tone {
        case 2: return (p.accent.opacity(40.0 / 255), lighten(p.accent, 40))
        case 1: return (rgbA(120, 190, 225, 46), rgb(178, 224, 245))
        case 3: return (rgbA(235, 120, 130, 48), rgb(255, 205, 209))
        default: return (rgbA(239, 196, 94, 44), rgb(255, 224, 158))
        }
    }
}

func rgbA(_ r: Double, _ g: Double, _ b: Double, _ a: Double) -> Color {
    Color(red: r/255, green: g/255, blue: b/255, opacity: a/255)
}
/// 安卓 mix(color, WHITE, ratio)
func mixWhite(_ color: Color, _ ratio: Double) -> Color {
    let ui = UIColor(color)
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    ui.getRed(&r, green: &g, blue: &b, alpha: &a)
    let f = CGFloat(ratio)
    return Color(red: Double(r + (1 - r) * f), green: Double(g + (1 - g) * f),
                 blue: Double(b + (1 - b) * f), opacity: Double(a))
}
/// 安卓 lighten(color, amount)
func lighten(_ color: Color, _ amount: Double) -> Color {
    let ui = UIColor(color)
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    ui.getRed(&r, green: &g, blue: &b, alpha: &a)
    let d = CGFloat(amount / 255)
    return Color(red: Double(min(r + d, 1)), green: Double(min(g + d, 1)),
                 blue: Double(min(b + d, 1)), opacity: Double(a))
}

/// 玻璃表面背景：半透明渐变填充 + 描边 + 顶部内高光（安卓 GlassSurface 的静态层）。
/// 不用 ultraThinMaterial——安卓玻璃是 accent 染色的半透明渐变，材质会把卡片糊成灰蓝实心。
struct GlassSurfaceBackground: View {
    var cornerRadius: CGFloat = 20
    var tint: Color? = nil
    var stroke: Color? = nil
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        let p = theme.palette
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return ZStack {
            shape.fill(LinearGradient(
                colors: [tint ?? p.surfaceTint(strength: theme.glassStrength), p.glassFillEnd],
                startPoint: .topLeading, endPoint: .bottomTrailing))
            // 顶部内高光：玻璃上沿的镜面反射
            VStack(spacing: 0) {
                LinearGradient(colors: [p.glassHighlight, .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 28)
                Spacer(minLength: 0)
            }.clipShape(shape)
            shape.strokeBorder(stroke ?? p.glassStroke, lineWidth: 1)
        }
    }
}

struct GlassBackground: View {
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        GeometryReader { geo in
            let p = theme.palette
            let w = geo.size.width, h = geo.size.height
            let base = max(w, h)
            ZStack {
                // 底色渐变 stops 0 / 0.54 / 1（安卓 ensureBaseShaders）
                LinearGradient(stops: [
                    .init(color: p.bg[0], location: 0),
                    .init(color: p.bg[1], location: 0.54),
                    .init(color: p.bg[2], location: 1),
                ], startPoint: .topLeading, endPoint: .bottomTrailing)
                if let data = theme.isLight ? theme.wallpaperLight : theme.wallpaperDark,
                   let img = UIImage(data: data) {
                    Image(uiImage: img).resizable().scaledToFill()
                        .opacity(theme.isLight ? 178.0 / 255 : 164.0 / 255)
                }
                // 四团光斑：中心/半径/强度对齐安卓 orbs，alpha 深色 156、浅色 118
                orb(color: p.accent, strength: 1.0, cx: 0.18 * w, cy: 0.22 * h, r: 0.40 * base)
                orb(color: p.accentStrong, strength: 0.9, cx: 0.86 * w, cy: 0.34 * h, r: 0.34 * base)
                orb(color: p.accent.opacity(46.0 / 255), strength: 0.95, cx: 0.46 * w, cy: 0.88 * h, r: 0.45 * base)
                orb(color: p.accent, strength: 0.8, cx: 0.72 * w, cy: 0.72 * h, r: 0.30 * base)
                // 稀疏星点细节层（确定性伪随机，静态不变）
                Canvas { ctx, size in
                    var seed: UInt64 = 20260831
                    func rand() -> Double {
                        seed = seed &* 6364136223846793005 &+ 1442695040888963407
                        return Double(seed >> 33) / Double(1 << 31)
                    }
                    for _ in 0..<110 {
                        let x = rand() * size.width, y = rand() * size.height
                        let r = 0.6 + rand() * 1.1
                        let a = 0.05 + rand() * 0.16
                        ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)),
                                 with: .color(p.overlayRgb.opacity(a)))
                    }
                }
                // 顶部光泽 sheen：accent alpha28 向下 62% 渐隐
                LinearGradient(colors: [p.accent.opacity(28.0 / 255), .clear],
                               startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.62))
            }
        }
        // clipped() must come before ignoresSafeArea(): the other order
        // clips rendering back to the safe-area frame, leaving black bars
        // top/bottom on pages (e.g. CallView) whose container respects
        // the safe area.
        .clipped().ignoresSafeArea()
    }
    private func orb(color: Color, strength: Double, cx: CGFloat, cy: CGFloat, r: CGFloat) -> some View {
        let alpha = (theme.isLight ? 118.0 : 156.0) * strength / 255
        return Circle()
            .fill(RadialGradient(colors: [color.opacity(alpha), color.opacity(0)],
                                 center: .center, startRadius: 0, endRadius: r))
            .frame(width: r * 2, height: r * 2)
            .position(x: cx, y: cy)
    }
}

struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = 20
    var padding: CGFloat = 18
    var tint: Color? = nil
    var stroke: Color? = nil
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(GlassSurfaceBackground(cornerRadius: cornerRadius, tint: tint, stroke: stroke))
    }
}

/// 设置卡片：玻璃面 fillSubtle + 6 内边距，行间靠留白（安卓 settingsCard）
struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        content.padding(6).frame(maxWidth: .infinity, alignment: .leading)
            .background(GlassSurfaceBackground(tint: theme.palette.glassFillSubtle))
    }
}

enum GlassButtonStyle { case primary, secondary, danger }

/// 安卓 primaryButton / secondaryButton / dangerButton：高 48、圆角 14
struct GlassButton: View {
    var title: String
    var systemImage: String? = nil
    var enabled: Bool = true
    var style: GlassButtonStyle = .primary
    var height: CGFloat = 48
    var action: () -> Void
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        let p = theme.palette
        return Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 15, weight: .semibold))
                }
                Text(title).font(.system(size: style == .primary ? 14 : 13))
                    .lineLimit(1).truncationMode(.tail)
            }
            .padding(.horizontal, style == .primary ? 14 : 12)
            .frame(maxWidth: .infinity).frame(height: height)
            .foregroundStyle(foreground(p))  // 安卓禁用只换底色，文字色不变
            .background(background(p))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }.disabled(!enabled)
        .buttonStyle(PressScaleStyle())
    }
    private func foreground(_ p: Theme.Palette) -> Color {
        switch style {
        case .primary: return p.onAccent
        case .secondary: return p.textPrimary
        case .danger: return Theme.statusToneColors(3).text
        }
    }
    @ViewBuilder private func background(_ p: Theme.Palette) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        if !enabled {
            // 安卓 buttonStates 禁用态：disabledFill 玻璃面，不是整钮变淡
            GlassSurfaceBackground(cornerRadius: 14, tint: p.glassDisabledFill)
        } else {
            switch style {
            case .primary:
                shape.fill(LinearGradient(colors: [p.accent, p.accentGradientEnd],
                                          startPoint: .leading, endPoint: .trailing))
            case .secondary:
                GlassSurfaceBackground(cornerRadius: 14, tint: p.glassFillSubtle)
            case .danger:
                GlassSurfaceBackground(cornerRadius: 14, tint: Theme.statusToneColors(3).bg,
                                       stroke: Theme.statusToneColors(3).text.opacity(96.0 / 255))
            }
        }
    }
}

/// 安卓 sectionLabel：13 粗 secondary，字距 0.06em，padding 4/18/0/8
struct SectionLabel: View {
    var title: String
    var body: some View {
        Text(title).font(.system(size: 13, weight: .bold)).tracking(0.78)
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4).padding(.top, 18).padding(.bottom, 8)
    }
}

/// 安卓 settingsGroupLabel：11 粗 tertiary，字距 0.1em，padding 4/18/0/7
struct SettingsGroupLabel: View {
    var title: String
    var body: some View {
        Text(title).font(.system(size: 11, weight: .bold)).tracking(1.1)
            .foregroundStyle(Theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4).padding(.top, 18).padding(.bottom, 7)
    }
}

enum ActionCardVariant { case grid, row }

/// 安卓 ActionCard：网格竖排 / 整行横排。图标容器 44/46 圆角 14，
/// 图标 22 textPrimary 色（不是 accent），标题 15 粗，描述 11.5 tertiary 最多 2 行。
struct ActionCard: View {
    var icon: String; var title: String; var subtitle: String
    var variant: ActionCardVariant = .row
    var accentTint: Color? = nil
    var enabled: Bool = true; var chevron: Bool = true
    var action: () -> Void
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        let p = theme.palette
        let accent = accentTint ?? p.accent
        return Button(action: action) {
            Group {
                if variant == .grid {
                    VStack(alignment: .leading, spacing: 0) {
                        iconContainer(accent, size: 44)
                        Text(title).font(.system(size: 15, weight: .bold))
                            .foregroundStyle(p.textPrimary).lineLimit(1)
                            .padding(.top, 12)
                        Text(subtitle).font(.system(size: 11.5))
                            .foregroundStyle(p.textTertiary).lineLimit(2)
                            .lineSpacing(1.7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 3)
                        Spacer(minLength: 0)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
                } else {
                    HStack(spacing: 14) {
                        iconContainer(accent, size: 46)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(title).font(.system(size: 15, weight: .bold))
                                .foregroundStyle(p.textPrimary).lineLimit(1)
                            Text(subtitle).font(.system(size: 11.5))
                                .foregroundStyle(p.textTertiary).lineLimit(2)
                                .lineSpacing(1.7)
                        }
                        Spacer(minLength: 0)
                        if chevron {
                            Text("→").font(.system(size: 14, weight: .bold))
                                .foregroundStyle(p.textTertiary)
                                .padding(.leading, -6)  // 安卓 chevron marginStart 8（行距 14）
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .frame(maxWidth: .infinity, minHeight: 76)
                }
            }
            .background(GlassSurfaceBackground(
                tint: accentTint.map { $0.opacity(theme.isLight ? 30.0 / 255 : 36.0 / 255) },
                stroke: accentTint == nil ? nil : p.glassStrokeStrong))
            .opacity(enabled ? 1 : 0.42)
            .animation(.easeInOut(duration: 0.16), value: enabled)
        }.disabled(!enabled)
        .buttonStyle(PressScaleStyle(scale: 0.985))
    }
    private func iconContainer(_ accent: Color, size: CGFloat) -> some View {
        Image(systemName: icon).font(.system(size: 22))
            .foregroundStyle(theme.palette.textPrimary)
            .frame(width: size, height: size)
            .background(GlassSurfaceBackground(
                cornerRadius: 14,
                tint: accent.opacity(theme.isLight ? 40.0 / 255 : 56.0 / 255)))
    }
}

/// 安卓 pressScale()：默认压到 0.97（ActionCard 显式 0.985），
/// 按下 90ms easeOut，松手 360ms 弹簧归位（Motion.kt）
struct PressScaleStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(configuration.isPressed
                       ? .easeOut(duration: 0.09)
                       : .spring(response: 0.36, dampingFraction: 0.62),
                       value: configuration.isPressed)
    }
}

/// 安卓 iconButton：48 见方（布局可压到 44）、圆角 14、fillSubtle、图标 textPrimary
struct GlassIconButton: View {
    var systemImage: String
    var label: String
    var size: CGFloat = 48
    var action: () -> Void
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 20, weight: .medium))
                .foregroundStyle(theme.palette.textPrimary)
                .frame(width: size, height: size)
                .background(GlassSurfaceBackground(cornerRadius: 14,
                                                   tint: theme.palette.glassFillSubtle))
        }.accessibilityLabel(label)
        .buttonStyle(PressScaleStyle())
    }
}

struct AvatarView: View {
    var size: CGFloat = 62
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        Group {
            if let data = theme.effectiveAvatarData, let img = UIImage(data: data) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                Circle().fill(Theme.accent)
            }
        }.frame(width: size, height: size).clipShape(Circle())
    }
}
