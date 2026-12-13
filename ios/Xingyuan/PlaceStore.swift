import CoreLocation
import Foundation

struct PlaceRecord: Identifiable, Codable {
    var id: String; var name: String; var kind: String
    var latitude: Double; var longitude: Double; var radiusMeters: Int
    var aliases: [String] = []; var parentName: String = ""
    var kindLabel: String { kind == "home" ? "家" : kind == "work" ? "工作地点" : "自定义地点" }
}
struct TimelinePointRec: Codable { var lat: Double; var lon: Double; var at: Double; var speed: Double; var place: String }
struct TimelineEventRec: Codable { var place: String; var kind: String; var at: Double; var event: String; var target: String }

/// 地点/轨迹本地存储，对齐安卓 PlaceStore.kt（最多12地点、48轨迹点、12事件）。
final class PlaceStore: ObservableObject {
    static let shared = PlaceStore()
    @Published var places: [PlaceRecord] = []
    @Published var points: [TimelinePointRec] = []
    @Published var events: [TimelineEventRec] = []
    @Published var lastLocation: CLLocation?
    @Published var visibleRadius: Int
    @Published var customNote: String { didSet { UserDefaults.standard.set(customNote, forKey: "custom_note") } }
    private var stableId = ""; private var candidateId = ""
    private var candidateCount = 0; private var outsideCount = 0
    private var activePlaceId = ""

    private init() {
        let d = UserDefaults.standard
        visibleRadius = d.integer(forKey: "visible_radius_meters")
        customNote = d.string(forKey: "custom_note") ?? ""
        if let data = d.data(forKey: "saved_places"),
           let v = try? JSONDecoder().decode([PlaceRecord].self, from: data) { places = v }
        loadTimeline()
    }
    func savePlaces() {
        if places.count > 12 { places = Array(places.suffix(12)) }
        UserDefaults.standard.set(try? JSONEncoder().encode(places), forKey: "saved_places")
    }
    func setVisibleRadius(_ m: Int) {
        visibleRadius = m <= 0 ? 0 : min(max(m, 200), 200000)
        UserDefaults.standard.set(visibleRadius, forKey: "visible_radius_meters")
    }
    var visibleRadiusText: String {
        visibleRadius == 0 ? "不限" : visibleRadius >= 1000
            ? String(format: "%.1f 公里", Double(visibleRadius)/1000) : "\(visibleRadius) 米"
    }
    func distance(to p: PlaceRecord) -> Double? {
        lastLocation?.distance(from: CLLocation(latitude: p.latitude, longitude: p.longitude))
    }
    func bearing(to p: PlaceRecord) -> Double {
        guard let l = lastLocation else { return 0 }
        let lat1 = l.coordinate.latitude * .pi/180, lat2 = p.latitude * .pi/180
        let dl = (p.longitude - l.coordinate.longitude) * .pi/180
        let y = sin(dl) * cos(lat2)
        let x = cos(lat1)*sin(lat2) - sin(lat1)*cos(lat2)*cos(dl)
        return (atan2(y, x) * 180 / Double.pi + 360).truncatingRemainder(dividingBy: 360)
    }
    /// 地点匹配 payload + 稳定性去抖（连续2次确认），对齐 PlaceMatchPolicy。
    func currentPlacePayload() -> [String: Any]? {
        guard let loc = lastLocation,
              let nearest = places.min(by: { (distance(to: $0) ?? 1e9) < (distance(to: $1) ?? 1e9) }),
              let dist = distance(to: nearest) else { return nil }
        let acc = max(loc.horizontalAccuracy, 0)
        let inside = dist + acc <= Double(nearest.radiusMeters)
        let outside = dist - acc > Double(nearest.radiusMeters)
        if inside {
            if candidateId == nearest.id { candidateCount += 1 } else { candidateId = nearest.id; candidateCount = 1 }
            outsideCount = 0
            if candidateCount >= 2 { stableId = nearest.id }
        } else if outside {
            outsideCount += 1; candidateCount = 0
            if outsideCount >= 2 { stableId = "" }
        }
        let matched = stableId == nearest.id && inside
        let confidence = matched ? "confirmed" : inside ? "confirming"
            : outside ? (stableId.isEmpty ? "outside" : "departure_confirming") : "boundary_uncertain"
        return ["id": nearest.id, "matched": matched, "name": nearest.name, "kind": nearest.kind,
                "distance_m": dist, "radius_m": nearest.radiusMeters, "confidence": confidence,
                "aliases": nearest.aliases, "parent_name": nearest.parentName]
    }
    var sceneTitle: String {
        guard let loc = lastLocation else { return "等待定位" }
        if places.isEmpty { return "当前位置" }
        if let p = currentPlacePayload() {
            if p["matched"] as? Bool == true { return p["name"] as? String ?? "已进入范围" }
            switch p["confidence"] as? String {
            case "departure_confirming": return "正在离开"
            case "confirming": return "正在进入"
            case "boundary_uncertain": return "接近范围"
            default: break
            }
        }
        return loc.speed >= 1.2 ? "在路上" : "范围外"
    }
    func recordSample(_ loc: CLLocation) {
        lastLocation = loc
        let today = Self.dayKey(Date())
        if UserDefaults.standard.string(forKey: "timeline_day") != today {
            points = []; events = []; activePlaceId = ""
            UserDefaults.standard.set(today, forKey: "timeline_day")
        }
        let placeName = (currentPlacePayload()?["matched"] as? Bool) == true
            ? (currentPlacePayload()?["name"] as? String ?? "") : ""
        let last = points.last
        let moved = last.map { loc.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lon)) } ?? 1e9
        let elapsed = last.map { loc.timestamp.timeIntervalSince1970 - $0.at } ?? 1e9
        if last == nil || moved >= 25 || elapsed >= 300 {
            points.append(.init(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude,
                                at: loc.timestamp.timeIntervalSince1970,
                                speed: max(loc.speed, 0), place: placeName))
            if points.count > 48 { points.removeFirst(points.count - 48) }
        }
        let currentId = placeName
        if currentId != activePlaceId {
            if !activePlaceId.isEmpty {
                events.append(.init(place: activePlaceId, kind: "departure",
                                    at: loc.timestamp.timeIntervalSince1970, event: "离开",
                                    target: currentId.isEmpty ? "范围外" : currentId))
            }
            if !currentId.isEmpty {
                events.append(.init(place: currentId, kind: "place",
                                    at: loc.timestamp.timeIntervalSince1970, event: "进入",
                                    target: activePlaceId.isEmpty ? "范围外" : activePlaceId))
            }
            activePlaceId = currentId
            if events.count > 12 { events.removeFirst(events.count - 12) }
        }
        saveTimeline()
    }
    var moveDistanceText: String {
        guard points.count > 1 else { return points.isEmpty ? "—" : "0 m" }
        var total = 0.0
        for i in 1..<points.count {
            total += CLLocation(latitude: points[i].lat, longitude: points[i].lon)
                .distance(from: CLLocation(latitude: points[i-1].lat, longitude: points[i-1].lon))
        }
        return total >= 1000 ? String(format: "%.1f km", total/1000) : String(format: "%.0f m", total)
    }
    private func saveTimeline() {
        UserDefaults.standard.set(try? JSONEncoder().encode(points), forKey: "timeline_points")
        UserDefaults.standard.set(try? JSONEncoder().encode(events), forKey: "timeline_events")
    }
    private func loadTimeline() {
        let d = UserDefaults.standard
        if d.string(forKey: "timeline_day") == Self.dayKey(Date()) {
            if let data = d.data(forKey: "timeline_points") {
                points = (try? JSONDecoder().decode([TimelinePointRec].self, from: data)) ?? []
            }
            if let data = d.data(forKey: "timeline_events") {
                events = (try? JSONDecoder().decode([TimelineEventRec].self, from: data)) ?? []
            }
        }
    }
    static func dayKey(_ date: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: date)
    }
    static func distanceText(_ m: Double) -> String {
        m >= 1000 ? String(format: "%.1f km", m/1000) : String(format: "%.0f 米", m)
    }
}
