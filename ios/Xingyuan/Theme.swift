import SwiftUI

/// 主题对齐安卓 ThemeSettings.kt：7 风格、明暗、玻璃强度、自定义背景。
final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()
    @Published var style: String { didSet { UserDefaults.standard.set(style, forKey: "theme_style") } }
    @Published var mode: String { didSet { UserDefaults.standard.set(mode, forKey: "theme_mode") } }
    @Published var glassStrength: Double { didSet { UserDefaults.standard.set(glassStrength, forKey: "glass_strength") } }
    @Published var wallpaperLight: Data? { didSet { UserDefaults.standard.set(wallpaperLight, forKey: "bg_light") } }
    @Published var wallpaperDark: Data? { didSet { UserDefaults.standard.set(wallpaperDark, forKey: "bg_dark") } }
    @Published var avatarData: Data? { didSet { UserDefaults.standard.set(avatarData, forKey: "avatar_png") } }
    private init() {
        let d = UserDefaults.standard
        style = d.string(forKey: "theme_style") ?? "ocean"
        mode = d.string(forKey: "theme_mode") ?? "dark"
        glassStrength = d.object(forKey: "glass_strength") as? Double ?? 52
        wallpaperLight = d.data(forKey: "bg_light")
        wallpaperDark = d.data(forKey: "bg_dark")
        avatarData = d.data(forKey: "avatar_png")
    }
    var isLight: Bool { mode == "light" && Theme.lightCapable.contains(style) }
    var palette: Theme.Palette { Theme.palette(style: style, light: isLight) }
}

enum Theme {
    struct Palette {
        var bg: [Color]; var accent: Color; var accentStrong: Color
        var textPrimary: Color; var textSecondary: Color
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
            case "aurora": return .init(bg:[rgb(242,246,244),rgb(228,240,236),rgb(237,234,242)], accent:rgb(30,140,116), accentStrong:rgb(18,112,92), textPrimary:rgb(30,42,38), textSecondary:rgb(94,110,104))
            case "rose": return .init(bg:[rgb(248,242,245),rgb(245,228,236),rgb(235,230,242)], accent:rgb(178,86,127), accentStrong:rgb(148,70,106), textPrimary:rgb(46,34,42), textSecondary:rgb(114,98,108))
            case "forest": return .init(bg:[rgb(242,246,242),rgb(227,240,230),rgb(229,237,234)], accent:rgb(46,125,79), accentStrong:rgb(31,100,60), textPrimary:rgb(28,42,34), textSecondary:rgb(98,112,102))
            default: return .init(bg:[rgb(241,245,248),rgb(226,237,244),rgb(232,234,244)], accent:rgb(28,106,148), accentStrong:rgb(20,87,126), textPrimary:rgb(28,40,52), textSecondary:rgb(94,110,122))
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
        let p = dark[style] ?? dark["ocean"]!
        return .init(bg: p.0, accent: p.1, accentStrong: p.1,
                     textPrimary: rgb(240,246,250), textSecondary: Color.white.opacity(0.65))
    }
    // 兼容旧引用，动态取当前主题
    static var accent: Color { ThemeStore.shared.palette.accent }
    static var textPrimary: Color { ThemeStore.shared.palette.textPrimary }
    static var textSecondary: Color { ThemeStore.shared.palette.textSecondary }
    static let ok = Color(red: 0.35, green: 0.95, blue: 0.60)
    static let error = Color(red: 1.0, green: 0.55, blue: 0.50)
}

struct GlassBackground: View {
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        ZStack {
            LinearGradient(colors: theme.palette.bg, startPoint: .topLeading, endPoint: .bottomTrailing)
            if let data = theme.isLight ? theme.wallpaperLight : theme.wallpaperDark,
               let img = UIImage(data: data) {
                Image(uiImage: img).resizable().scaledToFill()
            }
            Circle().fill(theme.palette.accent.opacity(0.16)).frame(width: 320, height: 320)
                .blur(radius: 90).offset(x: -110, y: -260)
            Circle().fill(theme.palette.accent.opacity(0.10)).frame(width: 280, height: 280)
                .blur(radius: 90).offset(x: 130, y: 300)
        }.ignoresSafeArea().clipped()
    }
}

struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = 20
    @ViewBuilder var content: Content
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        content.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial.opacity(theme.glassStrength / 100),
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(theme.isLight ? 0.5 : 0.22), lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
    }
}

struct GlassButton: View {
    var title: String
    var systemImage: String? = nil
    var enabled: Bool = true
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title).fontWeight(.semibold)
            }.frame(maxWidth: .infinity).padding(.vertical, 13)
            .foregroundStyle(enabled ? Color.white : Color.white.opacity(0.4))
            .background(Theme.accent.opacity(enabled ? 0.45 : 0.15),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
        }.disabled(!enabled)
    }
}

struct SectionLabel: View {
    var title: String
    var body: some View {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ActionCard: View {
    var icon: String; var title: String; var subtitle: String
    var enabled: Bool = true; var arrow: Bool = true
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            GlassCard {
                HStack(spacing: 14) {
                    Image(systemName: icon).font(.system(size: 22)).foregroundStyle(Theme.accent)
                        .frame(width: 46, height: 46)
                        .background(Theme.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.headline).foregroundStyle(Theme.textPrimary)
                        Text(subtitle).font(.footnote).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    if arrow { Text("→").foregroundStyle(Theme.textSecondary) }
                }
            }.opacity(enabled ? 1 : 0.42)
        }.disabled(!enabled)
    }
}

struct AvatarView: View {
    var size: CGFloat = 62
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        Group {
            if let data = theme.avatarData, let img = UIImage(data: data) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                ZStack {
                    Circle().fill(Theme.accent.opacity(0.35))
                    Image(systemName: "heart.fill").foregroundStyle(.white)
                }
            }
        }.frame(width: size, height: size).clipShape(Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(0.4), lineWidth: 1))
    }
}
