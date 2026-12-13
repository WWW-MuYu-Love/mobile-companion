import SwiftUI

struct PlaceManagerView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store = PlaceStore.shared
    @State private var editing: PlaceRecord?
    @State private var deleting: PlaceRecord?
    var body: some View {
        ZStack { GlassBackground()
            ScrollView { VStack(spacing: 14) {
                HStack {
                    Button("返回") { dismiss() }.foregroundStyle(Theme.accent)
                    Spacer()
                    Text("地点管理").font(.title3.bold()).foregroundStyle(Theme.textPrimary)
                    Spacer(); Color.clear.frame(width: 36)
                }
                Text("地点中心与识别半径只保存在本机。实时距离只基于本次前台位置共享，不会将历史位置长期保留。")
                    .font(.footnote).foregroundStyle(Theme.textSecondary)
                GlassCard { VStack(alignment: .leading, spacing: 4) {
                    Text("已保存地点").font(.headline).foregroundStyle(Theme.textPrimary)
                    Text("在位置页标记当前位置后，会显示在这里").font(.footnote).foregroundStyle(Theme.textSecondary)
                } }
                if store.places.isEmpty {
                    GlassCard { VStack(spacing: 10) {
                        Text("还没有标记地点").font(.headline).foregroundStyle(Theme.textPrimary)
                        Text("先在位置页开启前台位置共享，再将当前位置保存为家、公司或自定义地点。")
                            .font(.footnote).foregroundStyle(Theme.textSecondary)
                        GlassButton(title: "返回位置页") { dismiss() }
                    } }
                } else {
                    Text("已保存 \(store.places.count) 个地点 · 当前位置由 GPS 自动匹配")
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                    ForEach(store.places) { place in
                        GlassCard { VStack(alignment: .leading, spacing: 8) {
                            Text(place.name).font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                            Text(details(place)).font(.footnote).foregroundStyle(Theme.textSecondary)
                            HStack(spacing: 12) {
                                GlassButton(title: "编辑") { editing = place }
                                GlassButton(title: "删除") { deleting = place }
                            }
                        } }
                    }
                }
            }.padding(22) }
        }
        .sheet(item: $editing) { place in EditPlaceView(place: place) }
        .alert("删除\(deleting?.name ?? "")？", isPresented: .constant(deleting != nil)) {
            Button("取消", role: .cancel) { deleting = nil }
            Button("删除", role: .destructive) {
                if let d = deleting {
                    store.places.removeAll { $0.id == d.id }; store.savePlaces()
                }
                deleting = nil
            }
        } message: { Text("只删除本机保存的地点中心与识别半径，不会撤销当前已发送的位置。") }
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

struct EditPlaceView: View {
    var place: PlaceRecord
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""; @State private var radius = ""
    @State private var aliases = ""; @State private var parent = ""
    var body: some View {
        ZStack { GlassBackground()
            VStack(spacing: 12) {
                Text("编辑地点").font(.title3.bold()).foregroundStyle(Theme.textPrimary)
                TextField("地点名称", text: $name).glassField()
                TextField("识别半径（米）", text: $radius).keyboardType(.numberPad).glassField()
                TextField("别名，用逗号分隔，例如 单位、办公室", text: $aliases).glassField()
                TextField("上级地点，例如 科技园、公司", text: $parent).glassField()
                HStack(spacing: 12) {
                    GlassButton(title: "取消") { dismiss() }
                    GlassButton(title: "保存") { save() }
                }
                Spacer()
            }.padding(22)
        }.onAppear {
            name = place.name; radius = "\(place.radiusMeters)"
            aliases = place.aliases.joined(separator: "，"); parent = place.parentName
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

struct PrivacyView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack { GlassBackground()
            ScrollView { VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Button { dismiss() } label: { Image(systemName: "chevron.left") }
                        .foregroundStyle(Theme.textPrimary)
                    Text("隐私与数据说明").font(.headline).foregroundStyle(Theme.textPrimary)
                    Spacer()
                }
                Text(Self.text).font(.system(size: 14)).foregroundStyle(Theme.textSecondary)
                    .lineSpacing(5)
            }.padding(22) }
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
