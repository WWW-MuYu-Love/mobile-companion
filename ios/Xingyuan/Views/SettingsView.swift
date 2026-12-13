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
            VStack(spacing: 16) {
                PageHeader(title: "设置",
                           subtitle: "星愿 v0.2.0 · \(app.paired ? "已连接" : "尚未连接")")
                connectionCard
                SectionLabel(title: "陪伴")
                companionCard
                SectionLabel(title: "外观")
                appearanceCard
                SectionLabel(title: "功能")
                locationCard
                activityCard
                SectionLabel(title: "关于")
                aboutCard
            }.padding(22)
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
        .alert("断开并清除？", isPresented: $confirmDisconnect) {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) { disconnect() }
        } message: {
            Text("将停止位置共享，尝试关闭服务端会话，并清除本机令牌、地址、用户 ID 和设备标识。")
        }
    }

    var connectionCard: some View {
        GlassCard { VStack(alignment: .leading, spacing: 12) {
            Button { withAnimation { expanded.toggle() } } label: {
                HStack(spacing: 10) {
                    Circle().fill(app.paired ? Theme.ok : Color.gray).frame(width: 10, height: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.paired ? "已连接 · \(GatewayClient.shared.userId)" : "尚未连接")
                            .foregroundStyle(Theme.textPrimary).fontWeight(.semibold)
                        Text(baseUrl.isEmpty ? "还没有填写网关地址" : baseUrl)
                            .font(.footnote).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(); Text("›").foregroundStyle(Theme.textSecondary)
                }
            }
            if expanded {
                TextField("例如 http://电脑组网 IP:6322", text: $baseUrl)
                    .keyboardType(.URL).autocapitalization(.none).glassField()
                SecureField("重新配对时填写新令牌", text: $pairingToken).glassField()
                TextField("AstrBot 用户 ID", text: $userId).autocapitalization(.none).glassField()
                Text(app.connectionText).font(.footnote).foregroundStyle(Theme.textSecondary)
                GlassButton(title: busy ? "正在配对…" : app.paired ? "使用新令牌重新配对" : "配对并同步",
                            enabled: !busy) { pair() }
            }
            Button("连不上？查看排查步骤") { showHelp = true }
                .font(.footnote).foregroundStyle(Theme.accent)
        } }
    }
    var companionCard: some View {
        GlassCard { VStack(alignment: .leading, spacing: 10) {
            Text("陪伴形象").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSecondary)
            HStack(spacing: 12) {
                AvatarView(size: 52)
                Button { editName = true } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.botName).font(.headline).foregroundStyle(Theme.textPrimary)
                        Text(app.paired ? app.nameSource : "配对后可与陪伴插件同步")
                            .font(.footnote).foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer()
                Button("换头像") { pickAvatar = true }.foregroundStyle(Theme.accent)
            }
            if theme.avatarData != nil {
                GlassButton(title: "清除本机设置") {
                    theme.avatarData = nil
                    app.showToast("已清除本机设置，回到陪伴插件配置")
                    Task { await app.refreshStatus() }
                }
            }
        } }
    }
    var appearanceCard: some View {
        GlassCard { VStack(spacing: 14) {
            Button { showTheme = true } label: {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(LinearGradient(colors: theme.palette.bg + [theme.palette.accent],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 28, height: 28)
                    Text("主题 · \(themeLabel) · \(theme.isLight ? "浅色" : "深色")")
                        .foregroundStyle(Theme.textPrimary)
                    Spacer(); Text("›").foregroundStyle(Theme.textSecondary)
                }
            }
            Button { showBackground = true } label: {
                HStack {
                    Text("日间 / 夜间背景").foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text("\(theme.wallpaperLight != nil ? "日间已设置" : "日间默认") · \(theme.wallpaperDark != nil ? "夜间已设置" : "夜间默认")")
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                    Text("›").foregroundStyle(Theme.textSecondary)
                }
            }
            HStack {
                Text("明暗").foregroundStyle(Theme.textPrimary)
                Spacer()
                Picker("", selection: $theme.mode) {
                    Text("深色").tag("dark"); Text("浅色").tag("light")
                }.pickerStyle(.segmented).frame(width: 150)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("玻璃质感").foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text("\(Int(theme.glassStrength))%").foregroundStyle(Theme.textSecondary)
                }
                Slider(value: $theme.glassStrength, in: 28...82)
                    .accessibilityLabel("调节玻璃质感，同时影响磨砂模糊强度与面板通透度")
            }
        } }
    }
    var themeLabel: String {
        let i = Theme.styleKeys.firstIndex(of: theme.style) ?? 1
        return Theme.styleLabels[i]
    }
    var locationCard: some View {
        GlassCard { VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(get: { loc.foregroundSharing },
                                 set: { loc.setForeground($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("前台共享位置").foregroundStyle(Theme.textPrimary)
                    Text(loc.continuousSharing ? "持续共享运行中 · 前台与后台均在上报"
                         : "应用打开期间向 Bot 上报当前位置")
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                }
            }.disabled(loc.continuousSharing).opacity(loc.continuousSharing ? 0.45 : 1)
            Divider().overlay(Color.white.opacity(0.15))
            Toggle(isOn: Binding(get: { loc.continuousSharing },
                                 set: { loc.setContinuous($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("持续共享位置").foregroundStyle(Theme.textPrimary)
                    Text("开启后前台与后台都会上报，可随时停止")
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                }
            }
            SectionLabel(title: "活动备注")
            TextField("例如 开会中（不参与位置判断）", text: $store.customNote).glassField()
            Button { showPlaces = true } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("常用地点").foregroundStyle(Theme.textPrimary)
                        Text("管理记住的地点与别名").font(.footnote).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(); Text("›").foregroundStyle(Theme.textSecondary)
                }
            }
        } }
    }
    var activityCard: some View {
        GlassCard { VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $activityShare) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("手机活动摘要").foregroundStyle(Theme.textPrimary)
                    Text(activityShare
                         ? "iOS 不开放使用情况访问，无法上报应用摘要（占位）"
                         : "默认关闭；不读取截图、窗口标题或消息内容")
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                }
            }
            Toggle(isOn: $activityPrivacy) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("活动摘要隐私模式").foregroundStyle(Theme.textPrimary)
                    Text("开启时敏感应用匿名；关闭后上报完整应用名称和标识")
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                }
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("屏幕共享").foregroundStyle(Theme.textPrimary)
                    Text("iOS 版不支持手机屏幕共享（占位）")
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
            }
        } }
    }
    var aboutCard: some View {
        GlassCard { VStack(alignment: .leading, spacing: 14) {
            Text("摄像头和麦克风仅由内置视频通话页按需申请；位置仅在前台手动共享。")
                .font(.footnote).foregroundStyle(Theme.textSecondary)
            Button { showPrivacy = true } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("隐私与数据说明").foregroundStyle(Theme.textPrimary)
                        Text("查看收集了什么、存在哪里、保留多久")
                            .font(.footnote).foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(); Text("›").foregroundStyle(Theme.textSecondary)
                }
            }
            HStack {
                Text("版本").foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("0.2.0 · 2026.12").foregroundStyle(Theme.textSecondary)
            }
            Button { confirmDisconnect = true } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("断开配对并清除数据").foregroundStyle(Theme.error)
                    Text("清除本机保存的连接与令牌，需要重新配对")
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                }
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
        ZStack { GlassBackground()
            VStack(spacing: 14) {
                Text("修改称呼").font(.title3.bold()).foregroundStyle(Theme.textPrimary)
                TextField("给 TA 起个名字", text: $name).glassField()
                HStack(spacing: 12) {
                    GlassButton(title: "取消") { dismiss() }
                    GlassButton(title: "保存") { save() }
                }
                Spacer()
            }.padding(22)
        }.onAppear { name = app.botName }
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
        ZStack { GlassBackground()
            ScrollView { VStack(alignment: .leading, spacing: 14) {
                Text("选择主题").font(.title3.bold()).foregroundStyle(Theme.textPrimary)
                HStack {
                    Text("明暗").foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Picker("", selection: $theme.mode) {
                        Text("深色").tag("dark"); Text("浅色").tag("light")
                    }.pickerStyle(.segmented).frame(width: 150)
                }
                ForEach(Array(Theme.styleKeys.enumerated()), id: \.offset) { i, key in
                    let p = Theme.palette(style: key, light: theme.mode == "light" && Theme.lightCapable.contains(key))
                    Button { theme.style = key } label: {
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 9)
                                .fill(LinearGradient(colors: p.bg + [p.accent],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 30, height: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(Theme.styleLabels[i]).foregroundStyle(Theme.textPrimary)
                                if theme.mode == "light" && !Theme.lightCapable.contains(key) {
                                    Text("该主题暂只有深色").font(.caption).foregroundStyle(Theme.textSecondary)
                                }
                            }
                            Spacer()
                            if theme.style == key {
                                Circle().fill(Theme.accent).frame(width: 10, height: 10)
                            }
                        }.padding(10)
                            .background(.ultraThinMaterial.opacity(0.4),
                                        in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                GlassButton(title: "完成") { dismiss() }
            }.padding(22) }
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
        ZStack { GlassBackground()
            VStack(alignment: .leading, spacing: 14) {
                Text("自定义背景").font(.title3.bold()).foregroundStyle(Theme.textPrimary)
                Text("为日间和夜间模式分别选择图片。图片只保存在本机，失效或无法读取时会自动回到主题渐变。")
                    .font(.footnote).foregroundStyle(Theme.textSecondary)
                row(light: true); row(light: false)
                GlassButton(title: "完成") { dismiss() }
                Spacer()
            }.padding(22)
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
        GlassCard { HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(light ? "日间背景" : "夜间背景").foregroundStyle(Theme.textPrimary)
                Text((light ? theme.wallpaperLight : theme.wallpaperDark) != nil
                     ? "已使用自定义图片" : "跟随主题渐变")
                    .font(.footnote).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Button("选择") { pickingLight = light }.foregroundStyle(Theme.accent)
            Button("恢复") {
                if light { theme.wallpaperLight = nil } else { theme.wallpaperDark = nil }
            }.foregroundStyle(Theme.textSecondary)
        } }
    }
}
