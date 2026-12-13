import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var app: AppState
    @State private var baseUrl = GatewayClient.shared.baseUrl
    @State private var pairingToken = ""
    @State private var userId = GatewayClient.shared.userId
    @State private var busy = false
    @State private var message = ""
    @State private var confirmDisconnect = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                PageHeader(title: "设置", subtitle: "移动网关配对")
                GlassCard {
                    VStack(alignment: .leading, spacing: 14) {
                        field("网关地址", text: $baseUrl,
                              placeholder: "http://192.168.2.2:6322", keyboard: .URL)
                        field("配对令牌", text: $pairingToken,
                              placeholder: "陪伴小屋里设置的 pairing_token", secure: true)
                        field("用户 ID（可留空，由网关确认）", text: $userId,
                              placeholder: "allowed_user_id")
                        if !message.isEmpty {
                            Text(message).font(.footnote)
                                .foregroundStyle(message.hasPrefix("已配对")
                                                 ? Theme.ok : Theme.error)
                        }
                        GlassButton(title: busy ? "处理中…" : "测试连接",
                                    systemImage: "antenna.radiowaves.left.and.right",
                                    enabled: !busy && !baseUrl.isEmpty) { test() }
                        GlassButton(title: busy ? "处理中…" : "配对",
                                    systemImage: "link",
                                    enabled: !busy && !baseUrl.isEmpty) { pair() }
                    }
                }
                if app.paired {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(app.connectionText).foregroundStyle(Theme.textPrimary)
                            Button(role: .destructive) {
                                confirmDisconnect = true
                            } label: {
                                Text("断开配对并清除本机数据")
                            }
                        }
                    }
                }
                GlassCard {
                    Text("配对令牌与会话令牌存 Keychain。服务端重启清会话时会自动重配对；只有服务端轮换配对令牌后才需重新输入。局域网明文地址需在同一可信网络内使用。")
                        .font(.footnote).foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(20)
        }
        .confirmationDialog("断开并清除？", isPresented: $confirmDisconnect,
                            titleVisibility: .visible) {
            Button("清除", role: .destructive) { disconnect() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将关闭服务端会话，并清除本机令牌、地址和用户 ID。")
        }
    }

    private func field(_ label: String, text: Binding<String>, placeholder: String,
                       secure: Bool = false, keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.footnote).foregroundStyle(Theme.textSecondary)
            Group {
                if secure {
                    SecureField(placeholder, text: text)
                } else {
                    TextField(placeholder, text: text)
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(keyboard)
            .foregroundStyle(Theme.textPrimary)
            .padding(12)
            .background(Color.white.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        }
    }

    private func test() {
        busy = true
        Task {
            let result = await GatewayClient.shared.health(base: baseUrl)
            busy = false
            message = result.success ? "已配对网关可达（health 正常）"
                : (result.message.isEmpty ? "连接失败" : result.message)
        }
    }

    private func pair() {
        busy = true
        Task {
            let gateway = GatewayClient.shared
            let health = await gateway.health(base: baseUrl)
            guard health.success else {
                busy = false
                message = health.message.isEmpty ? "网关不可达" : health.message
                return
            }
            let result = await gateway.pair(base: baseUrl, pairing: pairingToken,
                                            requestedUserId: userId)
            busy = false
            if result.success {
                pairingToken = ""
                userId = gateway.userId
                message = "已配对 · \(gateway.userId)"
                app.paired = true
                await app.refreshStatus()
                app.reportDeviceStatus(appState: "foreground")
            } else {
                message = result.message.isEmpty ? "配对失败" : result.message
            }
        }
    }

    private func disconnect() {
        Task {
            _ = await GatewayClient.shared.closeSession()
            baseUrl = ""; pairingToken = ""; userId = ""
            message = ""
            app.paired = false
            await app.refreshStatus()
        }
    }
}
