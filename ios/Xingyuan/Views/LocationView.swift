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
            VStack(spacing: 16) {
                VStack(spacing: 4) {
                    Text(store.sceneTitle).font(.system(size: 31, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(coordText).font(.footnote.monospaced()).foregroundStyle(Theme.textSecondary)
                    if let fix = loc.lastFixAt {
                        Text(fix.formatted(date: .omitted, time: .shortened))
                            .font(.caption).foregroundStyle(Theme.textSecondary)
                    }
                }
                GlassCard {
                    VStack(spacing: 6) {
                        RadarView().frame(height: 258)
                        Text("本地绘制 · 不含地图数据").font(.caption).foregroundStyle(Theme.textSecondary)
                    }
                }
                SectionLabel(title: "附近地点")
                GlassCard {
                    VStack(spacing: 10) {
                        Button { showRange = true } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("显示范围").foregroundStyle(Theme.textPrimary)
                                    Text("超过该距离的已保存地点不显示在雷达与列表中")
                                        .font(.caption).foregroundStyle(Theme.textSecondary)
                                }
                                Spacer()
                                Text(store.visibleRadiusText).foregroundStyle(Theme.textSecondary)
                                Text("›").foregroundStyle(Theme.textSecondary)
                            }
                        }
                        Divider().overlay(Color.white.opacity(0.15))
                        nearbyList
                    }
                }
                SectionLabel(title: "今日轨迹")
                GlassCard {
                    VStack(spacing: 12) {
                        HStack {
                            stat("移动距离", store.moveDistanceText)
                            stat("记录点", store.points.isEmpty ? "—" : "\(store.points.count)")
                            stat("最近停留", store.points.last(where: { !$0.place.isEmpty })?.place ?? "—")
                        }
                        LocationTimelineCanvas(highlightAt: highlightAt).frame(height: 120)
                        SectionLabel(title: "地点事件")
                        if store.events.isEmpty {
                            Text("今天还没有记录到地点变化").font(.footnote).foregroundStyle(Theme.textSecondary)
                            Text("移动到已保存地点后，这里会显示到达与离开事件")
                                .font(.caption).foregroundStyle(Theme.textSecondary)
                        } else {
                            ForEach(Array(store.events.reversed().enumerated()), id: \.offset) { _, e in
                                Button { highlight(e) } label: {
                                    HStack(spacing: 10) {
                                        Circle().strokeBorder(Theme.accent, lineWidth: 2)
                                            .background(Circle().fill(e.event == "进入" ? Theme.accent : Color.clear))
                                            .frame(width: 10, height: 10)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text("\(e.event) \(e.place)").foregroundStyle(Theme.textPrimary)
                                            Text(e.event == "离开" ? "前往 \(e.target)" : "来自 \(e.target)")
                                                .font(.caption).foregroundStyle(Theme.textSecondary)
                                        }
                                        Spacer()
                                        Text(Date(timeIntervalSince1970: e.at).formatted(date: .omitted, time: .shortened))
                                            .font(.caption).foregroundStyle(Theme.textSecondary)
                                    }
                                }
                            }
                        }
                    }
                }
                SectionLabel(title: "上报遥测")
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Circle().fill(loc.sharing ? Theme.ok : Color.gray).frame(width: 9, height: 9)
                        Text("状态").foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Text(loc.lastText).font(.footnote).foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.trailing)
                    }
                    detail("最后定位", relative(loc.lastFixAt))
                    detail("最后上报", relative(loc.lastUploadAt))
                    detail("来源与精度", loc.providerText)
                    if !loc.lastError.isEmpty {
                        HStack { Text("最近错误").foregroundStyle(Theme.error)
                            Spacer(); Text(loc.lastError).font(.footnote.monospaced())
                                .foregroundStyle(Theme.error) }
                    }
                }
                SectionLabel(title: "操作")
                HStack(spacing: 12) {
                    GlassButton(title: "标记当前位置") {
                        if store.lastLocation == nil {
                            app.showToast("请先开启前台位置共享，获取当前位置后再标记")
                        } else { showMark = true }
                    }
                    GlassButton(title: "地点管理") { showPlaces = true }
                }
                SectionLabel(title: "已保存地点")
                if store.places.isEmpty {
                    Text("尚未标记 · 可在上方保存常用位置").font(.footnote).foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.places.prefix(8)) { p in
                                Text(p.name).padding(.horizontal, 14).padding(.vertical, 8)
                                    .background(.ultraThinMaterial.opacity(0.5), in: Capsule())
                                    .foregroundStyle(Theme.textPrimary)
                            }
                        }
                    }
                }
            }.padding(22)
        }
        .sheet(isPresented: $showMark) { MarkPlaceView() }
        .sheet(isPresented: $showPlaces) { PlaceManagerView() }
        .sheet(isPresented: $showRange) { VisibleRangeView() }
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
            Text("开启位置共享后显示附近地点").font(.footnote).foregroundStyle(Theme.textSecondary)
        } else if items.isEmpty {
            Text(store.places.isEmpty ? "尚未保存其他地点" : "附近没有在显示范围内的地点")
                .font(.footnote).foregroundStyle(Theme.textSecondary)
        } else {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                HStack(spacing: 10) {
                    Text(String(format: "%02d", i + 1)).font(.footnote.monospaced())
                        .foregroundStyle(Theme.textSecondary)
                    Image(systemName: "location.north.fill").foregroundStyle(Theme.accent)
                        .rotationEffect(.degrees(store.bearing(to: item.0)))
                    Text(item.0.name).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text(item.1 <= Double(item.0.radiusMeters)
                         ? "范围内 · \(PlaceStore.distanceText(item.1))"
                         : PlaceStore.distanceText(item.1))
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }
    func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.headline).foregroundStyle(Theme.textPrimary)
            Text(title).font(.caption).foregroundStyle(Theme.textSecondary)
        }.frame(maxWidth: .infinity)
    }
    func detail(_ title: String, _ value: String) -> some View {
        HStack { Text(title).foregroundStyle(Theme.textSecondary); Spacer()
            Text(value).foregroundStyle(Theme.textPrimary) }.font(.footnote)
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
                for f in [1.0, 0.66, 0.33] {
                    ctx.stroke(Path(ellipseIn: CGRect(x: center.x-radius*f, y: center.y-radius*f,
                                                      width: radius*2*f, height: radius*2*f)),
                               with: .color(Theme.accent.opacity(0.35)), lineWidth: 1)
                }
                for deg in stride(from: 0, to: 360, by: 15) {
                    let a = Double(deg) * .pi/180
                    var p = Path()
                    p.move(to: CGPoint(x: center.x + sin(a)*radius*0.94, y: center.y - cos(a)*radius*0.94))
                    p.addLine(to: CGPoint(x: center.x + sin(a)*radius, y: center.y - cos(a)*radius))
                    ctx.stroke(p, with: .color(Theme.accent.opacity(0.4)), lineWidth: 1)
                }
                for (label, deg) in [("北",0.0),("东",90.0),("南",180.0),("西",270.0)] {
                    let a = deg * .pi/180
                    ctx.draw(Text(label).font(.caption).foregroundColor(Theme.textSecondary),
                             at: CGPoint(x: center.x + sin(a)*(radius+12), y: center.y - cos(a)*(radius+12)))
                }
                let t = date.timeIntervalSince1970
                let beam = (t.truncatingRemainder(dividingBy: 7) / 7) * 2 * .pi
                var wedge = Path()
                wedge.move(to: center)
                wedge.addArc(center: center, radius: radius,
                             startAngle: .radians(beam - 0.7), endAngle: .radians(beam), clockwise: false)
                wedge.closeSubpath()
                ctx.fill(wedge, with: .color(Theme.accent.opacity(0.14)))
                guard store.lastLocation != nil else {
                    ctx.draw(Text("等待定位信号").font(.footnote).foregroundColor(Theme.textSecondary), at: center)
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
                    ctx.fill(Path(ellipseIn: CGRect(x: pt.x-5, y: pt.y-5, width: 10, height: 10)),
                             with: .color(active ? .orange : Theme.accent))
                    ctx.draw(Text(String(place.name.prefix(4))).font(.caption2)
                        .foregroundColor(Theme.textPrimary),
                             at: CGPoint(x: pt.x, y: pt.y - 14))
                }
                let pulse = 6 + 3 * sin(t * 2.8)
                ctx.fill(Path(ellipseIn: CGRect(x: center.x-pulse/2, y: center.y-pulse/2,
                                                width: pulse, height: pulse)),
                         with: .color(Theme.accent))
                ctx.draw(Text(PlaceStore.distanceText(scaleMax)).font(.caption2)
                    .foregroundColor(Theme.textSecondary),
                         at: CGPoint(x: center.x, y: center.y + radius + 12))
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
                ctx.draw(Text("今日尚无轨迹 · 开启共享后开始记录").font(.footnote)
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
            ctx.stroke(axis, with: .color(Theme.accent.opacity(0.4)), lineWidth: 1)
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
                ctx.stroke(line, with: .color(.orange), lineWidth: 2)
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
        ZStack { GlassBackground()
            VStack(spacing: 14) {
                Text("标记当前位置").font(.title3.bold()).foregroundStyle(Theme.textPrimary)
                TextField("例如 家、公司、健身房", text: $name).glassField()
                TextField("识别半径（米，建议 100 到 300）", text: $radius)
                    .keyboardType(.numberPad).glassField()
                HStack(spacing: 12) {
                    GlassButton(title: "取消") { dismiss() }
                    GlassButton(title: "保存地点") { save() }
                }
                Spacer()
            }.padding(22)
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
        ZStack { GlassBackground()
            VStack(alignment: .leading, spacing: 14) {
                Text("地点显示范围").font(.title3.bold()).foregroundStyle(Theme.textPrimary)
                Text("按当前位置到地点中心的直线距离过滤，只影响这台手机上的显示，不会删除已保存的地点。")
                    .font(.footnote).foregroundStyle(Theme.textSecondary)
                Text("距离上限（米）").font(.footnote).foregroundStyle(Theme.textSecondary)
                TextField("0 表示不限，单位米", text: $value).keyboardType(.numberPad).glassField()
                HStack(spacing: 10) {
                    GlassButton(title: "不限") { apply(0) }
                    GlassButton(title: "1 公里") { apply(1000) }
                    GlassButton(title: "10 公里") { apply(10000) }
                }
                HStack(spacing: 12) {
                    GlassButton(title: "取消") { dismiss() }
                    GlassButton(title: "保存") { apply(Int(value) ?? 0); dismiss() }
                }
                Spacer()
            }.padding(22)
        }.onAppear { value = "\(PlaceStore.shared.visibleRadius)" }
    }
    func apply(_ m: Int) {
        PlaceStore.shared.setVisibleRadius(m)
        app.showToast("地点显示范围：\(PlaceStore.shared.visibleRadiusText)")
    }
}

extension View {
    func glassField() -> some View {
        self.foregroundStyle(Theme.textPrimary).padding(13)
            .background(Color.white.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.2)))
    }
}
