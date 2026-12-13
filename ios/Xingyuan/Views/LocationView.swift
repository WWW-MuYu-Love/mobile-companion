import SwiftUI

struct LocationView: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var loc = LocationManager.shared
    @ObservedObject var store = PlaceStore.shared
    @State private var showMark = false
    @State private var showPlaces = false
    @State private var showRange = false
    @State private var highlightAt: Double?

    var body: some View {
        ScrollView {
            // 安卓 buildLocationPage：左右 22、上 24、下 132；雷达/列表/遥测无卡底，
            // 只有今日统计是玻璃卡，分隔线 strokeRgb alpha34。
            VStack(spacing: 0) {
                // 主信息居中：场景 31 粗 / 坐标 12 tertiary / 元信息 11.5 secondary
                VStack(spacing: 0) {
                    Text(store.sceneTitle).font(.system(size: 31, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1).truncationMode(.tail)
                        .multilineTextAlignment(.center)
                    Text(coordText).font(.system(size: 12).monospaced())
                        .lineLimit(1).truncationMode(.tail)
                        .foregroundStyle(Theme.textTertiary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                    if let fix = loc.lastFixAt {
                        Text(fix.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 11.5)).foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .padding(.top, 3)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 10)
                divider(alpha: 42).padding(.top, 16)
                RadarView().frame(height: 258)
                Text("本地绘制 · 不含地图数据").font(.system(size: 9.5))
                    .foregroundStyle(Theme.textTertiary.opacity(170.0 / 200))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2).padding(.bottom, 4)
                SectionLabel(title: "附近地点")
                SettingsRow(title: "显示范围",
                            subtitle: "超过该距离的已保存地点不显示在雷达与列表中",
                            icon: "location.fill",
                            action: { showRange = true }) {
                    Text(store.visibleRadiusText).font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSecondary).lineLimit(1)
                        .padding(.leading, 10)
                }
                VStack(spacing: 0) { nearbyList }
                    .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 12)
                divider().padding(.top, 10)
                SectionLabel(title: "今日轨迹")
                GeometryReader { geo in
                    let unit = (geo.size.width - 16) / 3.3
                    HStack(spacing: 8) {
                        stat("移动距离", store.moveDistanceText).frame(width: unit)
                        stat("记录点", store.points.isEmpty ? "—" : "\(store.points.count)")
                            .frame(width: unit)
                        stat("最近停留", store.points.last(where: { !$0.place.isEmpty })?.place ?? "—")
                            .frame(width: unit * 1.3)
                    }
                }
                .frame(height: 36)
                .padding(.horizontal, 6).padding(.vertical, 10)
                .background(GlassSurfaceBackground())
                LocationTimelineCanvas(highlightAt: highlightAt)
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .frame(height: 206)
                SectionLabel(title: "地点事件")
                VStack(spacing: 0) {
                    if store.events.isEmpty {
                        // 安卓：无轨迹点与有轨迹无事件是两句不同的 12 号 secondary
                        Text(store.points.isEmpty ? "今天还没有记录到地点变化"
                             : "移动到已保存地点后，这里会显示到达与离开事件")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 4)
                    } else {
                        ForEach(Array(store.events.reversed().enumerated()), id: \.offset) { i, e in
                            eventRow(e, isFirst: i == 0,
                                     isLast: i == store.events.count - 1)
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                divider().padding(.top, 12)
                // 上报遥测：无卡底，内边距 18/8/18/14
                VStack(spacing: 0) {
                    SectionLabel(title: "上报遥测")
                    HStack(spacing: 0) {
                        Circle().fill(loc.sharing ? Theme.accentStrong : Theme.textTertiary)
                            .frame(width: 8, height: 8)
                        Text("状态").font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.leading, 10)
                        Spacer()
                        Text(loc.lastText).font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.trailing).lineLimit(2)
                            .padding(.leading, 12)
                    }
                    .padding(.horizontal, 2).padding(.vertical, 7)
                    detail("最后定位", relative(loc.lastFixAt))
                    detail("最后上报", relative(loc.lastUploadAt))
                    detail("来源与精度", loc.providerText)
                    if !loc.lastError.isEmpty {
                        HStack(spacing: 0) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Theme.error).frame(width: 3, height: 18)
                            Text("最近错误").font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Theme.error)
                                .padding(.leading, 10)
                            Spacer()
                            Text(loc.lastError).font(.system(size: 11.5).monospaced())
                                .foregroundStyle(Theme.error)
                                .multilineTextAlignment(.trailing)
                                .padding(.leading, 10)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .background(Theme.statusToneColors(3).bg,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Theme.error.opacity(60.0 / 255), lineWidth: 1))
                    }
                }
                .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 14)
                SectionLabel(title: "操作")
                HStack(spacing: 10) {
                    AlignedGlassButton(title: "标记当前位置", height: 52) {
                        if store.lastLocation == nil {
                            app.showToast("请先开启前台位置共享，获取当前位置后再标记")
                        } else { showMark = true }
                    }
                    AlignedGlassButton(title: "地点管理", style: .secondary, height: 52) { showPlaces = true }
                }.padding(.top, 12)
                SectionLabel(title: "已保存地点")
                if store.places.isEmpty {
                    Text("尚未标记 · 可在上方保存常用位置").font(.system(size: 12))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 2).padding(.vertical, 8)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.places.prefix(8)) { p in
                                Text(p.name).font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .padding(.leading, 2).padding(.trailing, 18)
                                    .padding(.vertical, 8)
                            }
                        }
                    }.frame(height: 44)
                }
            }
            .padding(.horizontal, 22).padding(.top, 24).padding(.bottom, 132)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $showMark) { MarkPlaceView() }
        .sheet(isPresented: $showPlaces) { PlaceManagerView() }
        .sheet(isPresented: $showRange) { VisibleRangeView() }
    }
    func divider(alpha: Double = 34) -> some View {
        Rectangle().fill(ThemeStore.shared.palette.strokeRgb.opacity(alpha / 255))
            .frame(height: 1)
    }
    var coordText: String {
        guard let l = store.lastLocation else {
            return loc.sharing ? "开启位置共享后显示坐标" : "等待定位数据"
        }
        return String(format: "%.5f, %.5f · 精度 ±%.0fm", l.coordinate.latitude,
                      l.coordinate.longitude, max(l.horizontalAccuracy, 0))
    }
    @ViewBuilder var nearbyList: some View {
        let items = store.places.compactMap { p -> (PlaceRecord, Double)? in
            guard let d = store.distance(to: p) else { return nil }
            if store.visibleRadius > 0 && d > Double(store.visibleRadius) { return nil }
            return (p, d)
        }.sorted { $0.1 < $1.1 }.prefix(5)
        if store.lastLocation == nil {
            Text("开启位置共享后显示附近地点").font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if items.isEmpty {
            Text(store.places.isEmpty ? "尚未保存其他地点" : "附近没有在显示范围内的地点")
                .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let maxDistance = max(items.map(\.1).max() ?? 1, 1)
            let payload = store.currentPlacePayload()
            let activeId = (payload?["matched"] as? Bool) == true
                ? payload?["id"] as? String : nil
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                nearbyRow(index: i, place: item.0, distance: item.1,
                          maxDistance: maxDistance, isActive: item.0.id == activeId)
            }
        }
    }
    /// 安卓附近地点行：序号 11 粗宽 26（首行 accentStrong）、方位箭头 18、
    /// 名称首行 18 粗/其余 16、距离 11（当前范围 neutral 色粗体）、
    /// 下方距离轨（高 14，轨 3 圆角 2 stroke alpha38，填充按距离比例下限 8%）。
    func nearbyRow(index i: Int, place: PlaceRecord, distance d: Double,
                   maxDistance: Double, isActive: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text(String(format: "%02d", i + 1))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(i == 0 ? Theme.accentStrong : Theme.textTertiary)
                    .frame(width: 26, alignment: .leading)
                Image(systemName: "arrow.left")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(isActive ? Theme.statusToneColors(0).text
                                     : Theme.textTertiary)
                    .frame(width: 18, height: 18)
                    .rotationEffect(.degrees(90 + store.bearing(to: place)))
                    .padding(.trailing, 8)
                    .accessibilityLabel("\(place.name)方位")
                Text(place.name)
                    .font(.system(size: i == 0 ? 18 : 16, weight: i == 0 ? .bold : .regular))
                    .foregroundStyle(Theme.textPrimary).lineLimit(1)
                Spacer(minLength: 0)
                Text(isActive ? "当前范围"
                     : d <= Double(place.radiusMeters)
                        ? "范围内 · \(PlaceStore.distanceText(d))"
                        : i == 0 ? "最近 · \(PlaceStore.distanceText(d))"
                        : PlaceStore.distanceText(d))
                    .font(.system(size: 11, weight: isActive ? .bold : .regular))
                    .foregroundStyle(isActive ? Theme.statusToneColors(0).text
                                     : Theme.textSecondary)
                    .lineLimit(1)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(ThemeStore.shared.palette.strokeRgb.opacity(38.0 / 255))
                        .frame(height: 3)
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(i == 0 ? Theme.accentStrong : Theme.textTertiary)
                        .frame(width: max(10, geo.size.width
                                           * min(max(d / maxDistance, 0.08), 1)),
                               height: 3)
                }
                .padding(.top, 8)
            }.frame(height: 14)
        }
        .padding(.top, i == 0 ? 4 : 12).padding(.bottom, 4)
    }
    /// 安卓 timelineEventRow：脊柱线 + 节点（进入实心 accentStrong / 离开空心
    /// tertiary 描边 2），标题 13 粗、关系 10.5 tertiary、时间 11 等宽 secondary。
    func eventRow(_ e: TimelineEventRec, isFirst: Bool, isLast: Bool) -> some View {
        let enter = e.event == "进入"
        return Button { highlight(e) } label: {
            HStack(spacing: 0) {
                ZStack {
                    Circle()
                        .fill(enter ? Theme.accentStrong : Color.clear)
                        .overlay(Circle().strokeBorder(
                            enter ? Color.clear : Theme.textTertiary, lineWidth: 2))
                        .frame(width: 10, height: 10)
                }.frame(width: 22, height: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(e.event) \(e.place)")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.textPrimary).lineLimit(1)
                    if !e.target.isEmpty {
                        Text(enter ? "来自 \(e.target)" : "前往 \(e.target)")
                            .font(.system(size: 10.5)).foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                }.padding(.leading, 10)
                Spacer(minLength: 0)
                Text(Date(timeIntervalSince1970: e.at)
                    .formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 11).monospaced())
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.vertical, 7)
            .background(alignment: .leading) {
                Rectangle()
                    .fill(ThemeStore.shared.palette.strokeRgb.opacity(40.0 / 255))
                    .frame(width: 2)
                    .padding(.leading, 10)
                    .padding(.top, isFirst ? 22 : 0)
                    .padding(.bottom, isLast ? 22 : 0)
            }
            .contentShape(Rectangle())
        }.buttonStyle(AndroidPressScale(scale: 0.985))
    }
    func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(Theme.textTertiary)
            Text(value).font(.system(size: 15, weight: .bold).monospaced())
                .foregroundStyle(Theme.textPrimary).lineLimit(1)
        }.frame(maxWidth: .infinity)
    }
    func detail(_ title: String, _ value: String) -> some View {
        HStack(spacing: 0) {
            Text(title).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value).font(.system(size: 12.5).monospaced()).foregroundStyle(Theme.textSecondary)
                .lineLimit(1).truncationMode(.tail)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 2).padding(.vertical, 7)
    }
    func relative(_ date: Date?) -> String {
        guard let date else { return "暂无" }
        let s = Date().timeIntervalSince(date)
        if s < 60 { return "刚刚" }
        if s < 3600 { return "\(Int(s/60)) 分钟前" }
        return "\(Int(s/3600)) 小时前"
    }
    func highlight(_ e: TimelineEventRec) {
        guard !store.points.isEmpty else { app.showToast("今天还没有轨迹点"); return }
        let nearest = store.points.min { abs($0.at - e.at) < abs($1.at - e.at) }
        if let nearest, abs(nearest.at - e.at) <= 2700 { highlightAt = nearest.at }
        else { app.showToast("该事件附近没有轨迹点") }
    }
}

/// 陪伴雷达：同心环、方位字、扫描波、地点光点（对齐 LocationRadarView）。
struct RadarView: View {
    @ObservedObject var store = PlaceStore.shared
    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { ctx, size in drawRadar(ctx, size, timeline.date) }
        }.accessibilityLabel("陪伴雷达，以自己为中心显示已保存地点的方位与距离")
    }
    func drawRadar(_ ctx: GraphicsContext, _ size: CGSize, _ date: Date) {
                let center = CGPoint(x: size.width/2, y: size.height/2)
                let radius = min(size.width, size.height)/2 - 18
                // 环线 strokeRgb：外环 alpha48、内环 alpha24、十字 alpha16（安卓 LocationRadarView）
                let strokeRgb = ThemeStore.shared.palette.strokeRgb
                ctx.fill(Path(ellipseIn: CGRect(x: center.x-radius, y: center.y-radius,
                                                width: radius*2, height: radius*2)),
                         with: .color(Theme.accentStrong.opacity(22.0 / 255)))
                for (f, a) in [(1.0, 48.0), (0.66, 24.0), (0.33, 24.0)] {
                    ctx.stroke(Path(ellipseIn: CGRect(x: center.x-radius*f, y: center.y-radius*f,
                                                      width: radius*2*f, height: radius*2*f)),
                               with: .color(strokeRgb.opacity(a / 255)), lineWidth: 1)
                }
                var cross = Path()
                cross.move(to: CGPoint(x: center.x - radius, y: center.y))
                cross.addLine(to: CGPoint(x: center.x + radius, y: center.y))
                cross.move(to: CGPoint(x: center.x, y: center.y - radius))
                cross.addLine(to: CGPoint(x: center.x, y: center.y + radius))
                ctx.stroke(cross, with: .color(strokeRgb.opacity(16.0 / 255)), lineWidth: 1)
                for deg in stride(from: 0, to: 360, by: 15) {
                    let a = Double(deg) * .pi/180
                    var p = Path()
                    p.move(to: CGPoint(x: center.x + sin(a)*radius*0.94, y: center.y - cos(a)*radius*0.94))
                    p.addLine(to: CGPoint(x: center.x + sin(a)*radius, y: center.y - cos(a)*radius))
                    ctx.stroke(p, with: .color(strokeRgb.opacity(60.0 / 255)), lineWidth: 1)
                }
                for (label, deg) in [("北",0.0),("东",90.0),("南",180.0),("西",270.0)] {
                    let a = deg * .pi/180
                    ctx.draw(Text(label).font(.system(size: 9)).foregroundColor(Theme.textSecondary.opacity(38.0 / 255)),
                             at: CGPoint(x: center.x + sin(a)*(radius+12), y: center.y - cos(a)*(radius+12)))
                }
                let t = date.timeIntervalSince1970
                let beam = (t.truncatingRemainder(dividingBy: 7) / 7) * 2 * .pi
                var wedge = Path()
                wedge.move(to: center)
                wedge.addArc(center: center, radius: radius,
                             startAngle: .radians(beam - 0.7), endAngle: .radians(beam), clockwise: false)
                wedge.closeSubpath()
                ctx.fill(wedge, with: .color(Theme.accent.opacity(0.18)))
                guard store.lastLocation != nil else {
                    ctx.draw(Text("等待定位信号").font(.system(size: 10.5)).foregroundColor(Theme.textSecondary), at: center)
                    return
                }
                let distances = store.places.compactMap { store.distance(to: $0) }
                let scaleMax = max((distances.max() ?? 0) / 0.88, 400)
                for place in store.places {
                    guard let d = store.distance(to: place) else { continue }
                    if store.visibleRadius > 0 && d > Double(store.visibleRadius) { continue }
                    let frac = log(1 + d/40) / log(1 + scaleMax/40)
                    let r = min(max(frac, 0.03), 0.94) * radius
                    let a = store.bearing(to: place) * .pi/180
                    let pt = CGPoint(x: center.x + sin(a)*r, y: center.y - cos(a)*r)
                    let active = d <= Double(place.radiusMeters)
                    let blip = active ? Theme.statusToneColors(0).text : Theme.accentStrong
                    ctx.fill(Path(ellipseIn: CGRect(x: pt.x-7, y: pt.y-7, width: 14, height: 14)),
                             with: .color(blip.opacity(66.0 / 255)))
                    ctx.fill(Path(ellipseIn: CGRect(x: pt.x-3.2, y: pt.y-3.2, width: 6.4, height: 6.4)),
                             with: .color(blip))
                    ctx.draw(Text(String(place.name.prefix(4))).font(.system(size: 10))
                        .foregroundColor(Theme.accent),
                             at: CGPoint(x: pt.x + 22, y: pt.y + 3.5))
                }
                let pulse = 6 + 3 * sin(t * 2.8)
                ctx.fill(Path(ellipseIn: CGRect(x: center.x-pulse/2, y: center.y-pulse/2,
                                                width: pulse, height: pulse)),
                         with: .color(Theme.accent))
                ctx.draw(Text(PlaceStore.distanceText(scaleMax)).font(.system(size: 8.5))
                    .foregroundColor(Theme.textTertiary.opacity(120.0 / 200)),
                         at: CGPoint(x: center.x, y: center.y + radius - 6))
    }
}

/// 今日轨迹：速度柱+停留色块+现在游标（对齐 LocationTimelineView）。
struct LocationTimelineCanvas: View {
    @ObservedObject var store = PlaceStore.shared
    var highlightAt: Double?
    var body: some View {
        Canvas { ctx, size in
            let points = store.points
            guard let first = points.first else {
                ctx.draw(Text("今日尚无轨迹 · 开启共享后开始记录").font(.system(size: 10.5))
                    .foregroundColor(Theme.textSecondary),
                         at: CGPoint(x: size.width/2, y: size.height/2))
                return
            }
            let start = first.at
            let end = max(Date().timeIntervalSince1970, points.last!.at, start + 60)
            let axisY = size.height - 26
            func x(_ at: Double) -> Double { 8 + (at - start) / (end - start) * (size.width - 16) }
            var axis = Path(); axis.move(to: CGPoint(x: 8, y: axisY))
            axis.addLine(to: CGPoint(x: size.width - 8, y: axisY))
            ctx.stroke(axis, with: .color(ThemeStore.shared.palette.strokeRgb.opacity(60.0 / 255)), lineWidth: 1)
            for p in points {
                let h = 3 + (axisY - 30) * min(p.speed / 8, 1)
                let rect = CGRect(x: x(p.at) - 1.5, y: axisY - h, width: 3, height: h)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 1.5),
                         with: .color(Theme.accent.opacity(0.55 + 0.45 * min(p.speed/8, 1))))
                if !p.place.isEmpty {
                    ctx.fill(Path(roundedRect: CGRect(x: x(p.at)-8, y: axisY-11, width: 16, height: 11),
                                  cornerRadius: 5), with: .color(Theme.accent.opacity(0.7)))
                }
            }
            if let highlightAt {
                var line = Path(); line.move(to: CGPoint(x: x(highlightAt), y: 8))
                line.addLine(to: CGPoint(x: x(highlightAt), y: axisY))
                ctx.stroke(line, with: .color(Theme.statusToneColors(0).text), lineWidth: 2)
            }
            let nowX = x(Date().timeIntervalSince1970)
            ctx.fill(Path(ellipseIn: CGRect(x: nowX-4, y: axisY-4, width: 8, height: 8)),
                     with: .color(Theme.accent))
            let f = DateFormatter(); f.dateFormat = "HH:mm"
            ctx.draw(Text(f.string(from: Date(timeIntervalSince1970: start))).font(.caption2)
                .foregroundColor(Theme.textSecondary), at: CGPoint(x: 24, y: size.height - 8))
            ctx.draw(Text("现在 \(f.string(from: Date()))").font(.caption2)
                .foregroundColor(Theme.textSecondary), at: CGPoint(x: size.width - 36, y: size.height - 8))
        }.accessibilityLabel("今日位置轨迹")
    }
}

struct MarkPlaceView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var radius = "150"
    var body: some View {
        // 安卓 saveCurrentPlace：两输入框间距 10，negative 取消 + positive 保存地点
        GlassSheetContainer(title: "标记当前位置") {
            VStack(spacing: 0) {
                TextField("例如 家、公司、健身房", text: $name).glassField()
                TextField("识别半径（米，建议 100 到 300）", text: $radius)
                    .keyboardType(.numberPad).glassField()
                    .padding(.top, 10)
            }
        } buttons: {
            HStack(spacing: 16) {
                AlignedGlassButton(title: "取消", style: .secondary) { dismiss() }
                AlignedGlassButton(title: "保存地点") { save() }
            }
        }
    }
    func save() {
        let trimmed = String(name.trimmingCharacters(in: .whitespaces).prefix(40))
        guard !trimmed.isEmpty else { app.showToast("请填写地点名称"); return }
        guard let loc = PlaceStore.shared.lastLocation else { return }
        let r = min(max(Int(radius) ?? 150, 20), 5000)
        let kind = trimmed == "家" ? "home" : trimmed == "公司" ? "work" : "custom"
        var places = PlaceStore.shared.places.filter { $0.name != trimmed }
        places.append(PlaceRecord(id: UUID().uuidString, name: trimmed, kind: kind,
                                  latitude: loc.coordinate.latitude,
                                  longitude: loc.coordinate.longitude, radiusMeters: r))
        PlaceStore.shared.places = places
        PlaceStore.shared.savePlaces()
        app.showToast("已标记 \(trimmed)")
        LocationManager.shared.forceUpload()
        dismiss()
    }
}

struct VisibleRangeView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var value = ""
    var body: some View {
        GlassSheetContainer(
            title: "地点显示范围",
            messages: ["按当前位置到地点中心的直线距离过滤，只影响这台手机上的显示，不会删除已保存的地点。"]
        ) {
            VStack(spacing: 0) {
                // 安卓 fieldLabel：12 粗 secondary，padding 2/0/0/6
                Text("距离上限（米）").font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 2).padding(.bottom, 6)
                TextField("0 表示不限，单位米", text: $value)
                    .keyboardType(.numberPad).glassField()
                HStack(spacing: 6) {
                    AlignedGlassButton(title: "不限", style: .secondary, height: 44) { apply(0) }
                    AlignedGlassButton(title: "1 公里", style: .secondary, height: 44) { apply(1000) }
                    AlignedGlassButton(title: "10 公里", style: .secondary, height: 44) { apply(10000) }
                }.padding(.top, 12)
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
        } buttons: {
            HStack(spacing: 16) {
                AlignedGlassButton(title: "取消", style: .secondary) { dismiss() }
                AlignedGlassButton(title: "保存") { apply(Int(value) ?? 0); dismiss() }
            }
        }
        .onAppear {
            // 安卓不限时输入框留空，不填 0
            value = PlaceStore.shared.visibleRadius > 0
                ? "\(PlaceStore.shared.visibleRadius)" : ""
        }
    }
    func apply(_ m: Int) {
        PlaceStore.shared.setVisibleRadius(m)
        app.showToast("地点显示范围：\(PlaceStore.shared.visibleRadiusText)")
    }
}

extension View {
    /// 安卓 glassEditText：高 48、左右 14、圆角 12、fillSubtle、14 号字，
    /// 聚焦时描边换 strokeStrong。
    func glassField() -> some View {
        modifier(GlassFieldModifier())
    }
}

private struct GlassFieldModifier: ViewModifier {
    @FocusState private var focused: Bool
    @ObservedObject var theme = ThemeStore.shared
    func body(content: Content) -> some View {
        content
            .font(.system(size: 14))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(GlassSurfaceBackground(
                cornerRadius: 12, tint: theme.palette.glassFillSubtle,
                stroke: focused ? theme.palette.glassStrokeStrong : nil))
            .focused($focused)
    }
}
