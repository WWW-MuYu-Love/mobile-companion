import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var theme = ThemeStore.shared
    @ObservedObject var loc = LocationManager.shared
    @ObservedObject var store = PlaceStore.shared
    @State private var expanded = false
    @State private var baseUrl = GatewayClient.shared.baseUrl
    @State private var pairingToken = ""
    @State private var userId = GatewayClient.shared.userId
    @State private var busy = false
    @State private var showHelp = false
    @State private var showTheme = false
    @State private var showBackground = false
    @State private var showPrivacy = false
    @State private var showPlaces = false
    @State private var editName = false
    @State private var confirmDisconnect = false
    @State private var pickAvatar = false
    @State private var cropImage: UIImage?
    @AppStorage("activity_share_enabled") private var activityShare = false
    @AppStorage("activity_privacy_mode") private var activityPrivacy = true

    var body: some View {
        ScrollView {
            // 安卓 buildSettingsPage：左右 22、上 24、下 132，组标题 settingsGroupLabel
            VStack(spacing: 0) {
                PageHeader(title: "设置",
                           subtitle: "星愿 v0.2.0 · \(app.paired ? "已连接" : "尚未连接")")
                connectionCard
                SettingsGroupLabel(title: "陪伴")
                companionCard
                SettingsGroupLabel(title: "外观")
                appearanceCard
                SettingsGroupLabel(title: "功能")
                locationCard
                activityCard
                SettingsGroupLabel(title: "关于")
                aboutCard
            }
            .padding(.horizontal, 22).padding(.top, 24).padding(.bottom, 132)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $showHelp) { ConnectionHelpView() }
        .sheet(isPresented: $showTheme) { ThemePickerView() }
        .sheet(isPresented: $showBackground) { BackgroundPickerView() }
        .sheet(isPresented: $showPrivacy) { PrivacyView() }
        .sheet(isPresented: $showPlaces) { PlaceManagerView() }
        .sheet(isPresented: $editName) { EditNameView() }
        .sheet(isPresented: $pickAvatar) {
            PhotoPicker { img in cropImage = img }
        }
        .fullScreenCover(item: Binding(get: { cropImage.map { CropItem(image: $0) } },
                                       set: { cropImage = $0?.image })) { item in
            CropView(image: item.image, circular: true) { data in
                theme.avatarData = data; app.showToast("头像已更新")
            }
        }
        .sheet(isPresented: $confirmDisconnect) {
            GlassSheetContainer(
                title: "断开并清除？",
                messages: ["将停止位置共享，尝试关闭服务端会话，并清除本机令牌、地址、用户 ID 和设备标识。"]
            ) {
                EmptyView()
            } buttons: {
                HStack(spacing: 16) {
                    AlignedGlassButton(title: "取消", style: .secondary) { confirmDisconnect = false }
                    AlignedGlassButton(title: "清除") { disconnect(); confirmDisconnect = false }
                }
            }
        }
    }

    // 连接状态卡：accent soft 底 + strokeStrong 描边，内边距 14/13（安卓 buildConnectionStatusCard）
    var connectionCard: some View {
        GlassCard(padding: 0, tint: Theme.accent.opacity(theme.isLight ? 36.0 / 255 : 46.0 / 255),
                  stroke: theme.palette.glassStrokeStrong) {
            VStack(alignment: .leading, spacing: 0) {
                Button { withAnimation { expanded.toggle() } } label: {
                    HStack(spacing: 0) {
                        Circle().fill(app.paired ? Theme.ok : Theme.textTertiary.opacity(110.0 / 200))
                            .frame(width: 9, height: 9)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.paired ? "已连接 · \(GatewayClient.shared.userId)" : "尚未连接")
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundStyle(Theme.textPrimary)
                            Text(baseUrl.isEmpty ? "还没有填写网关地址" : baseUrl)
                                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        }.padding(.leading, 11)
                        Spacer()
                        Text("›").font(.system(size: 20)).foregroundStyle(Theme.textSecondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(AndroidPressScale(scale: 0.985))
                if expanded {
                    VStack(spacing: 0) {
                        TextField("例如 http://电脑组网 IP:6322", text: $baseUrl)
                            .keyboardType(.URL).autocapitalization(.none).glassField()
                            .padding(.top, 12)
                        SecureField("重新配对时填写新令牌", text: $pairingToken).glassField()
                            .padding(.top, 10)
                        TextField("AstrBot 用户 ID", text: $userId)
                            .autocapitalization(.none).glassField()
                            .padding(.top, 10)
                        Text(app.connectionText).font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 12).padding(.bottom, 8)
                        AlignedGlassButton(title: busy ? "正在配对…" : app.paired ? "使用新令牌重新配对" : "配对并同步",
                                           enabled: !busy, height: 50) { pair() }
                    }
                }
                Button { showHelp = true } label: {
                    Text("连不上？查看排查步骤")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.accentStrong)
                }
                .buttonStyle(AndroidPressScale(scale: 0.97))
                .padding(.top, 12).padding(.bottom, 2)
            }
            .padding(.horizontal, 14).padding(.vertical, 13)
        }
    }
    // 陪伴形象卡：glassPanel，内边距 18/8/18/16，内含 sectionLabel（安卓 buildCompanionCard）
    var companionCard: some View {
        GlassCard(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel(title: "陪伴形象")
                HStack(spacing: 0) {
                    Button { editName = true } label: {
                        HStack(spacing: 14) {
                            AvatarView(size: 52)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(app.botName).font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(Theme.textPrimary)
                                Text(app.paired ? app.nameSource : "配对后可与陪伴插件同步")
                                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                                    .multilineTextAlignment(.leading)
                            }
                        }.contentShape(Rectangle())
                    }.buttonStyle(AndroidPressScale(scale: 0.98, rippleRadius: 12))
                    Spacer()
                    Button { pickAvatar = true } label: {
                        Text("换头像").font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Theme.accentStrong)
                            .padding(.horizontal, 11).padding(.vertical, 7)
                    }.buttonStyle(AndroidPressScale(scale: 0.96))
                }
                .padding(12)
                if theme.avatarData != nil {
                    AlignedGlassButton(title: "清除本机设置", style: .secondary) {
                        theme.avatarData = nil
                        app.showToast("已清除本机设置，回到陪伴插件配置")
                        Task { await app.refreshStatus() }
                    }.padding(.top, 4)
                }
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 16)
        }
    }
    var appearanceCard: some View {
        SettingsCard { VStack(spacing: 0) {
            Button { showTheme = true } label: {
                HStack(spacing: 0) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(LinearGradient(colors: [theme.palette.bg[1], theme.palette.bg[0],
                                                      theme.palette.accent],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(theme.palette.strokeRgb.opacity(60.0 / 255), lineWidth: 1))
                        .frame(width: 28, height: 28)
                    Text("主题 · \(themeLabel) · \(theme.isLight ? "浅色" : "深色")")
                        .font(.system(size: 14.5)).foregroundStyle(Theme.textPrimary)
                        .padding(.leading, 12)
                    Spacer()
                    Text("›").font(.system(size: 20)).foregroundStyle(Theme.textSecondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(minHeight: 52).contentShape(Rectangle())
            }.buttonStyle(AndroidPressScale(scale: 0.985, rippleRadius: 12))
            Button { showBackground = true } label: {
                HStack(spacing: 0) {
                    Text("日间 / 夜间背景").font(.system(size: 14.5))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text("\(theme.wallpaperLight != nil ? "日间已设置" : "日间默认") · \(theme.wallpaperDark != nil ? "夜间已设置" : "夜间默认")")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                        .padding(.trailing, 10)
                    Text("›").font(.system(size: 20)).foregroundStyle(Theme.textSecondary)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(minHeight: 52).contentShape(Rectangle())
            }.buttonStyle(AndroidPressScale(scale: 0.985, rippleRadius: 12))
            HStack(spacing: 0) {
                Text("明暗").font(.system(size: 14.5)).foregroundStyle(Theme.textPrimary)
                Spacer()
                ModeChips(mode: $theme.mode)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(minHeight: 52)
            HStack(spacing: 0) {
                Text("玻璃质感").font(.system(size: 14.5)).foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("\(Int(theme.glassStrength))%").font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.trailing, 10)
                Slider(value: $theme.glassStrength, in: 28...82)
                    .frame(width: 96)
                    .tint(Theme.accent)
                    .accessibilityLabel("调节玻璃质感，同时影响磨砂模糊强度与面板通透度")
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(minHeight: 52)
        } }
    }
    var themeLabel: String {
        let i = Theme.styleKeys.firstIndex(of: theme.style) ?? 0
        return Theme.styleLabels[i]
    }
    // 功能卡：位置共享开关行 + 活动备注 + 常用地点（安卓 locationCard + locationShareCard）
    var locationCard: some View {
        SettingsCard { VStack(spacing: 0) {
            GlassCard(padding: 0) { VStack(spacing: 0) {
                switchRow(title: "前台共享位置",
                          subtitle: loc.continuousSharing ? "持续共享运行中 · 前台与后台均在上报"
                              : "应用打开期间向 Bot 上报当前位置",
                          isOn: Binding(get: { loc.foregroundSharing },
                                        set: { loc.setForeground($0) }),
                          disabled: loc.continuousSharing)
                Rectangle().fill(theme.palette.strokeRgb.opacity(34.0 / 255))
                    .frame(height: 1)
                switchRow(title: "持续共享位置",
                          subtitle: "开启后前台与后台都会上报，可随时停止",
                          isOn: Binding(get: { loc.continuousSharing },
                                        set: { loc.setContinuous($0) }),
                          disabled: false)
            }
            .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 14)
            }
            SectionLabel(title: "活动备注")
            TextField("例如 开会中（不参与位置判断）", text: $store.customNote).glassField()
                .padding(.bottom, 10)
            SettingsRow(title: "常用地点", subtitle: "管理记住的地点与别名",
                        icon: "location.fill", iconTint: Theme.rgb(120, 170, 224)) {
                showPlaces = true
            }
        } }
    }
    func switchRow(title: String, subtitle: String, isOn: Binding<Bool>,
                   disabled: Bool) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Text(subtitle).font(.system(size: 11.5))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.leading)
            }
            Spacer()
            AndroidSwitch(isOn: isOn, disabled: disabled, label: title)
        }
        .padding(.vertical, 10)
    }
    var activityCard: some View {
        SettingsCard { VStack(spacing: 0) {
            SettingsRow(title: "手机活动摘要",
                        subtitle: activityShare
                            ? "iOS 不开放使用情况访问，无法上报应用摘要（占位）"
                            : "默认关闭；不读取截图、窗口标题或消息内容",
                        icon: "chart.bar.fill", iconTint: Theme.accentStrong,
                        chevron: false) {
                AndroidSwitch(isOn: $activityShare, label: "手机活动摘要").padding(.leading, 10)
            }
            SettingsRow(title: "活动摘要隐私模式",
                        subtitle: "开启时敏感应用匿名；关闭后上报完整应用名称和标识",
                        icon: "lock.fill", iconTint: Theme.accentStrong.opacity(200.0 / 255),
                        chevron: false) {
                AndroidSwitch(isOn: $activityPrivacy, label: "活动摘要隐私模式").padding(.leading, 10)
            }
            SettingsRow(title: "屏幕共享",
                        subtitle: "iOS 版不支持手机屏幕共享（占位）",
                        icon: "rectangle.on.rectangle", iconTint: Theme.accentStrong,
                        chevron: false) { EmptyView() }
        } }
    }
    var aboutCard: some View {
        SettingsCard { VStack(spacing: 0) {
            Text("摄像头和麦克风仅由内置视频通话页按需申请；位置仅在前台手动共享。")
                .font(.system(size: 11)).foregroundStyle(Theme.textTertiary)
                .lineSpacing(2.2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 8)
            SettingsRow(title: "隐私与数据说明",
                        subtitle: "查看收集了什么、存在哪里、保留多久",
                        icon: "chart.bar.fill", iconTint: Theme.accentStrong) {
                showPrivacy = true
            }
            SettingsRow(title: "版本", value: "0.2.0 · 2026.12", chevron: false) { EmptyView() }
            SettingsRow(title: "断开配对并清除数据",
                        subtitle: "清除本机保存的连接与令牌，需要重新配对",
                        danger: true, chevron: false) {
                confirmDisconnect = true
            }
        } }
    }
    func pair() {
        busy = true
        Task {
            let health = await GatewayClient.shared.health(base: baseUrl)
            guard health.success else {
                busy = false; app.connectionText = "网关检查失败：\(health.message)"; return
            }
            let r = await GatewayClient.shared.pair(base: baseUrl, pairing: pairingToken,
                                                    requestedUserId: userId)
            busy = false
            if r.success {
                pairingToken = ""
                app.connectionText = "已配对 · \(GatewayClient.shared.userId)"
                app.paired = true
                await app.refreshStatus()
            } else {
                app.connectionText = r.statusCode == 401
                    ? "配对令牌无效，请从 Reality Companion 配置页重新复制" : r.message
            }
        }
    }
    func disconnect() {
        loc.setForeground(false); loc.setContinuous(false)
        Task {
            _ = await GatewayClient.shared.closeSession()
            GatewayClient.shared.clearLocalSession()
            baseUrl = ""; pairingToken = ""; userId = ""
            activityShare = false
            app.paired = false; app.connected = false
            app.homeStatus = "未连接"; app.homeStatusTone = 0
            app.connectionText = "本机配对数据已清除"
        }
    }
}

struct CropItem: Identifiable { let id = UUID(); var image: UIImage }

struct EditNameView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    var body: some View {
        // 安卓 editCompanionName：GlassSheet 标题 + 输入框，negative 取消 + positive 保存
        GlassSheetContainer(title: "修改称呼") {
            TextField("给 TA 起个名字", text: $name).glassField()
        } buttons: {
            HStack(spacing: 16) {
                AlignedGlassButton(title: "取消", style: .secondary) { dismiss() }
                AlignedGlassButton(title: "保存") { save() }
            }
        }
        .onAppear { name = app.botName }
    }
    func save() {
        let trimmed = String(name.trimmingCharacters(in: .whitespaces).prefix(12))
        guard !trimmed.isEmpty else { app.showToast("名字不能为空"); return }
        app.botName = trimmed
        guard app.paired else {
            app.nameSource = "仅本机生效 · 连上后以插件配置为准"
            app.showToast("还没配对，仅在本机生效"); dismiss(); return
        }
        Task {
            let r = await GatewayClient.shared.savePersona(name: trimmed)
            if r.success {
                app.nameSource = "来自陪伴插件 · Bot 对话里也是这个名字"
                app.showToast("已同步到陪伴插件")
            } else {
                app.nameSource = "仅本机生效 · 连上后以插件配置为准"
                app.showToast(r.message.isEmpty ? "同步失败，已只存在本机" : r.message)
            }
            dismiss()
        }
    }
}

struct ThemePickerView: View {
    @ObservedObject var theme = ThemeStore.shared
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        // 安卓 chooseTheme：明暗行（13 粗 secondary，下距 6）+ 主题行
        // （padding 10、色板 30 圆角 15、名 15、提示 11 tertiary、选中圆点 10），
        // 行无卡底；negative 完成。
        GlassSheetContainer(title: "选择主题") {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Text("明暗").font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    ModeChips(mode: $theme.mode)
                }.padding(.bottom, 6)
                ForEach(Array(Theme.styleKeys.enumerated()), id: \.offset) { i, key in
                    let p = Theme.palette(style: key, light: theme.mode == "light" && Theme.lightCapable.contains(key))
                    Button { theme.style = key } label: {
                        HStack(spacing: 0) {
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .fill(LinearGradient(colors: p.bg,
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .strokeBorder(p.strokeRgb.opacity(90.0 / 255), lineWidth: 1))
                                .frame(width: 30, height: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Theme.styleLabels[i])
                                    .font(.system(size: 15, weight: theme.style == key ? .bold : .regular))
                                    .foregroundStyle(Theme.textPrimary)
                                if theme.mode == "light" && !Theme.lightCapable.contains(key) {
                                    Text("该主题暂只有深色").font(.system(size: 11))
                                        .foregroundStyle(Theme.textTertiary)
                                }
                            }.padding(.leading, 14)
                            Spacer()
                            Circle().fill(theme.style == key ? p.accent : Color.clear)
                                .frame(width: 10, height: 10)
                        }
                        .padding(10)
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        } buttons: {
            AlignedGlassButton(title: "完成", style: .secondary) { dismiss() }
                .padding(.trailing, 8)
        }
    }
}

struct BackgroundPickerView: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var theme = ThemeStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var pickingLight: Bool?
    @State private var crop: (UIImage, Bool)?
    var body: some View {
        // 安卓 chooseBackgrounds：message + 两行（padding 上下 7、无卡底，
        // 标题 14.5、副 11.5 secondary、选择/恢复 secondary 高 44 wrap 宽），negative 完成。
        GlassSheetContainer(
            title: "自定义背景",
            messages: ["为日间和夜间模式分别选择图片。图片只保存在本机，失效或无法读取时会自动回到主题渐变。"]
        ) {
            VStack(spacing: 0) {
                row(light: true)
                row(light: false)
            }
        } buttons: {
            AlignedGlassButton(title: "完成", style: .secondary) { dismiss() }
                .padding(.trailing, 8)
        }
        .sheet(isPresented: Binding(get: { pickingLight != nil },
                                     set: { if !$0 { pickingLight = nil } })) {
            PhotoPicker { img in crop = (img, pickingLight ?? false) }
        }
        .fullScreenCover(isPresented: Binding(get: { crop != nil },
                                              set: { if !$0 { crop = nil } })) {
            if let crop {
                CropView(image: crop.0, circular: false) { data in
                    if crop.1 { theme.wallpaperLight = data } else { theme.wallpaperDark = data }
                    app.showToast(crop.1 ? "日间背景已更新" : "夜间背景已更新")
                }
            }
        }
    }
    func row(light: Bool) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(light ? "日间背景" : "夜间背景").font(.system(size: 14.5))
                    .foregroundStyle(Theme.textPrimary)
                Text((light ? theme.wallpaperLight : theme.wallpaperDark) != nil
                     ? "已使用自定义图片" : "跟随主题渐变")
                    .font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            AlignedGlassButton(title: "选择", style: .secondary, height: 44, expands: false) {
                pickingLight = light
            }
            AlignedGlassButton(title: "恢复", style: .secondary, height: 44, expands: false) {
                if light { theme.wallpaperLight = nil } else { theme.wallpaperDark = nil }
            }
        }.padding(.vertical, 7)
    }
}

/// 安卓 settingsRow：图标徽章 28 圆角 9 / 标题 14.5 / 副标题 10.5 tertiary /
/// 值 12.5 secondary / 箭头 20 secondary alpha160，行高 52（有副标题 58），
/// 内边距 12/8。control 槽放开关等控件。
struct SettingsRow<Control: View>: View {
    var title: String
    var subtitle: String = ""
    var value: String = ""
    var icon: String? = nil
    var iconTint: Color? = nil
    var danger: Bool = false
    var chevron: Bool = true
    var action: (() -> Void)? = nil
    @ViewBuilder var control: Control
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        let row = HStack(spacing: 0) {
            if let icon {
                let tint = iconTint ?? Theme.accentStrong
                Image(systemName: icon).font(.system(size: 18))
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .background(tint.opacity(theme.isLight ? 42.0 / 255 : 48.0 / 255),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14.5, weight: danger ? .bold : .regular))
                    .foregroundStyle(danger ? Theme.error : Theme.textPrimary)
                    .lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 10.5))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(2).lineSpacing(1.6)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(.leading, icon == nil ? 0 : 12)
            Spacer(minLength: 0)
            if !value.isEmpty {
                Text(value).font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.leading, 8)
            }
            control
            if chevron {
                Text("›").font(.system(size: 20))
                    .foregroundStyle(Theme.textSecondary.opacity(160.0 / 255))
                    .padding(.leading, 6)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(minHeight: subtitle.isEmpty ? 52 : 58)
        .contentShape(Rectangle())
        Group {
            if let action {
                Button(action: action) { row }.buttonStyle(AndroidPressScale(scale: 0.985, rippleRadius: 12))
            } else {
                row
            }
        }
    }
}

extension SettingsRow where Control == EmptyView {
    init(title: String, subtitle: String = "", value: String = "",
         icon: String? = nil, iconTint: Color? = nil, danger: Bool = false,
         chevron: Bool = true, action: @escaping () -> Void) {
        self.init(title: title, subtitle: subtitle, value: value, icon: icon,
                  iconTint: iconTint, danger: danger, chevron: chevron,
                  action: action) { EmptyView() }
    }
}

/// 安卓 modeSwitchRow：深色/浅色分段胶囊，每片 marginStart 6、padding 18/8、
/// 圆角 28；选中 accent.soft（深 46 / 浅 36）+ strokeStrong，未选中 fillSubtle + stroke，
/// 字 13，选中粗 accentStrong、未选中 secondary。无按压缩放。
struct ModeChips: View {
    @Binding var mode: String
    @ObservedObject var theme = ThemeStore.shared
    var body: some View {
        HStack(spacing: 0) {
            chip("dark", "深色")
            chip("light", "浅色")
        }
    }
    func chip(_ value: String, _ label: String) -> some View {
        let selected = mode == value
        let p = theme.palette
        return Button { mode = value } label: {
            Text(label).font(.system(size: 13, weight: selected ? .bold : .regular))
                .foregroundStyle(selected ? Theme.accentStrong : Theme.textSecondary)
                .padding(.horizontal, 18).padding(.vertical, 8)
                .background(selected
                            ? Theme.accent.opacity(theme.isLight ? 36.0 / 255 : 46.0 / 255)
                            : p.glassFillSubtle,
                            in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(selected ? p.glassStrokeStrong : p.glassStroke, lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }.buttonStyle(.plain)
        .padding(.leading, 6)
    }
}
