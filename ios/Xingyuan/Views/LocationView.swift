import CoreLocation
import SwiftUI

struct LocationView: View {
    @EnvironmentObject var app: AppState
    @StateObject private var location = LocationManager()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                PageHeader(title: "位置", subtitle: "把你的位置同步给\(app.botName)")
                GlassCard {
                    VStack(alignment: .leading, spacing: 14) {
                        Toggle(isOn: Binding(
                            get: { location.sharing && !location.continuous },
                            set: { location.setSharing($0) }
                        )) {
                            Text("前台共享位置").foregroundStyle(Theme.textPrimary)
                        }
                        .tint(Theme.accent)
                        .disabled(!app.paired || location.continuous)
                        Toggle(isOn: Binding(
                            get: { location.continuous },
                            set: { location.setSharing($0, continuous: $0) }
                        )) {
                            Text("持续共享位置（后台）").foregroundStyle(Theme.textPrimary)
                        }
                        .tint(Theme.accent)
                        .disabled(!app.paired)
                        Text(location.lastText)
                            .font(.footnote).foregroundStyle(Theme.textSecondary)
                        if !location.lastError.isEmpty {
                            Text(location.lastError)
                                .font(.footnote).foregroundStyle(Theme.error)
                        }
                        if location.authorization == .denied
                            || location.authorization == .restricted {
                            Text("位置权限被拒绝，请到系统设置里允许。")
                                .font(.footnote).foregroundStyle(Theme.error)
                        }
                    }
                }
                GlassCard {
                    Text("位置只保留在网关内存中并按 TTL 过期；关闭开关会调用撤销接口。持续共享需要「始终允许」定位权限。")
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(20)
        }
    }
}
