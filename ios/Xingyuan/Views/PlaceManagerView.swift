import SwiftUI

// MARK: - 安卓对齐共享组件（GlassSheet.kt / GlassUi.kt / Motion.kt / Design.kt）
//
// Theme.swift 不在本轮可改范围内，弹层与按钮的逐像素规格集中放在这里，
// Watch / Read / PlaceManager / Crop 四页共用，避免每页各写一份漂移。
// 规格来源：GlassSheet 面板（边距 12/14、内边距 20/10/20/18、把手 38×5、
// 标题 19 粗、正文 13.5 secondary 行高 1.28、按钮行高 52 按钮 48 间距 16）、
// primary/secondary/dangerButton（高 48、圆角 14、字号 14/13/13、
// 禁用底 disabledFill 且文字色不变）、pressScale（默认 0.97，文字动作 0.96）。

extension Theme.Palette {
    /// 安卓 accent.soft：深色 alpha46，浅色 alpha36
    var androidAccentSoft: Color { accent.opacity(isLight ? 36.0 / 255 : 46.0 / 255) }
    /// 安卓 glass.disabledFill
    var androidDisabledFill: Color {
        isLight ? textSecondary.opacity(34.0 / 255) : rgbA(139, 160, 157, 42)
    }
    /// 安卓 text.hint
    var androidHint: Color { isLight ? textSecondary.opacity(155.0 / 255) : Theme.rgb(178, 199, 203) }
    /// 安卓 glassPanelSheet：strongSurfaceTint 底色压到 alpha232（顶）/214（底）
    var androidSheetTop: Color { (isLight ? Color.white : Theme.rgb(9, 22, 26)).opacity(232.0 / 255) }
    var androidSheetBottom: Color { (isLight ? Color.white : Theme.rgb(9, 22, 26)).opacity(214.0 / 255) }
}

/// 安卓 pressScale：按下 90ms 缩到 scale，松手弹簧归位（SwiftUI 用同曲线近似）
struct GlassPressStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.easeOut(duration: 0.09), value: configuration.isPressed)
    }
}

enum AndroidButtonKind { case primary, secondary, danger }

/// 安卓 primaryButton / secondaryButton / dangerButton 逐项对齐：
/// 圆角 14、左右内边距 14/12/12、字号 14/13/13 常规字重、单行截断、
/// 禁用时只换 disabledFill 底、文字色不变（不用整体透明度）、按压 0.97。
struct AndroidButton: View {
    var title: String
    var kind: AndroidButtonKind = .primary
    var height: CGFloat = 48
    var fontSize: CGFloat? = nil
    var enabled: Bool = true
    var fillsWidth: Bool = true
    var width: CGFloat? = nil
    var action: () -> Void
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        let p = theme.palette
        return Button(action: action) {
            Text(title)
                .font(.system(size: fontSize ?? (kind == .primary ? 14 : 13)))
                .lineLimit(1)
                .padding(.horizontal, kind == .primary ? 14 : 12)
                .frame(width: width)
                .frame(maxWidth: fillsWidth ? .infinity : nil)
                .frame(height: height)
                .foregroundStyle(foreground(p))
                .background(background(p))
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .disabled(!enabled)
        .buttonStyle(GlassPressStyle())
    }
    private func foreground(_ p: Theme.Palette) -> Color {
        switch kind {
        case .primary: return p.onAccent
        case .secondary: return p.textPrimary
        case .danger: return Theme.statusToneColors(3).text
        }
    }
    @ViewBuilder private func background(_ p: Theme.Palette) -> some View {
        if !enabled {
            GlassSurfaceBackground(cornerRadius: 14, tint: p.androidDisabledFill)
        } else {
            switch kind {
            case .primary:
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [p.accent, p.accentGradientEnd],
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

/// 安卓 iconButton：圆角 14、fillSubtle、图标 textPrimary、按压 0.97。
/// 布局尺寸由调用方定（安卓默认 48，一起看顶栏压到 42）。
struct AndroidIconButton: View {
    var systemImage: String
    var label: String
    var size: CGFloat = 48
    var action: () -> Void
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(theme.palette.textPrimary)
                .frame(width: size, height: size)
                .background(GlassSurfaceBackground(cornerRadius: 14,
                                                   tint: theme.palette.glassFillSubtle))
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .accessibilityLabel(label)
        .buttonStyle(GlassPressStyle())
    }
}

/// 安卓文字动作（NativeReadActivity.textAction 等）：默认 13 粗 accentStrong、
/// 内边距 11/7、按压 0.96；各调用点按安卓原值覆盖字号/颜色/内边距。
struct AndroidTextAction: View {
    var title: String
    var fontSize: CGFloat = 13
    var bold: Bool = true
    var color: Color? = nil
    var padding: EdgeInsets = EdgeInsets(top: 7, leading: 11, bottom: 7, trailing: 11)
    var pressScale: CGFloat = 0.96
    var fillsWidth: Bool = false
    var action: () -> Void
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: fontSize, weight: bold ? .bold : .regular))
                .lineLimit(1)
                .foregroundStyle(color ?? theme.palette.accentStrong)
                .padding(padding)
                .frame(maxWidth: fillsWidth ? .infinity : nil)
                .contentShape(Rectangle())
        }
        .buttonStyle(GlassPressStyle(scale: pressScale))
    }
}

/// 安卓一起读发送钮：纯色 accent（非渐变）、圆角 14、13 粗 onAccent、按压 0.96。
/// 安卓无禁用态（空输入点击直接忽略），调用方在 action 里守卫。
struct AndroidSendChip: View {
    var title: String = "发送"
    var horizontalPadding: CGFloat = 14
    var verticalPadding: CGFloat = 10
    var action: () -> Void
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .lineLimit(1)
                .foregroundStyle(theme.palette.onAccent)
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
                .background(theme.palette.accent,
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(GlassPressStyle(scale: 0.96))
    }
}

/// 安卓 glassEditText：高 48（可压到 44）、左右 14、圆角 12、fillSubtle、
/// 14 号字、hint 色、聚焦描边 strokeStrong。
struct AndroidTextField: View {
    var hint: String
    @Binding var text: String
    var height: CGFloat = 48
    var externalFocus: FocusState<Bool>.Binding? = nil
    @ObservedObject var theme = ThemeStore.shared
    @FocusState private var focused: Bool
    var body: some View {
        TextField(text: $text,
                  prompt: Text(hint).foregroundColor(theme.palette.androidHint)) {
            Text(hint)
        }
        .font(.system(size: 14))
        .foregroundStyle(theme.palette.textPrimary)
        .tint(theme.palette.accentStrong)
        .padding(.horizontal, 14)
        .frame(height: height)
        .background(GlassSurfaceBackground(
            cornerRadius: 12, tint: theme.palette.glassFillSubtle,
            stroke: focused ? theme.palette.glassStrokeStrong : nil))
        .focused(externalFocus ?? $focused)
    }
}

/// 安卓 GlassSheet 面板本体：浮动边距左右 12 / 底 14、圆角 26、
/// 内边距 20/10/20/18、把手 38×5 圆角 3（secondary alpha110，上 4 下 10）、
/// 底色 glassPanelSheet 近不透明强表面渐变 + 玻璃描边 + 顶部高光。
struct GlassSheetPanel<Content: View>: View {
    @ViewBuilder var content: Content
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        let p = theme.palette
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(spacing: 0) {
            Capsule()
                .fill(p.textSecondary.opacity(110.0 / 255))
                .frame(width: 38, height: 5)
                .padding(.top, 4)
                .padding(.bottom, 10)
            content
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 18)
        .frame(maxWidth: 640)
        .background(
            ZStack {
                shape.fill(LinearGradient(colors: [p.androidSheetTop, p.androidSheetBottom],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                VStack(spacing: 0) {
                    LinearGradient(colors: [p.glassHighlight, .clear],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 28)
                    Spacer(minLength: 0)
                }
                .clipShape(shape)
                shape.strokeBorder(p.glassStroke, lineWidth: 1)
            }
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}

/// GlassSheet.title：19 粗 textPrimary，下距 8
struct GlassSheetTitle: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: 19, weight: .bold))
            .foregroundStyle(Theme.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 8)
    }
}

/// GlassSheet.message：13.5 secondary，行高 1.28，下距 10
struct GlassSheetMessage: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13.5))
            .foregroundStyle(Theme.textSecondary)
            .lineSpacing(13.5 * 0.28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 10)
    }
}

/// GlassSheet 按钮行：高 52（上内边距 6 + 按钮 48），等宽、间距 16
struct GlassSheetButtonRow<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 16) { content }
            .padding(.top, 6)
    }
}

extension View {
    /// GlassSheet 呈现：内容高定档 + 可拉到全屏，隐藏系统把手与底色，
    /// 面板自带浮动边距与把手；压暗由系统 sheet 蒙层负责。
    func androidGlassSheetPresentation(height: CGFloat) -> some View {
        self.presentationDetents([.height(height), .large])
            .presentationDragIndicator(.hidden)
            .presentationBackground(.clear)
    }
}

// MARK: - 地点管理（PlaceManagerActivity.kt）

struct PlaceManagerView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store = PlaceStore.shared
    @ObservedObject var theme = ThemeStore.shared
    @State private var editing: PlaceRecord?
    @State private var deleting: PlaceRecord?
    @State private var appeared = false
    var body: some View {
        ZStack {
            GlassBackground()
            // 安卓页边距 20/12/20/16；页眉、说明、汇总卡固定，只有列表滚动
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    AndroidButton(title: "返回", kind: .secondary, height: 44,
                                  fillsWidth: false, width: 78) { dismiss() }
                    Text("地点管理")
                        .font(.system(size: 23, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.leading, 12)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                Text("地点中心与识别半径只保存在本机。实时距离只基于本次前台位置共享，不会将历史位置长期保留。")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                    .lineSpacing(12 * 0.18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
                // 汇总卡：accent alpha64 染色、圆角 20、内边距 16/14
                VStack(alignment: .leading, spacing: 0) {
                    Text("已保存地点")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.textTertiary)
                    Text("在位置页标记当前位置后，会显示在这里")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.top, 5)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GlassSurfaceBackground(
                    tint: theme.palette.accent.opacity(64.0 / 255)))
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        if store.places.isEmpty {
                            emptyState
                        } else {
                            Text("已保存 \(store.places.count) 个地点 · 当前位置由 GPS 自动匹配")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Theme.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.leading, 2)
                                .padding(.top, 4)
                                .padding(.bottom, 8)
                            ForEach(Array(store.places.enumerated()), id: \.element.id) { index, place in
                                placeCard(place)
                                    .padding(.top, 10)
                                    // 安卓 staggerChildren：上浮 14、间隔 40ms、240ms
                                    .opacity(appeared ? 1 : 0)
                                    .offset(y: appeared ? 0 : 14)
                                    .animation(.easeOut(duration: 0.24)
                                        .delay(Double(min(index, 9)) * 0.04), value: appeared)
                            }
                        }
                    }
                    .padding(.top, 10)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
        .onAppear { appeared = true }
        .sheet(item: $editing) { place in
            EditPlaceView(place: place)
                .androidGlassSheetPresentation(height: 392)
        }
        .sheet(isPresented: Binding(
            get: { deleting != nil },
            set: { if !$0 { deleting = nil } })) {
            if let place = deleting {
                GlassSheetPanel {
                    GlassSheetTitle(text: "删除\(place.name)？")
                    GlassSheetMessage(text: "只删除本机保存的地点中心与识别半径，不会撤销当前已发送的位置。")
                    GlassSheetButtonRow {
                        AndroidButton(title: "取消", kind: .secondary) { deleting = nil }
                        // 安卓 positiveButton 是 primary 渐变，不是危险红
                        AndroidButton(title: "删除") {
                            store.places.removeAll { $0.id == place.id }
                            store.savePlaces()
                            deleting = nil
                        }
                    }
                }
                .androidGlassSheetPresentation(height: 224)
            }
        }
    }

    /// 安卓空状态：无卡片底，居中列，内边距 20/32/20/20
    private var emptyState: some View {
        VStack(spacing: 0) {
            Text("还没有标记地点")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.center)
            Text("先在位置页开启前台位置共享，再将当前位置保存为家、公司或自定义地点。")
                .font(.system(size: 13))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(13 * 0.2)
                .padding(.top, 8)
                .padding(.bottom, 16)
            AndroidButton(title: "返回位置页", height: 50) { dismiss() }
        }
        .padding(.horizontal, 20)
        .padding(.top, 32)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 14)
        .animation(.easeOut(duration: 0.24), value: appeared)
    }

    private func placeCard(_ place: PlaceRecord) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(place.name)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Text(details(place))
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
                .padding(.bottom, 10)
            // 安卓 row()：等宽、间距 8、外侧各留 4；编辑/删除都是 secondary 高 44
            HStack(spacing: 8) {
                AndroidButton(title: "编辑", kind: .secondary, height: 44) { editing = place }
                AndroidButton(title: "删除", kind: .secondary, height: 44) { deleting = place }
            }
            .padding(.horizontal, 4)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GlassSurfaceBackground())
    }

    func details(_ p: PlaceRecord) -> String {
        var lines = ["\(p.kindLabel) · 识别半径 \(p.radiusMeters) 米"]
        if !p.parentName.isEmpty || !p.aliases.isEmpty {
            lines.append([p.parentName.isEmpty ? "" : "位于 \(p.parentName)",
                          p.aliases.isEmpty ? "" : "别名 \(p.aliases.joined(separator: "、"))"]
                .filter { !$0.isEmpty }.joined(separator: " · "))
        }
        lines.append(String(format: "坐标 %.6f, %.6f", p.latitude, p.longitude))
        if let d = store.distance(to: p) {
            lines.append(d <= Double(p.radiusMeters)
                ? "当前位置：已在范围内（距中心 \(PlaceStore.distanceText(d))）"
                : "距当前位置 \(PlaceStore.distanceText(d))（范围外）")
        } else { lines.append("暂无本次前台定位，开启位置共享后显示距离") }
        return lines.joined(separator: "\n")
    }
}

/// 编辑地点弹层：GlassSheet + 四个 glassEditText（高 48、间距 10）
struct EditPlaceView: View {
    var place: PlaceRecord
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""; @State private var radius = ""
    @State private var aliases = ""; @State private var parent = ""
    var body: some View {
        GlassSheetPanel {
            GlassSheetTitle(text: "编辑地点")
            VStack(spacing: 10) {
                AndroidTextField(hint: "地点名称", text: $name)
                AndroidTextField(hint: "识别半径（米）", text: $radius)
                    .keyboardType(.numberPad)
                AndroidTextField(hint: "别名，用逗号分隔，例如 单位、办公室", text: $aliases)
                AndroidTextField(hint: "上级地点，例如 科技园、公司", text: $parent)
            }
            GlassSheetButtonRow {
                AndroidButton(title: "取消", kind: .secondary) { dismiss() }
                AndroidButton(title: "保存") { save() }
            }
        }
        .onAppear {
            name = place.name; radius = "\(place.radiusMeters)"
            aliases = place.aliases.joined(separator: "、"); parent = place.parentName
        }
    }
    func save() {
        let trimmed = String(name.trimmingCharacters(in: .whitespaces).prefix(40))
        guard !trimmed.isEmpty else { return }
        var updated = place
        updated.name = trimmed
        updated.radiusMeters = min(max(Int(radius) ?? place.radiusMeters, 20), 5000)
        updated.kind = trimmed == "家" ? "home" : trimmed == "公司" ? "work" : "custom"
        var seen = Set<String>()
        updated.aliases = aliases.split(whereSeparator: { ",，、".contains($0) })
            .map { String($0.trimmingCharacters(in: .whitespaces).prefix(40)) }
            .filter { !$0.isEmpty && $0 != trimmed && seen.insert($0).inserted }
            .prefix(8).map { $0 }
        updated.parentName = String(parent.trimmingCharacters(in: .whitespaces).prefix(40))
        if let i = PlaceStore.shared.places.firstIndex(where: { $0.id == place.id }) {
            PlaceStore.shared.places[i] = updated
            PlaceStore.shared.savePlaces()
        }
        dismiss()
    }
}

// MARK: - 隐私与数据说明（PrivacyActivity.kt）

struct PrivacyView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        ZStack {
            GlassBackground()
            VStack(spacing: 0) {
                // 工具栏高 56：内边距 4/4/12/4，strongSurfaceTint 玻璃面板圆角 20，
                // 返回 iconButton 48，标题 16 粗左距 8
                HStack(spacing: 0) {
                    AndroidIconButton(systemImage: "arrow.left", label: "返回", size: 48) {
                        dismiss()
                    }
                    Text("隐私与数据说明")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.leading, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, 4)
                .padding(.top, 4)
                .padding(.trailing, 12)
                .padding(.bottom, 4)
                .frame(height: 56)
                .background(GlassSurfaceBackground(
                    tint: theme.palette.strongSurfaceTint(strength: theme.glassStrength)))
                ScrollView(showsIndicators: false) {
                    Text(Self.text)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textSecondary)
                        // 安卓 setLineSpacing(3dp, 1.15)
                        .lineSpacing(3 + 14 * 0.15)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.top, 20)
                        .padding(.bottom, 28)
                }
            }
        }
    }
    static let text = """
    手机陪伴终端只连接你自行配置的 AstrBot 服务，不接入广告、统计、支付或第三方账号 SDK。

    位置
    可主动选择前台共享或持续共享。持续共享在 iOS 上使用后台定位（需「始终」权限），系统会显示定位指示；位置、精度、采集时间和稳定命中地点发送给你的服务。地点中心、名称、别名、上级地点与识别半径保存在本机，可在地点管理页查看、编辑和删除。定位精度不足或仍在边界确认时不会写入到达记忆。关闭开关会停止并撤销当前定位。

    视频通话
    视频通话使用原生相机预览、按住说话或持续聆听、字幕与 Bot 音频播放，通过 Together Companion 安全房间协议连接；摄像头和麦克风只在你主动开启时申请，持续聆听仅在通话页位于前台时录音。镜头开启时每 5 秒发送一帧画面给你的服务。

    一起看
    一起看使用原生播放器，可打开视频链接或本地视频。本地原文件不会上传，只同步片名和播放状态。

    令牌
    会话令牌与配对令牌保存在 iOS 钥匙串中，正常使用无需重复填写。

    能力边界
    iOS 版不包含屏幕共享与手机活动摘要（系统不开放相应能力），设置页保留占位说明；不包含短信、通讯录、无障碍、支付或隐蔽后台自启动能力。
    """
}
