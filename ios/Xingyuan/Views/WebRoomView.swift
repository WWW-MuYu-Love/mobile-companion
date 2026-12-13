import SwiftUI
import WebKit

/// 游戏/一起看/一起读/工作协同房间先用 WKWebView 打开网关代理的房间页
/// （安卓游戏与工作协同同样是 WebView，一起看为原生播放器，iOS MVP 先网页）。
struct WebRoomView: View {
    var urlString: String
    var title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .top) {
            GlassBackground()
            if let url = URL(string: urlString) {
                RoomWebView(url: url)
                    .ignoresSafeArea(edges: .bottom)
            } else {
                Text("房间链接无效").foregroundStyle(Theme.error)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                Text(title).font(.headline).foregroundStyle(Theme.textPrimary)
                Spacer()
                Button("结束") { dismiss() }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .foregroundStyle(.white)
                    .background(Color.red.opacity(0.55), in: Capsule())
            }
            .padding(16)
            .background(.ultraThinMaterial.opacity(0.6))
        }
        .preferredColorScheme(.dark)
    }
}

private struct RoomWebView: UIViewRepresentable {
    var url: URL

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
