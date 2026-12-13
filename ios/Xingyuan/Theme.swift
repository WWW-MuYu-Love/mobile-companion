import SwiftUI

/// 深蓝玻璃拟态，对齐安卓端。
enum Theme {
    static let bgTop = Color(red: 0.05, green: 0.16, blue: 0.28)
    static let bgBottom = Color(red: 0.10, green: 0.32, blue: 0.48)
    static let accent = Color(red: 0.45, green: 0.78, blue: 0.98)
    static let textPrimary = Color(red: 0.95, green: 0.97, blue: 1.0)
    static let textSecondary = Color.white.opacity(0.65)
    static let ok = Color(red: 0.35, green: 0.95, blue: 0.60)
    static let error = Color(red: 1.0, green: 0.55, blue: 0.50)
}

struct GlassBackground: View {
    var body: some View {
        LinearGradient(colors: [Theme.bgTop, Theme.bgBottom],
                       startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .overlay(alignment: .topLeading) {
                Circle().fill(Theme.accent.opacity(0.18))
                    .frame(width: 320, height: 320).blur(radius: 90)
                    .offset(x: -90, y: -110)
            }
            .overlay(alignment: .bottomTrailing) {
                Circle().fill(Color.cyan.opacity(0.14))
                    .frame(width: 280, height: 280).blur(radius: 90)
                    .offset(x: 90, y: 110)
            }
    }
}

struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = 22
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial.opacity(0.55),
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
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
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .foregroundStyle(enabled ? Color.white : Color.white.opacity(0.4))
            .background(Theme.accent.opacity(enabled ? 0.45 : 0.15),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
        }
        .disabled(!enabled)
    }
}
